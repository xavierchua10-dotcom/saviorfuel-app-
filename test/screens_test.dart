// Draws the main screens with sample data and saves them as PNGs.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saviorfuel/foods.dart';
import 'package:saviorfuel/main.dart';
import 'package:saviorfuel/store.dart';

Future<void> _fonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest) {
    final loader = FontLoader(family['family'] as String);
    for (final font in family['fonts'] as List) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

void _sample() {
  store.appSettings = {...defaultAppSettings, 'welcomed': true, 'signinNudgeDismissed': true, 'name': 'Savior'};
  final now = DateTime.now();
  var n = 0;
  void add(int daysAgo, int hour, String name, String cat, int cal, int p, int c, int f) {
    final t = DateTime(now.year, now.month, now.day - daysAgo, hour);
    store.meals.add(Meal(
        id: 'm${n++}', name: name, category: cat, calories: cal, protein: p, carbs: c, fat: f,
        loggedAt: t.isAfter(now) ? now.millisecondsSinceEpoch : t.millisecondsSinceEpoch));
  }

  store.meals = [];
  for (var d = 0; d < 6; d++) {
    add(d, 8, 'Nasi lemak', 'breakfast', 520, 14, 62, 24);
    add(d, 12, 'Chicken rice', 'lunch', 610 + d * 40, 32, 70, 20);
    if (d != 0) add(d, 19, 'Mee goreng', 'dinner', 660, 20, 80, 28);
  }
  add(0, 11, 'Teh tarik', 'morning-snack', 140, 4, 22, 4);
  store.water = {todayKey(): 1250};
  store.weights = {dateKeyDaysAgo(20): 72, dateKeyDaysAgo(10): 71.2, todayKey(): 70.4};
}

void main() {
  testWidgets('screens', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await _fonts();
      await loadFoodRules();
    });
    _sample();

    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 400));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      }
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> shot(String name) async {
      await settle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    }

    await tester.pumpWidget(const SaviorFuelApp());
    await shot('1_log');
    await tester.tap(find.byTooltip('Add food'));
    await shot('2_add');
    await tester.tapAt(const Offset(20, 40));
    await settle();
    for (final (i, label) in ['History', 'Insights', 'Profile'].indexed) {
      await tester.tap(find.text(label).last);
      await shot('${i + 3}_${label.toLowerCase()}');
    }

    store.appSettings['appTheme'] = 'dark';
    store.touch();
    await tester.tap(find.text('Log').last);
    await shot('6_log_dark');
    // Leave no repeating animation or timer running.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
