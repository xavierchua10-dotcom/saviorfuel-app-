// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// "What should I eat?" ideas for the Log tab. They come from the built-in food files, so they are
// free (no AI call) and work offline. Tapping an idea opens the normal Add Meal sheet.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'foods.dart';
import 'search.dart' show logFood;
import 'store.dart';
import 'ui.dart';

enum IdeaKind { breakfast, main, snack }

/// Which kind of meal fits the time of day (same clock rules as the Add Meal sheet).
IdeaKind ideaKindNow() {
  final h = DateTime.now().hour;
  if (h >= 21) return IdeaKind.snack;
  final c = suggestCategoryForNow();
  if (c == 'breakfast') return IdeaKind.breakfast;
  if (c.contains('snack')) return IdeaKind.snack;
  return IdeaKind.main;
}

String ideaMealWord(IdeaKind k, {bool withArticle = false}) => switch (k) {
      IdeaKind.breakfast => 'breakfast',
      IdeaKind.snack => withArticle ? 'a snack' : 'snack',
      IdeaKind.main => DateTime.now().hour < 16 ? 'lunch' : 'dinner',
    };

const _files = {
  IdeaKind.breakfast: ['rice-noodles-breakfast'],
  IdeaKind.main: [
    'malaysian-part1-malay', 'malaysian-part2-chinese-kopitiam', 'malaysian-part3-indian-mamak', 'malaysian-part4-nyonya-east-malaysia',
    'malaysian-dishes', 'western-staples',
  ],
  IdeaKind.snack: ['nutrition-part7-snacks-bakery-fitness'],
};

final _pools = <IdeaKind, List<Food>>{};

Future<List<Food>> _pool(IdeaKind kind) async {
  final have = _pools[kind];
  if (have != null) return have;
  final out = <Food>[];
  for (final file in _files[kind]!) {
    try {
      final text = await rootBundle.loadString('assets/foods/$file.txt');
      for (final line in const LineSplitter().convert(text)) {
        if (line.isEmpty || line.startsWith('#')) continue;
        final p = line.split('|');
        if (p.length < 9 || p[0].isEmpty) continue;
        double n(int i) {
          final v = double.tryParse(p[i].trim());
          return v != null && v > 0 ? v : 0;
        }

        final g = n(2);
        final hasUnit = RegExp(r'(^|\s|\d)(g|ml)$', caseSensitive: false).hasMatch(p[1]);
        out.add(Food(
          name: p[0],
          source: 'saved',
          builtin: true,
          servingLabel: p[1] + ((g > 0 && !hasUnit) ? ' (${tidyNum(g)} g)' : ''),
          nut: Nut(cal: n(3), protein: n(4), carbs: n(5), fat: n(6), sugar: n(7), sodium: n(8)),
        ));
      }
    } catch (_) {}
  }
  return _pools[kind] = out;
}

/// Up to three foods that fit what is left today, leaning to the most protein for the calories.
Future<List<Food>> mealIdeas({required IdeaKind kind, required double calLeft, required double proteinLeft}) async {
  if (calLeft <= 0) return [];
  final pool = await _pool(kind);
  final (minCal, maxCal, minP) = switch (kind) {
    IdeaKind.breakfast => (200.0, 750.0, 8.0),
    IdeaKind.main => (300.0, 850.0, 15.0),
    IdeaKind.snack => (80.0, 320.0, 6.0),
  };
  List<Food> fit(double pMin) => [
        for (final f in pool)
          if (f.nut.cal >= minCal && f.nut.cal <= math.min(maxCal, calLeft + 40) && f.nut.protein >= pMin) f,
      ];
  var cands = fit(minP);
  if (cands.length < 3) cands = fit(2);
  if (cands.isEmpty) return [];
  // The same picks all day, a fresh set tomorrow.
  final rnd = math.Random((todayKey().hashCode ^ kind.index).abs());
  final scored = [
    for (final f in cands)
      (f, f.nut.protein / f.nut.cal * 200 + math.min(f.nut.protein, math.max(proteinLeft, 0)) / 10 + rnd.nextDouble() * 1.5),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final out = <Food>[];
  final seen = <String>{};
  for (final (f, _) in scored) {
    final word = splitFoodName(f.name).main.toLowerCase().split(RegExp(r'\s+')).first;
    if (!seen.add(word)) continue; // not three kinds of the same dish
    out.add(f);
    if (out.length == 3) break;
  }
  return out;
}

/// The sheet behind "See ideas for lunch ›".
Future<void> openIdeasSheet(BuildContext context, {required IdeaKind kind, required double calLeft, required double proteinLeft}) async {
  final ideas = await mealIdeas(kind: kind, calLeft: calLeft, proteinLeft: proteinLeft);
  if (!context.mounted) return;
  final word = ideaMealWord(kind);
  await showSheet<void>(
    context,
    title: '${word[0].toUpperCase()}${word.substring(1)} ideas',
    builder: (ctx, _) {
      if (ideas.isEmpty) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(calLeft <= 0 ? 'You have hit your calories for today, so there is nothing to add.' : 'Nothing in the built-in list fits what is left. Try the search.', style: inter(14, color: pal.dim, height: 1.4)),
        );
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(calLeft < 90000 ? 'Fits your ${commas(calLeft)} kcal left' : 'From the built-in food list', style: inter(13, color: pal.dim)),
        const SizedBox(height: 6),
        for (final f in ideas)
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              Navigator.pop(ctx);
              logFood(context, f);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                foodThumb(f.name),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(splitFoodName(tidyName(f.name)).main, maxLines: 2, overflow: TextOverflow.ellipsis, style: inter(15, w: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text('${commas(f.nut.cal)} kcal · ${tidyNum(f.nut.protein)} g protein · ${f.servingLabel}', maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(12.5, color: pal.dim)),
                  ]),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: pal.accentDim),
                  child: Icon(Icons.add, color: pal.light ? pal.accent : pal.text),
                ),
              ]),
            ),
          ),
        const SizedBox(height: 4),
        Text('Estimates from the built-in food list.', style: inter(12, color: pal.faint)),
      ]);
    },
  );
}
