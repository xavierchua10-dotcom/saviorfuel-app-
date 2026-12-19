// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// The "+" sheet, the camera (barcode + food photo) and the AI result sheet.
import 'dart:async';
import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'foods.dart';
import 'meal_sheet.dart';
import 'search.dart';
import 'store.dart';
import 'ui.dart';

// ---- "N free scans left" (the Worker counts per UTC day) ----
String _utcDay() => DateTime.now().toUtc().toIso8601String().substring(0, 10);
int? aiLeft() {
  final v = store.appSettings['aiLeft'];
  return (v is Map && v['day'] == _utcDay() && v['n'] is num) ? (v['n'] as num).toInt() : null;
}

void setAiLeft(int n) {
  store.appSettings['aiLeft'] = {'day': _utcDay(), 'n': n};
  store.save(sync: false);
}

/// One-time "send to Google's Gemini?" question, shared by every AI entry point.
Future<bool> ensureAiConsent(BuildContext context) async {
  if (store.appSettings['aiScanConsent'] == true) return true;
  final ok = await confirmSheet(context,
      title: 'Use AI food scan?',
      note: 'This sends your photo or text (your voice is turned into text by your phone first) to Google’s Gemini AI to estimate what’s in it. The server doesn’t store it; a small thumbnail stays on this phone with your meal.',
      confirmLabel: 'Continue',
      cancelLabel: 'Not now',
      soft: true);
  if (!ok) return false;
  store.appSettings['aiScanConsent'] = true;
  store.save(sync: false);
  return true;
}

/// Sends one request to the AI Worker (photo and/or text, optionally with the
/// list to correct). Returns the answer, or a short message saying what went wrong.
Future<({Map? data, String? error})> aiRequest(Map<String, dynamic> body) async {
  try {
    final res = await http
        .post(Uri.parse(workerUrl), headers: {'Content-Type': 'application/json', 'Origin': workerOrigin}, body: jsonEncode(body))
        .timeout(const Duration(seconds: 25));
    Map data = {};
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    } catch (_) {}
    if (res.statusCode == 200 && data['remainingToday'] is num) setAiLeft((data['remainingToday'] as num).toInt());
    if (res.statusCode != 200) {
      if (data['code'] == 'ip_limit') setAiLeft(0);
      final code = '${data['code'] ?? ''}';
      return (data: null, error: '${data['error'] ?? 'Request failed (${res.statusCode})'}${code.startsWith('upstream_') ? '\nCode: $code' : ''}');
    }
    return (data: data, error: null);
  } catch (e) {
    debugPrint('SaviorFuel AI: $e');
    return (data: null, error: 'Couldn’t reach the AI. Check your connection and try again.');
  }
}

/// The "+" sheet: snap, barcode, search, and favourites one tap away.
Future<void> openAddSheet(BuildContext context, {String? category, String? day}) async {
  AddTarget.category = category;
  AddTarget.day = day;
  final target = day == null ? categoryLabel(AddTarget.categoryNow) : formatDateLabel(day);
  final left = aiLeft();

  var favs = <Food>[];
  final recent = <Meal>[];
  if (day == null) {
    favs = store.savedFoods.map(Food.fromSaved).where((f) => f.fav).take(6).toList();
    if (favs.isEmpty) {
      final seen = <String>{};
      for (final m in [...store.meals]..sort((a, b) => b.loggedAt - a.loggedAt)) {
        if (recent.length >= 4) break;
        if (seen.add(m.name.toLowerCase())) recent.add(m);
      }
    }
  }

  final action = await showSheet<Future<void> Function()>(context, title: 'Add to $target', color: pal.bg, builder: (ctx, _) {
    Widget way(IconData icon, String label, String? note, Future<void> Function() run) => Expanded(
          child: AppCard(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            onTap: () => Navigator.pop(ctx, run),
            child: Column(children: [
              Icon(icon, color: pal.accent, size: 26),
              const SizedBox(height: 6),
              Text(label, style: inter(13, w: FontWeight.w600)),
              if (note != null) Text(note, style: inter(11, color: pal.dim)),
            ]),
          ),
        );

    Widget quick(IconData icon, String name, num kcal, Future<void> Function() run) => InkWell(
          onTap: () => Navigator.pop(ctx, run),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
            child: Row(children: [
              Icon(icon, size: 18, color: pal.star),
              const SizedBox(width: 10),
              Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(15, w: FontWeight.w600))),
              Text('${kcal.round()} kcal', style: inter(13, color: pal.dim)),
              const SizedBox(width: 10),
              Icon(Icons.add, size: 18, color: pal.accent),
            ]),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          way(Icons.photo_camera_outlined, 'Snap photo', left == null ? null : '$left left today', () => openScanner(context, photo: true)),
          const SizedBox(width: 10),
          way(Icons.qr_code_scanner, 'Barcode', null, () => openScanner(context, photo: false)),
          const SizedBox(width: 10),
          way(Icons.search, 'Search', null, () => openFoodSearch(context)),
        ]),
      ),
      if (favs.isNotEmpty || recent.isNotEmpty) ...[
        const SizedBox(height: 14),
        sectionLabel(favs.isNotEmpty ? 'Favourites' : 'Recent'),
        AppCard(
          margin: EdgeInsets.zero,
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final f in favs) quick(Icons.star, splitFoodName(f.name).main, f.nut.cal, () => logFood(context, f)),
            for (final m in recent) quick(Icons.history, splitFoodName(tidyName(m.name)).main, m.calories, () => openLogAgain(context, m)),
          ]),
        ),
      ],
    ]);
  });

  if (action != null && context.mounted) await action();
  AddTarget.category = null;
  AddTarget.day = null;
}

/// Opens the camera. Returns true when something was logged.
Future<bool> openScanner(BuildContext context, {required bool photo}) async {
  final before = store.meals.length;
  final result = await Navigator.push<Object>(context, MaterialPageRoute(builder: (_) => _ScannerPage(photoMode: photo)));
  if (!context.mounted) return false;
  if (result is String) {
    await _handleBarcode(context, result);
  } else if (result is _AiResult) {
    await _openAiSheet(context, result);
  }
  return store.meals.length > before;
}

Future<void> _handleBarcode(BuildContext context, String code) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Center(child: CircularProgressIndicator(color: pal.accent)),
  );
  final r = await lookupBarcode(code);
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  if (r.food != null) {
    await logFood(context, r.food!);
  } else if (r.offline) {
    toast('Lookup failed — check your connection, or search by name instead.');
  } else {
    await openMyFoodSheet(context,
        barcode: code, prefillName: r.name, hint: 'This barcode isn’t in the food databases yet. Add it once from the label — next time you scan it, it fills in instantly.');
  }
}

class _AiResult {
  final Map data;
  final Uint8List thumb;
  _AiResult(this.data, this.thumb);
}

/// Runs off the UI thread: ~1024px JPEG for the AI, ~480px thumbnail to keep.
Map<String, Uint8List> prepareAiPhoto(Uint8List bytes) {
  var src = img.decodeImage(bytes);
  if (src == null) throw Exception('Could not read the photo');
  src = img.bakeOrientation(src);
  Uint8List fit(int max, int quality) {
    final s = src!;
    final big = s.width > s.height ? s.width : s.height;
    final out = big <= max ? s : img.copyResize(s, width: s.width >= s.height ? max : null, height: s.height > s.width ? max : null, interpolation: img.Interpolation.average);
    return img.encodeJpg(out, quality: quality);
  }

  return {'send': fit(1024, 80), 'thumb': fit(480, 60)};
}

class _ScannerPage extends StatefulWidget {
  final bool photoMode;
  const _ScannerPage({required this.photoMode});
  @override
  State<_ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<_ScannerPage> with WidgetsBindingObserver {
  CameraController? cam;
  final detector = BarcodeScanner(formats: [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upca, BarcodeFormat.upce, BarcodeFormat.code128]);
  bool detecting = false, torch = false, busy = false, done = false;
  String status = 'Point at a barcode, or snap a photo of the food';
  Uint8List? frozen;
  int step = 0;
  Timer? stepTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  Future<void> _start() async {
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final c = CameraController(back, ResolutionPreset.veryHigh, enableAudio: false, imageFormatGroup: ImageFormatGroup.nv21);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      cam = c;
      setState(() {});
      await c.startImageStream(_onFrame);
    } catch (e) {
      debugPrint('SaviorFuel camera: $e');
      if (mounted) setState(() => status = 'Camera not available. Allow camera access, or choose a photo from your gallery.');
    }
  }

  Future<void> _onFrame(CameraImage image) async {
    if (detecting || busy || done || image.planes.length != 1) return;
    detecting = true;
    try {
      final plane = image.planes.first;
      final input = InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: InputImageRotationValue.fromRawValue(cam!.description.sensorOrientation) ?? InputImageRotation.rotation90deg,
          format: InputImageFormat.nv21,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
      final codes = await detector.processImage(input);
      final code = codes.isEmpty ? null : codes.first.rawValue;
      if (code != null && code.isNotEmpty && mounted && !done && !busy) {
        done = true;
        HapticFeedback.mediumImpact();
        Navigator.pop(context, code);
      }
    } catch (e) {
      debugPrint('SaviorFuel barcode: $e');
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      detecting = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && cam != null) {
      cam!.dispose();
      setState(() => cam = null);
    } else if (state == AppLifecycleState.resumed && cam == null && !busy) {
      _start();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stepTimer?.cancel();
    cam?.dispose();
    detector.close();
    super.dispose();
  }

  Future<void> _capture() async {
    final c = cam;
    if (c == null || busy || !c.value.isInitialized) return;
    setState(() => busy = true);
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
      final shot = await c.takePicture();
      await _analyse(await shot.readAsBytes());
    } catch (e) {
      debugPrint('SaviorFuel capture: $e');
      _fail('Couldn\'t take the photo. Try again.');
    }
  }

  Future<void> _gallery() async {
    if (busy) return;
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600);
    if (x == null || !mounted) return;
    setState(() => busy = true);
    final c = cam;
    if (c != null && c.value.isStreamingImages) await c.stopImageStream();
    await _analyse(await x.readAsBytes());
  }

  void _fail(String message) {
    stepTimer?.cancel();
    if (!mounted) return;
    setState(() {
      busy = false;
      frozen = null;
      status = message;
    });
    final c = cam;
    if (c != null && c.value.isInitialized && !c.value.isStreamingImages) c.startImageStream(_onFrame);
  }

  Future<void> _analyse(Uint8List bytes) async {
    try {
      if (store.appSettings['aiScanConsent'] != true) {
        final ok = await confirmSheet(context,
            title: 'Use AI food scan?',
            note: 'This sends the photo to Google’s Gemini AI to estimate what’s in it. The server doesn’t store it; a small thumbnail stays on this phone with your meal.',
            confirmLabel: 'Continue',
            cancelLabel: 'Not now',
            soft: true);
        if (!ok) return _fail('Point at a barcode, or snap a photo of the food');
        store.appSettings['aiScanConsent'] = true;
        store.save(sync: false);
      }
      setState(() {
        frozen = bytes;
        step = 1;
      });
      stepTimer = Timer(const Duration(milliseconds: 2200), () {
        if (mounted) setState(() => step = 2);
      });
      final pics = await compute(prepareAiPhoto, bytes);
      final res = await http
          .post(Uri.parse(workerUrl),
              headers: {'Content-Type': 'application/json', 'Origin': workerOrigin},
              body: jsonEncode({'image': base64Encode(pics['send']!), 'mime': 'image/jpeg'}))
          .timeout(const Duration(seconds: 25));
      Map data = {};
      try {
        data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      } catch (_) {}
      if (res.statusCode == 200 && data['remainingToday'] is num) setAiLeft((data['remainingToday'] as num).toInt());
      if (res.statusCode != 200) {
        if (data['code'] == 'ip_limit') setAiLeft(0);
        // The Worker says why Google refused; show it so the cause can be found.
        final code = '${data['code'] ?? ''}';
        return _fail('${data['error'] ?? 'Scan failed (${res.statusCode})'}${code.startsWith('upstream_') ? '\nCode: $code' : ''}');
      }
      if (data['items'] is! List || (data['items'] as List).isEmpty) {
        return _fail('Couldn\'t spot any food — get closer, add light, and try again.');
      }
      if (mounted) Navigator.pop(context, _AiResult(data, pics['thumb']!));
    } catch (e) {
      debugPrint('SaviorFuel scan: $e');
      _fail('Scan failed. Check your connection and try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = cam;
    final ready = c != null && c.value.isInitialized;
    Widget round(IconData icon, VoidCallback onTap, {Color color = Colors.white}) => IconButton(
          style: IconButton.styleFrom(backgroundColor: Colors.black45, padding: const EdgeInsets.all(12)),
          onPressed: onTap,
          icon: Icon(icon, color: color),
        );
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        if (frozen != null)
          Image.memory(frozen!, fit: BoxFit.cover, color: Colors.black38, colorBlendMode: BlendMode.darken)
        else if (ready)
          FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(width: c.value.previewSize!.height, height: c.value.previewSize!.width, child: CameraPreview(c)),
          ),
        if (frozen == null) const Center(child: SizedBox(width: 270, height: 200, child: CustomPaint(painter: _Corners()))),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Row(children: [
                round(Icons.close, () => Navigator.pop(context)),
                const Spacer(),
                if (ready)
                  round(torch ? Icons.flash_on : Icons.flash_off, () async {
                    torch = !torch;
                    try {
                      await c.setFlashMode(torch ? FlashMode.torch : FlashMode.off);
                    } catch (_) {}
                    setState(() {});
                  }, color: torch ? Colors.amber : Colors.white),
              ]),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(16)),
                child: frozen != null
                    ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        for (final (i, t) in ['Photo captured', 'Spotting foods', 'Estimating portions'].indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              i < step
                                  ? const Icon(Icons.check_circle, size: 16, color: Color(0xFFA6E36B))
                                  : i == step
                                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFA6E36B)))
                                      : const Icon(Icons.circle_outlined, size: 16, color: Colors.white38),
                              const SizedBox(width: 10),
                              Text(t, style: inter(14, color: Colors.white)),
                            ]),
                          ),
                      ])
                    : Text(status, textAlign: TextAlign.center, style: inter(13.5, color: Colors.white)),
              ),
              const SizedBox(height: 18),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                round(Icons.photo_library_outlined, _gallery),
                GestureDetector(
                  onTap: _capture,
                  child: Container(
                    width: 74,
                    height: 74,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
                    child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: busy ? Colors.white38 : Colors.white)),
                  ),
                ),
                const SizedBox(width: 48),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Corners extends CustomPainter {
  const _Corners();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFA6E36B)
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const l = 30.0;
    final w = size.width, h = size.height;
    for (final path in [
      Path()..moveTo(0, l)..lineTo(0, 0)..lineTo(l, 0),
      Path()..moveTo(w - l, 0)..lineTo(w, 0)..lineTo(w, l),
      Path()..moveTo(0, h - l)..lineTo(0, h)..lineTo(l, h),
      Path()..moveTo(w - l, h)..lineTo(w, h)..lineTo(w, h - l),
    ]) {
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

// ---- AI result sheet ----
class _AiItem {
  String name;
  double grams, baseGrams;
  Nut base;
  bool manual;
  String? matched;
  final TextEditingController nameC, amountC;
  _AiItem(this.name, this.grams, this.base, {this.manual = false})
      : baseGrams = grams,
        nameC = TextEditingController(text: name),
        amountC = TextEditingController(text: manual ? (base.cal > 0 ? '${tidyNum(base.cal)}' : '') : '${tidyNum(grams)}');
  Nut get macros => baseGrams > 0 ? base.scale(grams / baseGrams) : const Nut();
}

Future<void> _openAiSheet(BuildContext context, _AiResult result) async {
  double n(dynamic v) {
    final x = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    return (x != null && x.isFinite && x > 0) ? x : 0;
  }

  final items = <_AiItem>[
    for (final it in (result.data['items'] as List).whereType<Map>())
      _AiItem(
        '${it['name'] ?? 'Food'}',
        (n(it['grams']) > 0 ? n(it['grams']) : 100).roundToDouble(),
        Nut(cal: n(it['calories']), protein: n(it['protein_g']), carbs: n(it['carbs_g']), fat: n(it['fat_g']), fiber: n(it['fiber_g']), sugar: n(it['sugar_g']), sodium: n(it['sodium_mg'])),
      ),
  ];
  var category = AddTarget.categoryNow;
  var openCat = false;
  final note = '${result.data['note'] ?? ''}';

  await showSheet<void>(context, title: 'Scanned meal', builder: (ctx, set) {
    var cal = 0.0, p = 0.0, c = 0.0, f = 0.0;
    for (final it in items) {
      final m = it.macros;
      cal += m.cal;
      p += m.protein;
      c += m.carbs;
      f += m.fat;
    }
    final sum = p * 4 + c * 4 + f * 9;
    Widget col(String label, double g, double kcal, Color color) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(children: [
            Row(children: [Expanded(child: Text(label, style: inter(11.5, color: pal.dim))), Text('${g.round()}g', style: mono(11.5, color: pal.text))]),
            const SizedBox(height: 3),
            bar(sum > 0 ? kcal / sum : 0, color, height: 5),
          ]),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: () => showDialog<void>(context: ctx, builder: (d) => GestureDetector(onTap: () => Navigator.pop(d), child: InteractiveViewer(child: Image.memory(result.thumb, fit: BoxFit.contain)))),
          child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(result.thumb, width: 104, height: 104, fit: BoxFit.cover)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${cal.round()} kcal', style: osw(30, color: pal.accent)),
            col('Protein', p, p * 4, pal.protein),
            col('Carbs', c, c * 4, pal.carbs),
            col('Fat', f, f * 9, pal.fat),
          ]),
        ),
      ]),
      const SizedBox(height: 8),
      Text('${note.isEmpty ? '' : '$note '}Tap the photo to enlarge.', style: inter(12, color: pal.dim)),
      const SizedBox(height: 10),
      InkWell(
        onTap: () => set(() => openCat = !openCat),
        child: Row(children: [
          Text('Meal  ', style: inter(13, color: pal.dim)),
          Expanded(child: Text(categoryLabel(category), style: inter(14, w: FontWeight.w700))),
          Text('Change', style: inter(12, color: pal.accent, w: FontWeight.w600)),
        ]),
      ),
      if (openCat)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final m in mealCategories)
              Pill(m.label, active: m.id == category, onTap: () => set(() {
                    category = m.id;
                    openCat = false;
                  })),
          ]),
        ),
      const SizedBox(height: 10),
      for (final it in items)
        Container(
          key: ObjectKey(it),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: pal.panel2, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: field(it.nameC, 'Food name', maxLength: 60, onChanged: (v) => it.name = v)),
              const SizedBox(width: 8),
              Text('${it.macros.cal.round()} kcal', style: osw(15)),
              IconButton(onPressed: () => set(() => items.remove(it)), icon: Icon(Icons.close, size: 18, color: pal.dim)),
            ]),
            macroLine(it.macros.protein.round(), it.macros.carbs.round(), it.macros.fat.round()),
            const SizedBox(height: 8),
            Row(children: [
              if (!it.manual)
                IconButton.filledTonal(
                    onPressed: () => set(() {
                          final s = (it.baseGrams * 0.1 / 5).round() * 5;
                          it.grams = (it.grams - (s < 5 ? 5 : s)).clamp(0, 3000).toDouble();
                          it.amountC.text = '${tidyNum(it.grams)}';
                        }),
                    icon: const Icon(Icons.remove, size: 16)),
              SizedBox(
                width: 78,
                child: field(it.amountC, '0', number: true, onChanged: (v) => set(() {
                      final x = (double.tryParse(v) ?? 0).clamp(0, 5000).toDouble();
                      if (it.manual) {
                        it.grams = 100;
                        it.baseGrams = 100;
                        it.base = Nut(cal: x);
                      } else {
                        it.grams = x.clamp(0, 3000).toDouble();
                      }
                    })),
              ),
              if (!it.manual)
                IconButton.filledTonal(
                    onPressed: () => set(() {
                          final s = (it.baseGrams * 0.1 / 5).round() * 5;
                          it.grams = (it.grams + (s < 5 ? 5 : s)).clamp(0, 3000).toDouble();
                          it.amountC.text = '${tidyNum(it.grams)}';
                        }),
                    icon: const Icon(Icons.add, size: 16)),
              Text(it.manual ? ' kcal' : ' g', style: inter(12, color: pal.dim)),
              const Spacer(),
              if (!it.manual)
                for (final m in [0.5, 1.0, 1.5])
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: GestureDetector(
                      onTap: () => set(() {
                        it.grams = (it.baseGrams * m).roundToDouble();
                        it.amountC.text = '${tidyNum(it.grams)}';
                      }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                        decoration: BoxDecoration(
                            color: it.grams == (it.baseGrams * m).roundToDouble() ? pal.accent : pal.panel3, borderRadius: BorderRadius.circular(8)),
                        child: Text('×${tidyNum(m)}', style: mono(11, color: it.grams == (it.baseGrams * m).roundToDouble() ? pal.onAccent : pal.text)),
                      ),
                    ),
                  ),
            ]),
            TextButton(
              style: TextButton.styleFrom(alignment: Alignment.centerLeft, padding: EdgeInsets.zero),
              onPressed: () async {
                final pick = await openFoodSearch(ctx, replacing: true);
                if (pick == null) return;
                set(() {
                  final t = pick.total;
                  final g = pick.unit.grams;
                  it.name = pick.name;
                  it.nameC.text = pick.name;
                  it.manual = g == null;
                  it.grams = g == null ? 100 : (g * pick.qty).roundToDouble();
                  it.baseGrams = it.grams;
                  it.base = t;
                  it.matched = pick.name;
                  it.amountC.text = it.manual ? '${t.cal.round()}' : '${tidyNum(it.grams)}';
                });
                toast('Swapped to ${pick.name}');
              },
              child: Text(it.matched != null ? '✓ From food list · tap to change' : 'AI estimate · tap to find a match ›',
                  style: inter(12, color: it.matched != null ? pal.accent : pal.dim)),
            ),
          ]),
        ),
      OutlinedButton(
          onPressed: () => set(() => items.add(_AiItem('', 100, const Nut(), manual: true))),
          child: Text('+ Add another item', style: inter(13, color: pal.accent))),
      const SizedBox(height: 8),
      Text('Estimates from a photo. Check portions before logging.', textAlign: TextAlign.center, style: inter(11.5, color: pal.faint)),
      const SizedBox(height: 10),
      PrimaryButton(cal > 0 ? '+ Log meal · ${cal.round()} kcal' : '+ Log meal', onTap: () {
        final now = DateTime.now().millisecondsSinceEpoch;
        final good = items.where((it) => it.name.trim().isNotEmpty && it.grams > 0 && it.macros.cal > 0).toList();
        if (good.isEmpty) return;
        final photoId = newId('p');
        final stamp = stampForDay(AddTarget.dayNow, now);
        for (final it in good) {
          final m = it.macros;
          store.meals.add(Meal(
            id: newId('m'),
            name: it.name.trim(),
            calories: m.cal.round(),
            protein: m.protein.round(),
            carbs: m.carbs.round(),
            fat: m.fat.round(),
            fiber: m.fiber.round(),
            sugar: m.sugar.round(),
            sodium: m.sodium.round(),
            category: category,
            loggedAt: stamp,
            photoId: photoId,
          ));
        }
        store.addPhoto(photoId, result.thumb);
        store.setGroupCollapsed(category, false);
        store.save();
        buzz();
        AddTarget.category = null;
        Navigator.pop(ctx);
      }),
    ]);
  });
}
