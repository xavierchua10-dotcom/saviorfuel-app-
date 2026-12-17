// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// History: this week, a timeline of days, a month calendar and the day view.
import 'dart:math';

import 'package:flutter/material.dart';

import 'foods.dart';
import 'meal_sheet.dart';
import 'scan.dart';
import 'store.dart';
import 'ui.dart';

Color statusColor(String s) => s == 'on' ? pal.accent : (s == 'over' ? pal.danger : (s == 'low' ? pal.protein : pal.panel3));

class HistoryTab extends StatefulWidget {
  const HistoryTab({super.key});
  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  bool finding = false;
  String query = '';
  int shown = 14;
  final filter = TextEditingController();
  final open = <String>{todayKey()};

  @override
  Widget build(BuildContext context) {
    final map = store.dayStats();
    final goal = store.goals['calories']!;
    final q = query.trim().toLowerCase();
    final keys = map.keys.toList()..sort((a, b) => b.compareTo(a));
    final matches = q.isEmpty ? keys : keys.where((k) => map[k]!.meals.any((m) => m.name.toLowerCase().contains(q))).toList();
    final list = matches.take(q.isEmpty ? shown : 60).toList();

    // This week, Monday to Sunday.
    final now = dateOfKey(todayKey());
    final week = [for (var i = 0; i < 7; i++) addDaysKey(todayKey(), i - (now.weekday - 1))];
    final top = week.fold<double>(goal.toDouble(), (s, k) => max(s, map[k]?.calories ?? 0));

    final children = <Widget>[
      Row(children: [
        Expanded(child: Text('History', style: osw(30))),
        IconButton(
          tooltip: 'Find a food',
          onPressed: () => setState(() {
            finding = !finding;
            if (!finding) {
              query = '';
              filter.clear();
            }
          }),
          icon: Icon(finding ? Icons.search_off : Icons.search, color: pal.text),
        ),
        IconButton(tooltip: 'Calendar', onPressed: () => _openCalendar(context), icon: Icon(Icons.calendar_month, color: pal.text)),
      ]),
      const SizedBox(height: 8),
      if (finding)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: field(filter, 'Filter by food, e.g. laksa', autofocus: true, onChanged: (v) => setState(() => query = v)),
        ),
    ];

    if (keys.isEmpty) {
      children.add(Padding(padding: const EdgeInsets.all(30), child: Text('No meal history yet. Logged meals will show up here.', textAlign: TextAlign.center, style: inter(14, color: pal.dim))));
      return ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: children);
    }

    if (q.isEmpty) {
      children.add(AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('This week, kcal a day', style: inter(13, color: pal.dim)),
          const SizedBox(height: 10),
          SizedBox(
            height: 110,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < 7; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: map.containsKey(week[i]) ? () => openDay(context, week[i]) : null,
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Container(
                        height: map.containsKey(week[i]) && top > 0 ? max(4.0, map[week[i]]!.calories / top * 86) : 4,
                        decoration: BoxDecoration(
                          color: !map.containsKey(week[i]) ? pal.panel2 : (week[i] == todayKey() ? pal.accent : pal.accent.withValues(alpha: 0.45)),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(weekdayShort[i][0], style: inter(11, color: pal.dim)),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        ]),
      ));
    }

    if (list.isNotEmpty) {
      children.add(AppCard(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(children: [
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) Divider(height: 1, color: pal.panel2, indent: 16, endIndent: 16),
            _day(context, map[list[i]]!, q),
          ],
        ]),
      ));
    }
    if (q.isNotEmpty && matches.isEmpty) {
      children.add(Padding(padding: const EdgeInsets.all(24), child: Text('No days with that food.', textAlign: TextAlign.center, style: inter(13, color: pal.dim))));
    }
    if (q.isEmpty && matches.length > shown) {
      children.add(TextButton(onPressed: () => setState(() => shown += 21), child: Text('Show earlier', style: inter(14, color: pal.accent, w: FontWeight.w700))));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: children);
  }

  /// One day in the list; tap to see what was eaten.
  Widget _day(BuildContext context, DayStats d, String q) {
    final k = d.key;
    final isOpen = q.isNotEmpty || open.contains(k);
    final meals = store.mealsForDay(k).reversed.where((m) => q.isEmpty || m.name.toLowerCase().contains(q)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        onTap: q.isNotEmpty ? () => openDay(context, k) : () => setState(() => isOpen ? open.remove(k) : open.add(k)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          child: Row(children: [
            Expanded(child: Text(formatDateLabel(k), style: osw(18))),
            Text('${commas(d.calories)} kcal', style: inter(14, w: FontWeight.w600)),
            const SizedBox(width: 8),
            Icon(isOpen ? Icons.expand_more : Icons.chevron_right, size: 20, color: pal.dim),
          ]),
        ),
      ),
      if (isOpen) ...[
        for (final m in meals)
          InkWell(
            onTap: () => openMealSheet(context, editing: m),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(children: [
                Expanded(child: Text(tidyName(m.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(14, color: pal.dim))),
                Text('${m.calories.round()} kcal', style: inter(14, color: pal.dim)),
              ]),
            ),
          ),
        if (q.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Row(children: [
              TextButton(
                  onPressed: () => openAddSheet(context, day: k == todayKey() ? null : k),
                  child: Text('+ Add food', style: inter(13, color: pal.accent, w: FontWeight.w700))),
              const Spacer(),
              TextButton(onPressed: () => openDay(context, k), child: Text('Day details', style: inter(13, color: pal.accent, w: FontWeight.w700))),
            ]),
          ),
      ],
    ]);
  }
}

Future<void> _openCalendar(BuildContext context) async {
  final map = store.dayStats();
  final goal = store.goals['calories']!;
  final now = DateTime.now();
  var month = DateTime(now.year, now.month);
  final picked = await showSheet<String>(context, title: 'Calendar', builder: (ctx, set) {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = month.weekday - 1;
    final isCurrent = month.year == now.year && month.month == now.month;
    return Column(children: [
      Row(children: [
        IconButton(onPressed: () => set(() => month = DateTime(month.year, month.month - 1)), icon: Icon(Icons.chevron_left, color: pal.text)),
        Expanded(child: Text('${monthLong[month.month - 1]} ${month.year}', textAlign: TextAlign.center, style: osw(17))),
        IconButton(onPressed: isCurrent ? null : () => set(() => month = DateTime(month.year, month.month + 1)), icon: const Icon(Icons.chevron_right)),
      ]),
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 5,
        crossAxisSpacing: 5,
        children: [
          for (final l in ['M', 'T', 'W', 'T', 'F', 'S', 'S']) Center(child: Text(l, style: mono(11))),
          for (var i = 0; i < lead; i++) const SizedBox(),
          for (var d = 1; d <= days; d++)
            Builder(builder: (_) {
              final key = keyOf(DateTime(month.year, month.month, d, 12));
              final info = map[key];
              final color = info == null ? null : statusColor(dayStatus(info.calories, goal));
              return InkWell(
                onTap: info == null ? null : () => Navigator.pop(ctx, key),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color?.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(10),
                    border: key == todayKey() ? Border.all(color: pal.text, width: 1.5) : null,
                  ),
                  child: Text('$d',
                      style: mono(12, w: FontWeight.w700, color: color != null ? pal.onAccent : (key.compareTo(todayKey()) > 0 ? pal.line : pal.text))),
                ),
              );
            }),
        ],
      ),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final (s, l) in [('on', 'On goal'), ('low', 'Low'), ('over', 'Over')]) ...[
          Container(width: 10, height: 10, decoration: BoxDecoration(color: statusColor(s), shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(l, style: inter(12, color: pal.dim)),
          const SizedBox(width: 14),
        ],
      ]),
    ]);
  });
  if (picked != null && context.mounted) openDay(context, picked);
}

void openDay(BuildContext context, String key) {
  Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _DayPage(dayKey: key)));
}

class _DayPage extends StatelessWidget {
  final String dayKey;
  const _DayPage({required this.dayKey});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final meals = store.mealsForDay(dayKey);
        final g = store.goals;
        final t = totalsFor(meals);
        final st = dayStatus(t.calories, g['calories']!);
        final date = dateOfKey(dayKey);
        final rel = formatDateLabel(dayKey);
        final name = (rel == 'Today' || rel == 'Yesterday') ? rel : weekdayLong[date.weekday - 1];

        Widget macro(String l, double v, num goal, Color c) => Expanded(
              child: AppCard(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  Text('${v.round()}g', style: osw(20)),
                  Text(l, style: inter(12, color: pal.dim)),
                  const SizedBox(height: 8),
                  bar(goal > 0 ? v / goal : 0, c, height: 4),
                ]),
              ),
            );

        Widget row(Meal m) => AppCard(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
              onTap: () => openMealSheet(context, editing: m),
              child: Row(children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: pal.accent, shape: BoxShape.circle)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tidyName(m.name), style: inter(14, w: FontWeight.w600)),
                    Text('P${m.protein} · C${m.carbs} · F${m.fat}', style: mono(11)),
                  ]),
                ),
                Text('${m.calories}', style: osw(18)),
                Text(' kcal', style: mono(10)),
                PopupMenuButton<String>(
                  color: pal.panel3,
                  icon: Icon(Icons.more_horiz, color: pal.dim),
                  onSelected: (v) {
                    if (v == 'edit') openMealSheet(context, editing: m);
                    if (v == 'copy') copyMealToToday(m);
                    if (v == 'delete') requestDeleteMeal(context, m);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'edit', child: Text('Edit', style: inter(14))),
                    if (dayKey != todayKey()) PopupMenuItem(value: 'copy', child: Text('Copy to today', style: inter(14))),
                    PopupMenuItem(value: 'delete', child: Text('Delete', style: inter(14, color: pal.danger))),
                  ],
                ),
              ]),
            );

        final other = meals.where((m) => !mealCategories.any((c) => c.id == m.category)).toList();
        return Scaffold(
          backgroundColor: pal.bg,
          appBar: AppBar(
            backgroundColor: pal.bg,
            foregroundColor: pal.text,
            title: Text('${weekdayShort[date.weekday - 1]} ${date.day} ${monthShort[date.month - 1]}'.toUpperCase(), style: mono(12, spacing: 2, w: FontWeight.w700)),
          ),
          body: GestureDetector(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
              Text(name, style: osw(32)),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(commas(t.calories), style: osw(52, color: pal.accent)),
                Padding(padding: const EdgeInsets.only(bottom: 10, left: 6), child: Text('/ ${commas(g['calories']!)} kcal', style: mono(13))),
                const Spacer(),
                if (st != 'none')
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(border: Border.all(color: statusColor(st)), borderRadius: BorderRadius.circular(99)),
                    child: Text(st == 'on' ? 'ON GOAL' : (st == 'over' ? 'OVER' : 'LOW'), style: mono(10.5, color: statusColor(st), w: FontWeight.w700)),
                  ),
              ]),
              bar(g['calories']! > 0 ? t.calories / g['calories']! : 0, statusColor(st)),
              const SizedBox(height: 14),
              Row(children: [macro('Protein', t.protein, g['protein']!, pal.protein), macro('Carbs', t.carbs, g['carbs']!, pal.carbs), macro('Fat', t.fat, g['fat']!, pal.fat)]),
              const SizedBox(height: 14),
              if (meals.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('Nothing logged this day', textAlign: TextAlign.center, style: inter(14, color: pal.dim))),
              for (final c in mealCategories)
                if (meals.any((m) => m.category == c.id)) ...[sectionLabel(c.label), ...meals.where((m) => m.category == c.id).map(row)],
              if (other.isNotEmpty) ...[sectionLabel('Other'), ...other.map(row)],
              if (dayKey != todayKey() && meals.isNotEmpty) ...[
                const SizedBox(height: 12),
                PrimaryButton('Copy day to today', onTap: () {
                  final now = DateTime.now().millisecondsSinceEpoch;
                  for (final m in meals) {
                    store.meals.add(m.copy(id: newId('m'), loggedAt: now));
                  }
                  store.save();
                  buzz();
                  toast('Copied ${meals.length} meal${meals.length == 1 ? '' : 's'} to today');
                }),
              ],
            ]),
          ),
        );
      },
    );
  }
}
