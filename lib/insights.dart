// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Insights: today's balance, then weight, meal split, the week and top foods.
import 'dart:math';

import 'package:flutter/material.dart';

import 'foods.dart';
import 'profile.dart';
import 'share_cards.dart';
import 'store.dart';
import 'ui.dart';

class DayTotal {
  final String key, label;
  final Totals t;
  final bool logged, isToday;
  DayTotal(this.key, this.label, this.t, this.logged, this.isToday);
}

/// The last 7 days, oldest first.
class WeekData {
  final List<DayTotal> days;
  WeekData._(this.days);

  factory WeekData() => WeekData._([
        for (var i = 6; i >= 0; i--)
          () {
            final k = dateKeyDaysAgo(i);
            final meals = store.mealsForDay(k);
            return DayTotal(k, weekdayShort[dateOfKey(k).weekday - 1], totalsFor(meals), meals.isNotEmpty, i == 0);
          }(),
      ]);

  List<DayTotal> get logged => days.where((d) => d.logged).toList();
  double avg(double Function(Totals) f) => logged.isEmpty ? 0 : logged.fold<double>(0, (s, d) => s + f(d.t)) / logged.length;
  int get onTarget => logged.where((d) => dayStatus(d.t.calories, store.goals['calories']!) == 'on').length;
  double get highest => days.fold<double>(0, (s, d) => max(s, d.t.calories));
}

List<({String name, int n})> topFoods([int count = 3]) {
  final m = <String, ({String name, int n})>{};
  for (final meal in store.meals) {
    final k = meal.name.trim().toLowerCase();
    final cur = m[k];
    m[k] = (name: tidyName(meal.name), n: (cur?.n ?? 0) + 1);
  }
  final list = m.values.toList()..sort((a, b) => b.n - a.n);
  return list.take(count).toList();
}

class InsightsTab extends StatefulWidget {
  const InsightsTab({super.key});
  @override
  State<InsightsTab> createState() => _InsightsTabState();
}

class _InsightsTabState extends State<InsightsTab> {
  bool weekSplit = false, more = false;

  @override
  Widget build(BuildContext context) {
    final g = store.goals;
    final t = totalsFor(store.mealsForDay(todayKey()));
    final week = WeekData();
    final streak = store.streak(store.dayStats());
    final imperial = store.appSettings['unit'] == 'imperial';
    final unit = imperial ? 'lb' : 'kg';
    double conv(num kg) => imperial ? kgToLb(kg) : kg.toDouble();
    final series = store.weightSeries();
    final weight = series.isEmpty ? '–' : '${tidyNum((conv(series.last.value) * 10).round() / 10)}';

    Widget balance(String name, double v, num goal, Color color) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('$name ${pctUncapped(v, goal)}%', style: inter(14, w: FontWeight.w600)),
              const Spacer(),
              Text('${v.round()} / ${goal.round()} g', style: inter(14, color: pal.dim)),
            ]),
            const SizedBox(height: 6),
            bar(goal > 0 ? v / goal : 0, color, height: 12),
          ]),
        );

    Widget tile(String value, String note, {String? action, VoidCallback? onTap}) => Expanded(
          child: AppCard(
            margin: EdgeInsets.zero,
            onTap: onTap,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value, style: osw(30)),
              Text(note, style: inter(13, color: pal.dim)),
              if (action != null) Text(action, style: inter(13, color: pal.accent, w: FontWeight.w700)),
            ]),
          ),
        );

    return ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: [
      Text('Insights', style: osw(30)),
      const SizedBox(height: 10),
      AppCard(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Today\'s balance', style: osw(18)),
          balance('Protein', t.protein, g['protein']!, pal.protein),
          balance('Carbs', t.carbs, g['carbs']!, pal.carbs),
          balance('Fat', t.fat, g['fat']!, pal.fat),
        ]),
      ),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          tile(commas(week.avg((x) => x.calories)), 'average kcal a day'),
          const SizedBox(width: 12),
          tile(series.isEmpty ? '–' : '$weight $unit', 'your weight', action: '+ Log weight', onTap: () => openWeightSheet(context)),
        ]),
      ),
      const SizedBox(height: 12),
      if (store.meals.isNotEmpty)
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          onTap: () => setState(() => more = !more),
          child: Row(children: [
            Expanded(child: Text('More details', style: osw(18))),
            Icon(more ? Icons.expand_less : Icons.expand_more, color: pal.dim),
          ]),
        ),
      if (more && store.meals.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('${week.onTarget} of ${week.logged.length} days on goal this week · best streak ${streak.best}', textAlign: TextAlign.center, style: inter(13, color: pal.dim)),
        ),
        _weightCard(context),
        if (week.logged.isNotEmpty) _mealSplitCard(week),
        _weekCard(week),
        _topFoods(),
        if (week.logged.isNotEmpty) PrimaryButton('Share my week', onTap: () => shareWeek()),
      ],
    ]);
  }

  Widget _weightCard(BuildContext context) {
    final imperial = store.appSettings['unit'] == 'imperial';
    final unit = imperial ? 'lb' : 'kg';
    final all = store.weightSeries();
    double conv(num kg) => imperial ? kgToLb(kg) : kg.toDouble();

    Widget head(String value, String note, String button) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Weight', style: inter(12, color: pal.dim)),
              Text.rich(TextSpan(children: [TextSpan(text: value, style: osw(28)), TextSpan(text: ' $unit', style: mono(12))])),
              Text(note, style: inter(12, color: pal.dim)),
            ]),
          ),
          TextButton(onPressed: () => openWeightSheet(context), child: Text(button, style: inter(13, color: pal.accent, w: FontWeight.w700))),
        ]);

    if (all.isEmpty) return AppCard(child: head('–', 'Add your weight to see your trend.', '+ Add weight'));
    final cutoff = dateKeyDaysAgo(56);
    var pts = all.where((p) => p.key.compareTo(cutoff) >= 0).toList();
    if (pts.length < 2) pts = all.sublist(max(0, all.length - 8));
    final cur = pts.last, first = pts.first;
    var note = 'Log your weight now and then to see your trend.';
    var days = 0;
    if (pts.length >= 2) {
      days = max(1, (dateOfKey(cur.key).difference(dateOfKey(first.key)).inHours / 24).round());
      final span = days >= 14 ? '${(days / 7).round()} weeks' : '$days ${days == 1 ? 'day' : 'days'}';
      final d = ((conv(cur.value) - conv(first.value)) * 10).round() / 10;
      note = d == 0 ? 'No change in $span' : '${d < 0 ? '↓' : '↑'} ${d.abs().toStringAsFixed(1)} $unit in $span';
    }
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        head('${tidyNum((conv(cur.value) * 10).round() / 10)}', note, '+ Log weight'),
        if (pts.length >= 2) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 90,
            child: CustomPaint(painter: _LinePainter([for (final p in pts) Offset(dateOfKey(p.key).millisecondsSinceEpoch.toDouble(), conv(p.value))], pal.accent)),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(days >= 14 ? '${(days / 7).round()} WK AGO' : '$days ${days == 1 ? 'DAY' : 'DAYS'} AGO', style: mono(10)),
            Text('TODAY', style: mono(10)),
          ]),
        ],
      ]),
    );
  }

  Widget _mealSplitCard(WeekData week) {
    final meals = weekSplit ? [for (final d in week.days) ...store.mealsForDay(d.key)] : store.mealsForDay(todayKey());
    final mult = weekSplit ? 7 : 1;
    final total = totalsFor(meals).calories;
    final colors = {
      'breakfast': const Color(0xFFF2A33A),
      'morning-snack': const Color(0xFF8BC34A),
      'lunch': const Color(0xFF26A69A),
      'evening-snack': const Color(0xFF7E8CE0),
      'dinner': const Color(0xFFC0568F),
      'other': const Color(0xFF9AA3AD),
    };
    final rows = <(String, String, List<Meal>)>[
      for (final c in mealCategories) (c.id, c.label, meals.where((m) => m.category == c.id).toList()),
    ];
    final other = meals.where((m) => !mealCategories.any((c) => c.id == m.category)).toList();
    if (other.isNotEmpty) rows.add(('other', 'Other', other));
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('By meal', style: osw(18))),
          Seg(options: const {'d': 'TODAY', 'w': '7 DAYS'}, value: weekSplit ? 'w' : 'd', onChanged: (v) => setState(() => weekSplit = v == 'w')),
        ]),
        const SizedBox(height: 8),
        Text.rich(TextSpan(children: [
          TextSpan(text: commas(total), style: osw(28)),
          TextSpan(text: ' kcal of ${commas(store.goals['calories']! * mult)} ${weekSplit ? 'weekly goal' : 'daily goal'}', style: mono(11)),
        ])),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 12,
            color: pal.panel3,
            child: Row(children: [
              for (final (id, _, list) in rows)
                if (totalsFor(list).calories > 0) Expanded(flex: totalsFor(list).calories.round(), child: ColoredBox(color: colors[id]!)),
              if (total < store.goals['calories']! * mult) Spacer(flex: max(1, (store.goals['calories']! * mult - total).round())),
            ]),
          ),
        ),
        for (final (id, label, list) in rows)
          () {
            final s = totalsFor(list);
            final tg = id == 'other' ? null : store.mealTarget(id, mult);
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Container(width: 9, height: 9, decoration: BoxDecoration(color: colors[id], shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Text(label, style: inter(13, w: FontWeight.w700)),
                  Text('  ${list.length} ${list.length == 1 ? 'food' : 'foods'}', style: inter(11, color: pal.faint)),
                  const Spacer(),
                  Text(tg == null ? '${commas(s.calories)} kcal' : '${commas(s.calories)} / ${commas(tg.cal)}', style: mono(11.5, color: pal.text)),
                ]),
                if (tg != null) ...[
                  const SizedBox(height: 5),
                  bar(tg.cal > 0 ? s.calories / tg.cal : 0, colors[id]!, height: 5),
                  const SizedBox(height: 3),
                  Text('P ${s.protein.round()}/${tg.p}   C ${s.carbs.round()}/${tg.c}   F ${s.fat.round()}/${tg.f}', style: mono(10.5)),
                ],
              ]),
            );
          }(),
      ]),
    );
  }

  Widget _weekCard(WeekData week) {
    final goal = store.goals['calories']!.toDouble();
    final maxV = [goal * 1.15, week.highest, 1.0].reduce(max);
    final p = week.days.fold<double>(0, (s, d) => s + d.t.protein) * 4;
    final c = week.days.fold<double>(0, (s, d) => s + d.t.carbs) * 4;
    final f = week.days.fold<double>(0, (s, d) => s + d.t.fat) * 9;
    final sum = p + c + f;
    const h = 120.0;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('This week', style: osw(18))),
          if (goal > 0) Text('Goal ${commas(goal)}', style: mono(11)),
        ]),
        const SizedBox(height: 12),
        SizedBox(
          height: h + 40,
          child: Stack(children: [
            if (goal > 0) Positioned(left: 0, right: 0, top: 18 + h - goal / maxV * h, child: Container(height: 1.5, color: pal.faint.withValues(alpha: 0.5))),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final d in week.days)
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (d.logged) Text('${d.t.calories.round()}', style: mono(9.5, color: pal.text)),
                    const SizedBox(height: 3),
                    Container(
                      width: 24,
                      height: d.logged ? max(5.0, d.t.calories / maxV * h) : 5,
                      decoration: BoxDecoration(
                        color: !d.logged ? pal.panel3 : (goal > 0 && d.t.calories > goal * 1.1 ? pal.danger : pal.accent),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(d.isToday ? 'Today' : d.label, style: inter(10.5, color: d.isToday ? pal.accent : pal.dim)),
                  ]),
                ),
            ]),
          ]),
        ),
        if (sum > 0) ...[
          Divider(color: pal.line, height: 26),
          Text('Where it came from', style: osw(15)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 12,
              child: Row(children: [
                for (final (v, col) in [(p, pal.protein), (c, pal.carbs), (f, pal.fat)])
                  if (v > 0) Expanded(flex: max(1, v.round()), child: ColoredBox(color: col)),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            for (final (l, v, col) in [('Protein', p, pal.proteinText), ('Carbs', c, pal.carbs), ('Fat', f, pal.fat)])
              Text('$l ${(v / sum * 100).round()}%', style: inter(12, color: col, w: FontWeight.w700)),
          ]),
        ],
      ]),
    );
  }

  Widget _topFoods() {
    final top = topFoods();
    if (top.isEmpty) return const SizedBox();
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('TOP FOODS', style: mono(11, spacing: 2, w: FontWeight.w700)),
        for (final f in top)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(children: [
              foodThumb(f.name, size: 36),
              const SizedBox(width: 10),
              Expanded(child: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(14, w: FontWeight.w600))),
              Text('${f.n} ×', style: osw(17, color: pal.accent)),
            ]),
          ),
      ]),
    );
  }
}

class _LinePainter extends CustomPainter {
  final List<Offset> pts;
  final Color color;
  _LinePainter(this.pts, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    var lo = pts.map((p) => p.dy).reduce(min), hi = pts.map((p) => p.dy).reduce(max);
    if (hi - lo < 1) {
      final mid = (hi + lo) / 2;
      lo = mid - 0.5;
      hi = mid + 0.5;
    }
    final t0 = pts.first.dx, t1 = pts.last.dx;
    final xy = [
      for (final p in pts) Offset(6 + (t1 == t0 ? 0 : (p.dx - t0) / (t1 - t0)) * (size.width - 12), 8 + (1 - (p.dy - lo) / (hi - lo)) * (size.height - 16)),
    ];
    final line = Path()..addPolygon(xy, false);
    final area = Path.from(line)
      ..lineTo(xy.last.dx, size.height)
      ..lineTo(xy.first.dx, size.height)
      ..close();
    canvas.drawPath(area, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0)]).createShader(Offset.zero & size));
    canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color);
    canvas.drawCircle(xy.last, 5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LinePainter old) => true;
}
