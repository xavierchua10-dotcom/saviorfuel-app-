// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// "Tell Savior": say (or snap) what you ate, then correct it in words.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'log.dart';
import 'meal_sheet.dart';
import 'pro.dart';
import 'scan.dart';
import 'store.dart';
import 'ui.dart';

Future<void> openTellSavior(BuildContext context) async {
  AddTarget.category = null;
  AddTarget.day = null;
  // Savior chat is part of Pro: everyone else sees the locked page (and can unlock from it).
  await proPlan.ensureFresh();
  if (!context.mounted) return;
  if (!proPlan.isPro) {
    await openLockedChat(context);
    if (!context.mounted || !proPlan.isPro) return;
  }
  if (proPlan.chatLeft == 0) {
    await showUsedUp(context, chat: true);
    return;
  }
  await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const _TellPage()));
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
  const _TellPage();
  @override
  State<_TellPage> createState() => _TellPageState();
}

/// Languages you can dictate in: id, name, short code on the chip.
const _voiceLangs = [
  ('en', 'English', 'EN'),
  ('ms', 'Bahasa Melayu', 'BM'),
  ('zh', '中文 (Chinese)', '中文'),
  ('ta', 'தமிழ் (Tamil)', 'தமிழ்'),
];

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

  // Dictation: tap the mic, talk, check the words, then send.
  final stt = SpeechToText();
  late final AnimationController wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  var rec = false, sttReady = false, roundOpen = false, reviewHint = false;
  var committed = '', partial = '';
  var emptyRuns = 0, secs = 0;
  var listenStarted = DateTime(2000);
  Timer? tick;
  List<LocaleName> locales = [];
  late String lang = _initialLang();

  static String _initialLang() {
    final saved = '${store.appSettings['voiceLang'] ?? ''}';
    if (_voiceLangs.any((l) => l.$1 == saved)) return saved;
    final sys = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    return _voiceLangs.any((l) => l.$1 == sys) ? sys : 'en';
  }

  @override
  void dispose() {
    tick?.cancel();
    stt.cancel();
    wave.dispose();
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

  Future<void> _send() async {
    final words = input.text.trim();
    final photo = pending;
    if (busy || (words.isEmpty && photo == null)) return;
    if (!await ensureAiConsent(context)) return;
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      reviewHint = false;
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
    if (!mounted) return;
    if (r.error != null) {
      setState(() {
        busy = false;
        error = r.error;
      });
      return;
    }
    final list = r.data!['items'];
    final next = list is List ? [for (final it in list.whereType<Map>()) _Row.fromAi(it)] : <_Row>[];
    final reply = '${r.data!['reply'] ?? ''}'.trim();
    if (next.isEmpty && reply.isEmpty && rows.isEmpty) {
      setState(() {
        busy = false;
        error = 'Couldn’t make that out. Try saying it another way.';
      });
      return;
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
      if (words.isNotEmpty) msgs.add((true, words));
      if (photo != null) {
        msgs.add((true, '📷 Photo'));
        thumb ??= photo['thumb'];
      }
      if (reply.isNotEmpty) msgs.add((false, reply));
      if (extra != null) msgs.add((false, extra));
      note = null;
      pending = null;
      input.clear();
    });
    buzz();
    _toEnd();
  }

  // ---- Dictation

  String? _localeFor(String l) {
    const prefs = {
      'en': ['en_MY', 'en_US', 'en_GB', 'en_AU', 'en_SG'],
      'ms': ['ms_MY'],
      'zh': ['zh_CN', 'cmn_Hans_CN', 'zh_TW', 'zh_HK', 'cmn_Hant_TW'],
      'ta': ['ta_IN', 'ta_MY', 'ta_SG'],
    };
    final byNorm = {for (final x in locales) x.localeId.replaceAll('-', '_'): x.localeId};
    for (final p in prefs[l] ?? const <String>[]) {
      if (byNorm.containsKey(p)) return byNorm[p];
    }
    for (final e in byNorm.entries) {
      if (e.key == l || e.key.startsWith('${l}_')) return e.value;
    }
    return null;
  }

  String get _langName => _voiceLangs.firstWhere((l) => l.$1 == lang).$2;
  String get _langCode => _voiceLangs.firstWhere((l) => l.$1 == lang).$3;

  Future<void> _startRec() async {
    if (busy || rec) return;
    FocusScope.of(context).unfocus();
    if (!sttReady) {
      try {
        sttReady = await stt.initialize(onStatus: _onSttStatus, onError: _onSttError);
      } catch (_) {
        sttReady = false;
      }
      if (!sttReady) {
        if (mounted) setState(() => error = 'I can’t use the microphone. Allow it for SaviorFuel in your phone’s Settings, or type instead.');
        return;
      }
    }
    if (locales.isEmpty) {
      try {
        locales = await stt.locales();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      rec = true;
      committed = '';
      partial = '';
      emptyRuns = 0;
      secs = 0;
      error = null;
      reviewHint = false;
    });
    wave.repeat();
    tick?.cancel();
    tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && rec) setState(() => secs++);
    });
    buzz();
    _listenRound();
  }

  Future<void> _listenRound() async {
    if (!mounted || !rec) return;
    final loc = _localeFor(lang);
    if (loc == null) {
      _endRec();
      setState(() => error = 'Your phone can’t do voice typing in $_langName yet. Pick another language, or type instead.');
      return;
    }
    roundOpen = true;
    listenStarted = DateTime.now();
    try {
      await stt.listen(
        onResult: (r) {
          if (!mounted || !rec || !roundOpen) return;
          setState(() => partial = r.recognizedWords);
          if (r.finalResult) _roundDone(r.recognizedWords);
        },
        localeId: loc,
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 4),
        listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: true, listenMode: ListenMode.dictation),
      );
    } catch (_) {
      if (mounted && rec) {
        _endRec();
        setState(() => error = 'The microphone didn’t start. Tap it to try again.');
      }
    }
  }

  /// One stretch of talking ended (a pause). Keep the words and carry on listening.
  void _roundDone(String words) {
    if (!roundOpen) return;
    roundOpen = false;
    final w = words.trim();
    if (w.isNotEmpty) {
      committed = '$committed $w'.trim();
      emptyRuns = 0;
    } else {
      emptyRuns++;
    }
    setState(() => partial = '');
    if (emptyRuns >= 2) {
      _finishRec();
      return;
    }
    Future<void>.delayed(const Duration(milliseconds: 250), _listenRound);
  }

  void _onSttStatus(String status) {
    if (!mounted || !rec || !roundOpen) return;
    // A late "done" from the round before must not end this one.
    if (DateTime.now().difference(listenStarted).inMilliseconds < 800) return;
    if (status == 'done' || status == 'notListening') _roundDone(partial);
  }

  void _onSttError(dynamic e) {
    if (!mounted || !rec) return;
    if (e.permanent == true && '${e.errorMsg}'.contains('permission')) {
      _endRec();
      setState(() => error = 'I can’t use the microphone. Allow it for SaviorFuel in your phone’s Settings, or type instead.');
      return;
    }
    if (roundOpen) _roundDone('');
  }

  void _endRec() {
    roundOpen = false;
    tick?.cancel();
    wave.stop();
    stt.cancel();
    if (mounted) setState(() => rec = false);
  }

  void _cancelRec() {
    if (!rec) return;
    _endRec();
    setState(() {
      committed = '';
      partial = '';
    });
  }

  /// The tick: put what was heard into the text box so it can be checked before sending.
  void _finishRec() {
    if (!rec) return;
    final text = '$committed $partial'.trim();
    _endRec();
    if (text.isEmpty) {
      setState(() => error = 'I didn’t hear anything. Tap the mic and try again.');
      return;
    }
    final cur = input.text.trim();
    final first = text.substring(0, 1).toUpperCase() + text.substring(1);
    setState(() {
      input.text = cur.isEmpty ? first : '$cur $text';
      input.selection = TextSelection.collapsed(offset: input.text.length);
      committed = '';
      partial = '';
      reviewHint = true;
    });
    buzz();
  }

  Future<void> _pickLang() async {
    final wasRec = rec;
    if (wasRec) {
      roundOpen = false;
      await stt.cancel();
      if (partial.trim().isNotEmpty) {
        committed = '$committed $partial'.trim();
        partial = '';
      }
    }
    if (!mounted) return;
    final picked = await showSheet<String>(context, title: 'Voice language', builder: (ctx, _) {
      return Column(children: [
        for (final l in _voiceLangs)
          AppCard(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            onTap: () => Navigator.pop(ctx, l.$1),
            child: Row(children: [
              Expanded(child: Text(l.$2, style: inter(15, w: FontWeight.w600))),
              if (l.$1 == lang) Icon(Icons.check, color: pal.accent),
            ]),
          ),
        Text('Mixing languages? Pick the one you speak most. Food names come out right either way.', style: inter(12.5, color: pal.dim)),
      ]);
    });
    if (picked != null) {
      lang = picked;
      store.appSettings['voiceLang'] = picked;
      store.save(sync: false);
    }
    if (!mounted) return;
    setState(() {});
    if (wasRec && rec) _listenRound();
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
      for (final m in recent) {'role': m.$1 ? 'user' : 'pal', 'text': m.$2},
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

  void _log() {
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
    Navigator.pop(context);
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
      canPop: !rec,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancelRec();
      },
      child: Scaffold(
      backgroundColor: pal.bg,
      appBar: AppBar(
        backgroundColor: pal.bg,
        foregroundColor: pal.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text('Tell Savior', style: osw(21)),
        actions: [
          ListenableBuilder(
            listenable: proPlan,
            builder: (_, __) {
              final n = proPlan.chatLeft;
              return n == null || n <= 0 ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(right: 16), child: Center(child: LeftPill(n, low: n <= 6)));
            },
          ),
        ],
      ),
      body: Column(children: [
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
    ));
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

  Widget _recBar() {
    final ghost = '$committed $partial'.trim();
    final t = '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
    return Material(
      color: pal.panel,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 110),
              child: SingleChildScrollView(
                reverse: true,
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                child: Text(ghost.isEmpty ? 'Listening in $_langName…' : ghost, style: inter(16, color: ghost.isEmpty ? pal.faint : pal.dim, height: 1.4)),
              ),
            ),
            Row(children: [
              IconButton(
                tooltip: 'Cancel',
                onPressed: _cancelRec,
                style: IconButton.styleFrom(backgroundColor: pal.panel2, foregroundColor: pal.text, fixedSize: const Size(46, 46)),
                icon: const Icon(Icons.close, size: 22),
              ),
              Expanded(
                child: AnimatedBuilder(
                  animation: wave,
                  builder: (context, _) => Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
                    for (var i = 0; i < 22; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1.5),
                        child: Container(
                          width: 3,
                          height: 6 + 24 * (math.sin(wave.value * 2 * math.pi * (1 + (i % 3) * 0.5) + i * 0.9) + 1) / 2,
                          decoration: BoxDecoration(color: pal.accent, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                  ]),
                ),
              ),
              Text(t, style: inter(13, color: pal.dim, w: FontWeight.w600)),
              const SizedBox(width: 8),
              Material(
                color: pal.panel2,
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: _pickLang,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(_langCode, style: inter(13, color: pal.accent, w: FontWeight.w700)),
                      Icon(Icons.expand_more, size: 16, color: pal.accent),
                    ]),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Done',
                onPressed: _finishRec,
                style: IconButton.styleFrom(backgroundColor: pal.accent, foregroundColor: pal.onAccent, fixedSize: const Size(46, 46)),
                icon: const Icon(Icons.check, size: 24),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _bar() {
    if (rec) return _recBar();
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
            if (reviewHint && input.text.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('Check it, fix anything, then press send', style: inter(12.5, color: pal.dim)),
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
                GestureDetector(
                  onLongPress: busy ? null : _pickLang,
                  child: Squish(
                    scale: 0.9,
                    child: IconButton(
                      tooltip: 'Talk instead of typing',
                      style: IconButton.styleFrom(backgroundColor: pal.accent.withValues(alpha: 0.16), foregroundColor: pal.accent, fixedSize: const Size(46, 46)),
                      onPressed: busy ? null : _startRec,
                      icon: const Icon(Icons.mic, size: 24),
                    ),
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
