// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// The Log tab: today's numbers, one row per meal, water.
import 'package:flutter/material.dart';

import 'foods.dart';
import 'ideas.dart';
import 'meal_sheet.dart';
import 'store.dart';
import 'tell.dart';
import 'ui.dart';

/// The rows on the Log tab, in the order of the day.
const logSlots = [
  ('Breakfast', ['breakfast']),
  ('Morning snack', ['morning-snack']),
  ('Lunch', ['lunch']),
  ('Evening snack', ['evening-snack']),
  ('Dinner', ['dinner']),
];

/// The slot a "+" on that row adds to.
String slotCategory(List<String> ids) => ids.length == 1 ? ids.first : (DateTime.now().hour < 15 ? ids.first : ids.last);

class LogTab extends StatefulWidget {
  final void Function(String category) onAdd;
  const LogTab({super.key, required this.onAdd});
  @override
  State<LogTab> createState() => _LogTabState();
}

class _LogTabState extends State<LogTab> {
  final open = <String>{};

  @override
  Widget build(BuildContext context) {
    final today = todayKey();
    final meals = store.mealsForDay(today);
    final t = totalsFor(meals);
    final g = store.goals;
    final goal = g['calories']!;
    final over = goal > 0 && t.calories > goal;
    final water = store.waterFor(today);
    final waterGoal = (g['water'] ?? 2500).round();

    final known = {for (final s in logSlots) ...s.$2};
    final other = meals.where((m) => !known.contains(m.category)).toList();
    final rows = [
      for (final (name, ids) in logSlots) (name, ids, meals.where((m) => ids.contains(m.category)).toList()),
      if (other.isNotEmpty) ('Other', <String>[], other),
    ];

    Widget macro(String label, double v, num gl, Color color) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: inter(12, color: pal.dim)),
            const SizedBox(height: 5),
            bar(gl > 0 ? v / gl : 0, color, height: 7),
            const SizedBox(height: 5),
            Text('${v.round()} / ${gl.round()} g', style: inter(13, w: FontWeight.w600)),
          ]),
        );

    // The greeting: what is left today, and one link to ideas (built-in foods, no AI).
    final name = '${store.appSettings['name'] ?? ''}'.trim();
    final hour = DateTime.now().hour;
    final hello = hour < 12 ? 'Good morning' : (hour < 18 ? 'Good afternoon' : (hour < 21 ? 'Good evening' : 'Good night'));
    final calLeft = goal > 0 ? goal - t.calories : 99999.0;
    final proteinGoal = g['protein'] ?? 0;
    final proteinLeft = proteinGoal > 0 ? (proteinGoal - t.protein).clamp(0, 99999).toDouble() : 0.0;
    final kind = ideaKindNow();
    final sentence = [
      if (goal <= 0) '${commas(t.calories)} kcal eaten today.' else if (over) 'You are ${commas(t.calories - goal)} kcal over today.' else '${commas(goal - t.calories)} kcal left today.',
      if (proteinGoal > 0) (proteinLeft > 20 ? 'Protein is ${proteinLeft.round()} g behind.' : 'Protein is on track.'),
    ].join(' ');

    return ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name.isEmpty ? hello : '$hello, $name', style: osw(28, height: 1.15)),
          const SizedBox(height: 4),
          Text(sentence, style: inter(14, color: pal.dim, height: 1.4)),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => openIdeasSheet(context, kind: kind, calLeft: calLeft.toDouble(), proteinLeft: proteinLeft),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.auto_awesome, size: 16, color: pal.accent),
                const SizedBox(width: 6),
                Text('See ideas for ${ideaMealWord(kind)} ›', style: inter(14, color: pal.accent, w: FontWeight.w700)),
              ]),
            ),
          ),
        ]),
      ),
      AppCard(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Today', style: inter(14, color: pal.dim)),
          Text.rich(TextSpan(style: osw(42, height: 1.15, color: over ? pal.danger : null), children: [
            TextSpan(text: commas(t.calories)),
            TextSpan(text: goal > 0 ? ' / ${commas(goal)} kcal' : ' kcal eaten', style: osw(22, color: pal.dim)),
          ])),
          const SizedBox(height: 14),
          bar(goal > 0 ? t.calories / goal : 0, over ? pal.danger : pal.accent, height: 14),
          const SizedBox(height: 14),
          Row(children: [
            macro('Protein', t.protein, g['protein']!, pal.protein),
            const SizedBox(width: 12),
            macro('Carbs', t.carbs, g['carbs']!, pal.carbs),
            const SizedBox(width: 12),
            macro('Fat', t.fat, g['fat']!, pal.fat),
          ]),
        ]),
      ),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        onTap: () => openTellSavior(context),
        child: Row(children: [
          Icon(Icons.auto_awesome, size: 20, color: pal.accent),
          const SizedBox(width: 12),
          Expanded(child: Text('Tell me what you ate, or ask me…', style: inter(15, color: pal.dim))),
          Icon(Icons.photo_camera_outlined, size: 20, color: pal.dim),
        ]),
      ),
      AppCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: pal.panel2, indent: 14, endIndent: 14),
            _slot(rows[i].$1, rows[i].$2, rows[i].$3),
          ],
        ]),
      ),
      AppCard(
        padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: 'Water  ', style: osw(18)),
                TextSpan(text: '${fmtWater(water)} / ${fmtWater(waterGoal)}', style: inter(13, color: pal.dim)),
              ])),
              const SizedBox(height: 8),
              bar(waterGoal > 0 ? water / waterGoal : 0, pal.water, height: 7),
            ]),
          ),
          const SizedBox(width: 10),
          if (water > 0)
            IconButton(
              tooltip: 'Remove 250 ml',
              onPressed: () {
                store.addWater(today, -250);
                buzz();
              },
              icon: Icon(Icons.remove, color: pal.water),
            ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: pal.water.withValues(alpha: 0.13), foregroundColor: pal.water, minimumSize: const Size(0, 44)),
            onPressed: () {
              store.addWater(today, 250);
              buzz();
            },
            child: Text('+250 ml', style: inter(14, w: FontWeight.w700, color: pal.water)),
          ),
        ]),
      ),
    ]);
  }

  Widget _slot(String name, List<String> ids, List<Meal> items) {
    final isOpen = open.contains(name) && items.isNotEmpty;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
        child: Row(children: [
          Expanded(
            child: InkWell(
              onTap: items.isEmpty
                  ? (ids.isEmpty ? null : () => widget.onAdd(slotCategory(ids)))
                  : () => setState(() => isOpen ? open.remove(name) : open.add(name)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Text(name, style: osw(18)),
                        if (items.isNotEmpty) Icon(isOpen ? Icons.expand_less : Icons.expand_more, size: 19, color: pal.dim),
                      ]),
                      Text(items.isEmpty ? 'Nothing yet' : items.map((m) => splitFoodName(tidyName(m.name)).main).join(', '),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(13, color: pal.dim)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  if (items.isNotEmpty) Text(commas(totalsFor(items).calories), style: inter(14, w: FontWeight.w600)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (ids.isNotEmpty)
            IconButton(
              tooltip: 'Add to ${name.toLowerCase()}',
              style: IconButton.styleFrom(backgroundColor: pal.accentDim, foregroundColor: pal.light ? pal.accent : pal.text, fixedSize: const Size(44, 44)),
              onPressed: () => widget.onAdd(slotCategory(ids)),
              icon: const Icon(Icons.add),
            ),
        ]),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 200),
        alignment: Alignment.topCenter,
        child: isOpen ? Column(children: [for (final m in items) MealRow(m)]) : const SizedBox(width: double.infinity),
      ),
    ]);
  }
}

String fmtWater(int ml) => ml >= 1000 ? '${tidyNum((ml / 10).round() / 100)} L' : '$ml ml';

/// Swipe left to delete, tap to edit.
class MealRow extends StatelessWidget {
  final Meal m;
  const MealRow(this.m, {super.key});

  @override
  Widget build(BuildContext context) {
    final photo = store.photoBytes(m.photoId);
    return Dismissible(
      key: ValueKey('row_${m.id}'),
      direction: DismissDirection.endToStart,
      background: Container(color: pal.danger, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: Text('Delete', style: inter(13, color: Colors.white, w: FontWeight.w700))),
      onDismissed: (_) => deleteMeal(m),
      child: InkWell(
        onTap: () => openMealSheet(context, editing: m),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(children: [
            photo != null
                ? ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(photo, width: 40, height: 40, fit: BoxFit.cover))
                : foodThumb(m.name, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tidyName(m.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(14, w: FontWeight.w600)),
                macroLine(m.protein, m.carbs, m.fat, size: 11.5),
              ]),
            ),
            const SizedBox(width: 8),
            Text('${m.calories}', style: inter(14, w: FontWeight.w600)),
            Icon(Icons.chevron_right, size: 18, color: pal.faint),
          ]),
        ),
      ),
    );
  }
}
