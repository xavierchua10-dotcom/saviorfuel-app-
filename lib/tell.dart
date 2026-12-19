// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// "Tell Savior": say (or snap) what you ate, then correct it in words.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'log.dart';
import 'meal_sheet.dart';
import 'scan.dart';
import 'store.dart';
import 'ui.dart';

/// With [talk] the voice screen opens straight away.
Future<void> openTellSavior(BuildContext context, {bool talk = false}) async {
  AddTarget.category = null;
  AddTarget.day = null;
  await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => _TellPage(talk: talk)));
}

num _n(dynamic v) {
  final x = v is num ? v : num.tryParse('${v ?? ''}');
  return (x != null && x.isFinite && x >= 0) ? x : 0;
}

class _Row {
  String name;
  num grams, kcal, p, c, f, fiber, sugar, sodium;
  bool changed;
  _Row(this.name, {this.grams = 0, this.kcal = 0, this.p = 0, this.c = 0, this.f = 0, this.fiber = 0, this.sugar = 0, this.sodium = 0, this.changed = false});

  factory _Row.fromAi(Map it) => _Row(
        '${it['name'] ?? 'Food'}',
        grams: _n(it['grams']).round(),
        kcal: _n(it['calories']).round(),
        p: _n(it['protein_g']),
        c: _n(it['carbs_g']),
        f: _n(it['fat_g']),
        fiber: _n(it['fiber_g']),
        sugar: _n(it['sugar_g']),
        sodium: _n(it['sodium_mg']),
      );

  factory _Row.fromMeal(Meal m) => _Row(m.name, kcal: m.calories, p: m.protein, c: m.carbs, f: m.fat, fiber: m.fiber, sugar: m.sugar, sodium: m.sodium);

  Map<String, dynamic> toJson() => {
        'name': name,
        'grams': grams,
        'calories': kcal,
        'protein_g': p,
        'carbs_g': c,
        'fat_g': f,
        'fiber_g': fiber,
        'sugar_g': sugar,
        'sodium_mg': sodium,
      };

  String get key => '${name.toLowerCase()}|${kcal.round()}';
}

class _TellPage extends StatefulWidget {
  final bool talk;
  const _TellPage({this.talk = false});
  @override
  State<_TellPage> createState() => _TellPageState();
}

class _TellPageState extends State<_TellPage> with SingleTickerProviderStateMixin {
  final input = TextEditingController();
  final scroll = ScrollController();
  var rows = <_Row>[];
  final msgs = <(bool, String)>[]; // (is me, text)
  Map<String, Uint8List>? pending; // photo attached but not sent yet
  Uint8List? thumb; // first photo, kept with the meal
  var category = AddTarget.categoryNow;
  var openCat = false, busy = false;
  String? error, note;
  var fixing = <Meal>[];

  // Voice: talk to Savior and hear it answer.
  final stt = SpeechToText();
  final tts = FlutterTts();
  late final AnimationController pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  var talking = false, sttReady = false;
  var phase = 'idle'; // idle, listen, think, speak, logged
  var said = '', lastReply = '', voiceNote = '';
  var listenStarted = DateTime(2000);

  @override
  void initState() {
    super.initState();
    tts.setCompletionHandler(() {
      if (mounted && talking && phase == 'speak') _listen();
    });
    tts.setErrorHandler((_) {
      if (mounted && talking && phase == 'speak') setState(() => phase = 'idle');
    });
    if (widget.talk) WidgetsBinding.instance.addPostFrameCallback((_) => _openTalk());
  }

  @override
  void dispose() {
    stt.cancel();
    tts.stop();
    pulse.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    });
  }

  Future<void> _pickPhoto() async {
    if (busy) return;
    final source = await showSheet<ImageSource>(context, title: 'Add a photo', builder: (ctx, _) {
      Widget way(IconData icon, String label, ImageSource s) => Expanded(
            child: AppCard(
              margin: EdgeInsets.zero,
              padding: const EdgeInsets.symmetric(vertical: 16),
              onTap: () => Navigator.pop(ctx, s),
              child: Column(children: [
                Icon(icon, color: pal.accent, size: 26),
                const SizedBox(height: 6),
                Text(label, style: inter(13, w: FontWeight.w600)),
              ]),
            ),
          );
      return Row(children: [
        way(Icons.photo_camera_outlined, 'Camera', ImageSource.camera),
        const SizedBox(width: 10),
        way(Icons.photo_library_outlined, 'Gallery', ImageSource.gallery),
      ]);
    });
    if (source == null) return;
    final x = await ImagePicker().pickImage(source: source, maxWidth: 1600, maxHeight: 1600);
    if (x == null || !mounted) return;
    try {
      final pics = await compute(prepareAiPhoto, await x.readAsBytes());
      if (mounted) setState(() => pending = pics);
    } catch (_) {
      if (mounted) setState(() => error = 'Couldn’t read that photo. Try another one.');
    }
  }

  /// Sends what was typed (or [say], when spoken). Returns Savior's reply, or null if it didn't work.
  Future<String?> _send({String? say}) async {
    final voice = say != null;
    final words = (say ?? input.text).trim();
    final photo = pending;
    if (busy || (words.isEmpty && photo == null)) return null;
    if (!await ensureAiConsent(context)) return null;
    if (!mounted) return null;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    final body = <String, dynamic>{'chat': true, 'context': _context(), 'history': _history()};
    if (photo != null) {
      body['image'] = base64Encode(photo['send']!);
      body['mime'] = 'image/jpeg';
    }
    if (words.isNotEmpty) body['text'] = words;
    if (rows.isNotEmpty) {
      body['items'] = [for (final r in rows) r.toJson()];
      body['text'] = words.isEmpty ? 'Also add what is in the photo.' : words;
    }
    final r = await aiRequest(body);
    if (!mounted) return null;
    if (r.error != null) {
      setState(() {
        busy = false;
        error = r.error;
      });
      return null;
    }
    final list = r.data!['items'];
    final next = list is List ? [for (final it in list.whereType<Map>()) _Row.fromAi(it)] : <_Row>[];
    final reply = '${r.data!['reply'] ?? ''}'.trim();
    if (next.isEmpty && reply.isEmpty && rows.isEmpty) {
      setState(() {
        busy = false;
        error = 'Couldn’t make that out. Try saying it another way.';
      });
      return null;
    }
    final before = {for (final o in rows) o.key};
    if (before.isNotEmpty) {
      for (final n in next) {
        n.changed = !before.contains(n.key);
      }
    }
    final extra = _runActions(r.data!['actions']);
    setState(() {
      rows = next;
      busy = false;
      if (words.isNotEmpty) msgs.add((true, voice ? '🎙 $words' : words));
      if (photo != null) {
        msgs.add((true, '📷 Photo'));
        thumb ??= photo['thumb'];
      }
      if (reply.isNotEmpty) msgs.add((false, reply));
      if (extra != null) msgs.add((false, extra));
      note = null;
      pending = null;
      if (!voice) input.clear();
    });
    buzz();
    _toEnd();
    return reply.isEmpty && next.isNotEmpty ? 'Here’s what I heard.' : reply;
  }

  // ---- Voice

  Future<void> _openTalk() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      talking = true;
      phase = 'idle';
      said = '';
      voiceNote = '';
    });
    pulse.repeat();
    await _listen();
  }

  void _closeTalk() {
    stt.cancel();
    tts.stop();
    pulse.stop();
    if (mounted) setState(() => talking = false);
    _toEnd();
  }

  Future<void> _listen() async {
    if (!mounted || !talking) return;
    await tts.stop();
    if (!sttReady) {
      try {
        sttReady = await stt.initialize(onStatus: _onSttStatus, onError: _onSttError);
      } catch (_) {
        sttReady = false;
      }
      if (!sttReady) {
        if (mounted) {
          setState(() {
            phase = 'idle';
            voiceNote = 'I can’t use the microphone. Allow it for SaviorFuel in your phone’s Settings, or type instead.';
          });
        }
        return;
      }
    }
    if (!mounted || !talking) return;
    listenStarted = DateTime.now();
    setState(() {
      phase = 'listen';
      said = '';
      voiceNote = '';
    });
    buzz();
    try {
      await stt.listen(
        onResult: (r) {
          if (!mounted || phase != 'listen') return;
          setState(() => said = r.recognizedWords);
          if (r.finalResult) _heard();
        },
        listenFor: const Duration(seconds: 40),
        pauseFor: const Duration(seconds: 3),
        listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: true, listenMode: ListenMode.dictation),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          phase = 'idle';
          voiceNote = 'The microphone didn’t start. Tap it to try again.';
        });
      }
    }
  }

  void _onSttStatus(String status) {
    if (!mounted || phase != 'listen') return;
    // A late "done" from the previous round must not end this one.
    if (DateTime.now().difference(listenStarted).inMilliseconds < 800) return;
    if (status == 'done' || status == 'notListening') _heard();
  }

  void _onSttError(dynamic e) {
    if (!mounted || phase != 'listen') return;
    setState(() {
      phase = 'idle';
      voiceNote = 'I didn’t catch that. Tap the mic and try again.';
    });
  }

  Future<void> _heard() async {
    if (phase != 'listen') return;
    final text = said.trim();
    stt.stop();
    if (text.isEmpty) {
      setState(() {
        phase = 'idle';
        voiceNote = 'I didn’t catch that. Tap the mic and try again.';
      });
      return;
    }
    setState(() => phase = 'think');
    final reply = await _send(say: text);
    if (!mounted || !talking) return;
    if (reply == null) {
      setState(() {
        phase = 'idle';
        voiceNote = error ?? '';
        error = null;
      });
      return;
    }
    setState(() {
      lastReply = reply;
      phase = 'speak';
    });
    if (reply.isEmpty) {
      _listen();
    } else {
      try {
        await tts.setLanguage('en-US');
        await tts.setSpeechRate(0.5);
        await tts.speak(reply);
      } catch (_) {
        if (mounted) _listen();
      }
    }
  }

  void _orbTap() {
    switch (phase) {
      case 'listen':
        _heard();
      case 'speak':
        tts.stop();
        _listen();
      case 'think':
        break;
      default:
        _listen();
    }
  }

  /// Does what the AI asked for (move logged foods, pick the draft's meal).
  /// Returns a line to show in the chat when something didn't work out.
  String? _runActions(dynamic raw) {
    if (raw is! List) return null;
    String? problem;
    for (final a in raw.whereType<Map>()) {
      final to = '${a['to'] ?? ''}';
      if (!mealCategories.any((c) => c.id == to)) continue;
      if (a['type'] == 'set_meal') {
        category = to;
      } else if (a['type'] == 'move') {
        final from = '${a['from'] ?? ''}';
        final names = [for (final x in (a['foods'] is List ? a['foods'] as List : const [])) '$x'.toLowerCase().trim()].where((x) => x.isNotEmpty).toList();
        final hit = store.mealsForDay(AddTarget.dayNow)
            .where((m) => m.category == from && (names.isEmpty || names.any((n) => m.name.toLowerCase().contains(n) || n.contains(m.name.toLowerCase()))))
            .toList();
        if (hit.isEmpty) {
          problem = 'I couldn’t find that in ${categoryLabel(from)}, so nothing was moved.';
          continue;
        }
        for (final m in hit) {
          m.category = to;
        }
        store.setGroupCollapsed(to, false);
        store.save();
        buzz();
        toast('Moved ${hit.length} to ${categoryLabel(to)}', action: 'Undo', onAction: () {
          for (final m in hit) {
            m.category = from;
          }
          store.save();
        });
      }
    }
    return problem;
  }

  Map<String, dynamic> _context() {
    final meals = store.mealsForDay(AddTarget.dayNow);
    final t = totalsFor(meals);
    final g = store.goals;
    return {
      'calories_goal': g['calories'] ?? 0,
      'calories_eaten': t.calories.round(),
      'protein_goal': g['protein'] ?? 0,
      'protein_eaten': t.protein.round(),
      'carbs_goal': g['carbs'] ?? 0,
      'carbs_eaten': t.carbs.round(),
      'fat_goal': g['fat'] ?? 0,
      'fat_eaten': t.fat.round(),
      'meals': [
        for (final m in meals.take(16)) {'name': m.name, 'meal': categoryLabel(m.category), 'slot': m.category ?? '', 'calories': m.calories},
      ],
    };
  }

  List<Map<String, String>> _history() {
    final recent = msgs.length > 6 ? msgs.sublist(msgs.length - 6) : msgs;
    return [
      for (final m in recent) {'role': m.$1 ? 'user' : 'pal', 'text': m.$2.startsWith('🎙 ') ? m.$2.substring(3) : m.$2},
    ];
  }

  void _loadSlot(String name, List<Meal> items) {
    setState(() {
      fixing = items;
      rows = [for (final m in items) _Row.fromMeal(m)];
      category = items.first.category ?? category;
      msgs.clear();
      note = 'Fixing what you logged for ${name.toLowerCase()}. Tell me what to change.';
    });
  }

  double _sum(num Function(_Row r) pick) {
    var t = 0.0;
    for (final r in rows) {
      t += pick(r);
    }
    return t;
  }

  void _log({bool stay = false}) {
    if (rows.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final stamp = fixing.isNotEmpty ? fixing.first.loggedAt : stampForDay(AddTarget.dayNow, now);
    String? photoId;
    for (final m in fixing) {
      if (m.photoId != null) {
        photoId = m.photoId;
        break;
      }
    }
    if (thumb != null) {
      photoId = newId('p');
      store.addPhoto(photoId, thumb!);
    }
    final removed = [...fixing];
    store.meals.removeWhere((m) => removed.any((o) => o.id == m.id));
    final added = <Meal>[];
    for (final r in rows) {
      added.add(Meal(
        id: newId('m'),
        name: r.name.trim().isEmpty ? 'Food' : r.name.trim(),
        calories: r.kcal.round(),
        protein: r.p.round(),
        carbs: r.c.round(),
        fat: r.f.round(),
        fiber: r.fiber.round(),
        sugar: r.sugar.round(),
        sodium: r.sodium.round(),
        category: category,
        loggedAt: stamp,
        photoId: photoId,
      ));
    }
    store.meals.addAll(added);
    store.setGroupCollapsed(category, false);
    store.save();
    buzz();
    final kcal = _sum((r) => r.kcal).round();
    final label = categoryLabel(category);
    final fixed = removed.isNotEmpty;
    if (stay) {
      tts.stop();
      stt.cancel();
      setState(() {
        msgs.add((false, '${fixed ? 'Updated' : 'Logged'} $label · ${commas(kcal)} kcal.'));
        rows = [];
        fixing = [];
        thumb = null;
        note = null;
        lastReply = '';
        said = '';
        phase = 'logged';
      });
    } else {
      Navigator.pop(context);
    }
    toast(fixed ? '$label updated · ${commas(kcal)} kcal' : '$label logged · ${commas(kcal)} kcal', action: 'Undo', onAction: () {
      store.meals.removeWhere((m) => added.any((a) => a.id == m.id));
      store.meals.addAll(removed);
      store.save();
    });
  }

  @override
  Widget build(BuildContext context) {
    final fix = fixing.isNotEmpty;
    return PopScope(
      canPop: !talking,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeTalk();
      },
      child: Scaffold(
      backgroundColor: pal.bg,
      appBar: talking
          ? null
          : AppBar(
              backgroundColor: pal.bg,
              foregroundColor: pal.text,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              title: Text('Tell Savior', style: osw(21)),
            ),
      body: Stack(children: [
        Column(children: [
        Expanded(
          child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
            if (rows.isEmpty && msgs.isEmpty && !busy) _empty(),
            for (final m in msgs)
              Align(
                alignment: m.$1 ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: EdgeInsets.only(bottom: 8, left: m.$1 ? 48 : 0, right: m.$1 ? 0 : 48),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: m.$1 ? pal.accentDim : pal.panel, borderRadius: BorderRadius.circular(16), border: m.$1 ? null : Border.all(color: pal.line)),
                  child: Text(m.$2, style: inter(14.5, height: 1.35)),
                ),
              ),
            if (busy)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(children: [
                  SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: pal.accent)),
                  const SizedBox(width: 12),
                  Text('Working it out…', style: inter(14, color: pal.dim)),
                ]),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(error!, style: inter(13.5, color: pal.danger)),
              ),
            if (rows.isNotEmpty) _card(fix),
          ]),
        ),
        _bar(),
        ]),
        if (talking) Positioned.fill(child: _talkScreen()),
      ]),
    ));
  }

  Widget _talkScreen() {
    final label = switch (phase) {
      'listen' => 'Listening…',
      'think' => 'Thinking…',
      'speak' => 'Savior is talking',
      'logged' => 'Logged',
      _ => 'Tap to talk',
    };
    final hint = phase == 'idle' && said.isEmpty && voiceNote.isEmpty ? 'Say it like you would to a friend: “I had nasi lemak and teh tarik.”' : '';
    final shown = said.isEmpty ? '' : '“$said${phase == 'listen' ? '…' : ''}”';
    final kcal = _sum((r) => r.kcal).round();
    final catLabel = categoryLabel(category);
    return Material(
      color: pal.bg,
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
            child: Row(children: [
              Expanded(child: Text('Talk to Savior', style: osw(22))),
              IconButton(
                tooltip: 'Close',
                onPressed: _closeTalk,
                style: IconButton.styleFrom(backgroundColor: pal.panel, foregroundColor: pal.text, fixedSize: const Size(44, 44)),
                icon: const Icon(Icons.close, size: 22),
              ),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: MediaQuery.of(context).size.height * 0.55),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const SizedBox(height: 12),
                  _orb(),
                  const SizedBox(height: 16),
                  Text(label, style: osw(26)),
                  if (shown.isNotEmpty || hint.isNotEmpty || voiceNote.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                      child: Text(shown.isNotEmpty ? shown : (voiceNote.isNotEmpty ? voiceNote : hint),
                          textAlign: TextAlign.center, style: inter(shown.isNotEmpty ? 19 : 14.5, color: shown.isNotEmpty ? pal.text : pal.dim, height: 1.4)),
                    ),
                  if (phase != 'logged' && phase != 'think' && (lastReply.isNotEmpty || rows.isNotEmpty))
                    SoftCard(
                      margin: const EdgeInsets.only(top: 20, bottom: 8),
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (lastReply.isNotEmpty) Text(lastReply, style: inter(15, height: 1.4)),
                        if (rows.isNotEmpty) ...[
                          if (lastReply.isNotEmpty) Divider(color: pal.panel2, height: 20),
                          for (final r in rows)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(children: [
                                Expanded(child: Text(r.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: inter(14))),
                                Text('${r.kcal.round()} kcal', style: inter(14, color: pal.dim)),
                              ]),
                            ),
                          Divider(color: pal.panel2, height: 18),
                          Row(children: [
                            Text('Total', style: inter(14, w: FontWeight.w700)),
                            const Spacer(),
                            Text('${commas(kcal)} kcal', style: inter(14, w: FontWeight.w700)),
                          ]),
                          const SizedBox(height: 14),
                          PrimaryButton('Log to $catLabel · ${commas(kcal)} kcal', onTap: busy ? null : () => _log(stay: true)),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: TextButton(
                              onPressed: busy ? null : _listen,
                              child: Text('Not right? Say it again', style: inter(14, color: pal.accent, w: FontWeight.w700)),
                            ),
                          ),
                        ],
                      ]),
                    ),
                ]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 18, top: 6),
            child: Squish(
              child: Material(
                color: pal.panel,
                shape: StadiumBorder(side: BorderSide(color: pal.line)),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: _closeTalk,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.keyboard_outlined, size: 22, color: pal.accent),
                      const SizedBox(width: 8),
                      Text('Type instead', style: inter(14, w: FontWeight.w600)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _orb() {
    const size = 150.0;
    final fg = pal.onAccent;
    Widget inner() {
      switch (phase) {
        case 'think':
          return Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4.5),
                child: Transform.translate(
                  offset: Offset(0, -9 * (math.sin(pulse.value * 4 * math.pi - i * 0.8) + 1) / 2),
                  child: Container(width: 13, height: 13, decoration: BoxDecoration(color: fg, shape: BoxShape.circle)),
                ),
              ),
          ]);
        case 'speak':
          return Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
            for (var i = 0; i < 5; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3.5),
                child: Container(width: 7, height: 10 + 36 * (math.sin(pulse.value * 4 * math.pi + i * 1.1) + 1) / 2, decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(4))),
              ),
          ]);
        case 'logged':
          return Icon(Icons.check_rounded, size: 70, color: fg);
        default:
          return Icon(Icons.mic, size: 62, color: fg);
      }
    }

    return SizedBox(
      width: 220,
      height: 220,
      child: AnimatedBuilder(
        animation: pulse,
        builder: (context, _) => Stack(alignment: Alignment.center, children: [
          if (phase == 'listen')
            for (var k = 0; k < 3; k++)
              () {
                final t = (pulse.value + k / 3) % 1.0;
                return Opacity(
                  opacity: 0.38 * (1 - t),
                  child: Transform.scale(scale: 1 + 0.46 * t, child: Container(width: size, height: size, decoration: BoxDecoration(color: pal.accent, shape: BoxShape.circle))),
                );
              }(),
          Squish(
            scale: 0.94,
            child: GestureDetector(
              onTap: _orbTap,
              child: Semantics(
                button: true,
                label: phase == 'listen' ? 'Stop listening' : 'Talk',
                child: Container(
                  width: size,
                  height: size,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(center: const Alignment(-0.3, -0.4), radius: 0.95, colors: [Color.lerp(pal.accent, Colors.white, 0.22)!, pal.accent, Color.lerp(pal.accent, Colors.black, 0.25)!], stops: const [0, 0.6, 1]),
                    boxShadow: [BoxShadow(color: pal.accent.withValues(alpha: 0.38), blurRadius: 36, offset: const Offset(0, 16))],
                  ),
                  child: inner(),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _empty() {
    final today = store.mealsForDay(todayKey());
    final slots = [
      for (final (name, ids) in logSlots)
        if (today.any((m) => ids.contains(m.category))) (name, today.where((m) => ids.contains(m.category)).toList()),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 28),
      Icon(Icons.auto_awesome, color: pal.accent, size: 28),
      const SizedBox(height: 12),
      Text('Hey, what did you eat?', style: osw(28)),
      const SizedBox(height: 6),
      Text('Tell me what you ate, add a photo, or ask me anything about your food today.', style: inter(14.5, color: pal.dim, height: 1.4)),
      const SizedBox(height: 18),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final s in ['nasi lemak with fried chicken and teh tarik', 'how much protein do I have left?', 'what should I eat for dinner?'])
          Pill(s, active: false, onTap: () => setState(() => input.text = s)),
      ]),
      if (slots.isNotEmpty) ...[
        const SizedBox(height: 26),
        sectionLabel('Fix something you logged'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (name, items) in slots) Pill('$name · ${commas(totalsFor(items).calories)}', active: false, onTap: () => _loadSlot(name, items)),
        ]),
      ],
    ]);
  }

  Widget _card(bool fix) {
    final kcal = _sum((r) => r.kcal).round();
    final p = _sum((r) => r.p).round(), c = _sum((r) => r.c).round(), f = _sum((r) => r.f).round();
    final label = categoryLabel(category);
    return AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => setState(() => openCat = !openCat),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Text(label, style: osw(19)),
              Icon(openCat ? Icons.expand_less : Icons.expand_more, size: 20, color: pal.dim),
              const Spacer(),
              Text('Change meal', style: inter(12, color: pal.accent, w: FontWeight.w600)),
            ]),
          ),
        ),
        if (openCat)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final m in mealCategories)
                Pill(m.label, active: m.id == category, onTap: () => setState(() {
                      category = m.id;
                      openCat = false;
                    })),
            ]),
          ),
        const SizedBox(height: 6),
        for (final r in rows)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: r.changed ? pal.accentDim : pal.panel2, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: inter(14.5, w: FontWeight.w600)),
                  Text(r.grams > 0 ? '${r.grams.round()} g' : 'portion as logged', style: inter(12, color: pal.dim)),
                ]),
              ),
              if (r.changed)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text('Updated', style: inter(11, color: pal.accent, w: FontWeight.w700)),
                ),
              Text('${r.kcal.round()}', style: inter(14.5, w: FontWeight.w600)),
            ]),
          ),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(commas(kcal), style: osw(30, color: pal.accent)),
          Text(' kcal', style: inter(14, color: pal.dim)),
          const Spacer(),
          macroLine(p, c, f, size: 12.5),
        ]),
        if (note != null && note!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(note!, style: inter(12.5, color: pal.dim)),
        ],
        const SizedBox(height: 14),
        PrimaryButton(fix ? 'Save changes · ${commas(kcal)} kcal' : 'Log to $label · ${commas(kcal)} kcal', onTap: busy ? null : _log),
        const SizedBox(height: 8),
        Text('Estimates. If something is off, tell me below.', textAlign: TextAlign.center, style: inter(11.5, color: pal.faint)),
      ]),
    );
  }

  Widget _bar() {
    final p = pending;
    return Material(
      color: pal.panel,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (p != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Row(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(p['thumb']!, width: 48, height: 48, fit: BoxFit.cover)),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Photo added', style: inter(13, color: pal.dim))),
                  IconButton(tooltip: 'Remove photo', onPressed: () => setState(() => pending = null), icon: Icon(Icons.close, size: 18, color: pal.dim)),
                ]),
              ),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              IconButton(tooltip: 'Add a photo', onPressed: busy ? null : _pickPhoto, icon: Icon(Icons.photo_camera_outlined, color: pal.accent)),
              Expanded(
                child: TextField(
                  controller: input,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 400,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  onChanged: (_) => setState(() {}),
                  style: inter(15),
                  decoration: fieldDeco(rows.isEmpty ? 'Tell me, or ask me…' : 'Fix it, or ask me anything…').copyWith(counterText: ''),
                ),
              ),
              const SizedBox(width: 6),
              if (input.text.trim().isEmpty && pending == null)
                Squish(
                  scale: 0.9,
                  child: IconButton.filled(
                    tooltip: 'Talk to Savior',
                    style: IconButton.styleFrom(backgroundColor: pal.accent, foregroundColor: pal.onAccent, fixedSize: const Size(46, 46)),
                    onPressed: busy ? null : _openTalk,
                    icon: const Icon(Icons.mic, size: 24),
                  ),
                )
              else
                IconButton.filled(
                  tooltip: 'Send',
                  style: IconButton.styleFrom(backgroundColor: pal.accent, foregroundColor: pal.onAccent, fixedSize: const Size(46, 46)),
                  onPressed: busy ? null : _send,
                  icon: const Icon(Icons.arrow_upward),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}
