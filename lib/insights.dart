// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Insights: the food pyramid, weight trend, meal split, the week and top foods.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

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
  bool weekSplit = false;

  @override
  Widget build(BuildContext context) {
    if (store.meals.isEmpty) {
      return ListView(padding: const EdgeInsets.all(16), children: [
        Text('Insights', style: osw(28)),
        Padding(
            padding: const EdgeInsets.all(30),
            child: Text('Nothing to chart yet. Log a few meals and your trends will appear here.', textAlign: TextAlign.center, style: inter(14, color: pal.dim))),
      ]);
    }
    final g = store.goals;
    final goal = g['calories']!;
    final today = store.mealsForDay(todayKey());
    final t = totalsFor(today);
    final week = WeekData();
    final map = store.dayStats();
    final streak = store.streak(map);
    final early = map.length < 3;

    Widget stat(String v, String l, {bool accent = false}) => Expanded(
          child: AppCard(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            child: Column(children: [
              Text(v, style: osw(24, color: accent ? pal.accent : pal.text)),
              Text(l, textAlign: TextAlign.center, style: inter(11, color: pal.dim)),
            ]),
          ),
        );

    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
      Row(children: [Expanded(child: Text('Today\'s balance', style: osw(24))), Text('Drag to spin', style: inter(12, color: pal.faint))]),
      const SizedBox(height: 8),
      AppCard(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 16),
        child: Column(children: [
          Pyramid(
            tags: [
              FaceTag(0.44, 0.245, 0, 'Protein', t.protein, g['protein']!, 'g', pal.protein),
              FaceTag(0.08, 0.47, 1, 'Carbs', t.carbs, g['carbs']!, 'g', pal.carbs),
              FaceTag(0.26, 0.345, 2, 'Water', store.waterFor(todayKey()).toDouble(), g['water'] ?? 2500, 'ml', pal.water),
              FaceTag(0.60, 0.145, 3, 'Fat', t.fat, g['fat']!, 'g', pal.fat),
            ],
          ),
          Text.rich(TextSpan(children: [
            TextSpan(text: commas(t.calories), style: osw(30)),
            TextSpan(text: ' / ${commas(goal)} kcal', style: mono(13)),
          ])),
          Text(t.calories > goal ? '${commas(t.calories - goal)} over' : '${commas(goal - t.calories)} left', style: inter(13, color: t.calories > goal ? pal.danger : pal.accent, w: FontWeight.w700)),
          const SizedBox(height: 10),
          FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
            for (final (l, v, gl, c) in [('Protein', t.protein, g['protein']!, pal.protein), ('Carbs', t.carbs, g['carbs']!, pal.carbs), ('Fat', t.fat, g['fat']!, pal.fat)])
              Chip(
                backgroundColor: pal.panel2,
                side: BorderSide.none,
                avatar: CircleAvatar(backgroundColor: c, radius: 5),
                label: Text('$l ${pctUncapped(v, gl)}%', style: inter(12)),
                labelPadding: const EdgeInsets.only(left: 2, right: 4),
                visualDensity: VisualDensity.compact,
              ),
          ])),
        ]),
      ),
      Row(children: [
        stat(commas(week.avg((x) => x.calories)), 'kcal daily avg', accent: true),
        stat(early ? '–' : '${week.onTarget} / ${week.logged.length}', 'days on goal'),
        stat('${streak.current}', 'day streak'),
      ]),
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 12),
        child: early ? Text('Days on goal appears after 3 days of logging.', textAlign: TextAlign.center, style: inter(12, color: pal.faint)) : null,
      ),
      _weightCard(context),
      if (week.logged.isNotEmpty) _mealSplitCard(week),
      _weekCard(week),
      _topFoods(),
      if (week.logged.isNotEmpty) PrimaryButton('Share my week', onTap: () => shareWeek()),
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

// ---- the 3D food pyramid ----
class FaceTag {
  final double y, r;
  final int side;
  final String name, unit;
  final double value;
  final num goal;
  final Color color;
  const FaceTag(this.y, this.r, this.side, this.name, this.value, this.goal, this.unit, this.color);
}

const _frames = 72;

/// Pre-rendered spin frames of the 3D model, with a progress tag stuck to
/// each face using the same camera the frames were rendered with.
class Pyramid extends StatefulWidget {
  final List<FaceTag> tags;
  const Pyramid({super.key, required this.tags});
  @override
  State<Pyramid> createState() => _PyramidState();
}

class _PyramidState extends State<Pyramid> with SingleTickerProviderStateMixin {
  late final Ticker ticker;
  double az = 0;
  Duration last = Duration.zero, held = Duration.zero;
  bool dragging = false, loaded = false;

  @override
  void initState() {
    super.initState();
    ticker = createTicker((now) {
      final dt = (now - last).inMicroseconds / 1e6;
      last = now;
      if (dragging || now < held) return;
      // one turn every ~50 seconds
      setState(() => az = (az - dt.clamp(0, 0.1) * 2 * pi / 50) % (2 * pi));
    })..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loaded) return;
    loaded = true;
    for (var i = 0; i < _frames; i++) {
      precacheImage(AssetImage('assets/pyramid/${'$i'.padLeft(2, '0')}.webp'), context);
    }
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth, h = w / 1.2;
      final frame = ((az / (2 * pi) * _frames).round() % _frames + _frames) % _frames;
      return GestureDetector(
        onHorizontalDragStart: (_) => dragging = true,
        onHorizontalDragUpdate: (d) => setState(() => az = (az - d.delta.dx * 2 * pi * 0.8 / h) % (2 * pi)),
        onHorizontalDragEnd: (_) {
          dragging = false;
          held = last + const Duration(milliseconds: 3500);
        },
        onHorizontalDragCancel: () => dragging = false,
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(clipBehavior: Clip.none, children: [
            Image.asset('assets/pyramid/${'$frame'.padLeft(2, '0')}.webp', width: w, height: h, gaplessPlayback: true, filterQuality: FilterQuality.medium),
            // tags snap to the drawn frame's angle so they stay glued to their face
            for (final t in widget.tags) _tag(t, frame * 2 * pi / _frames, w, h),
          ]),
        ),
      );
    });
  }

  Widget _tag(FaceTag t, double angle, double w, double h) {
    const el = 0.2, d = 2.037218449490965, tx = 0.0003662109375, ty = 0.336280517578125, tz = 0.0000457763671875;
    final a = t.side * pi / 2;
    final nx = sin(a).roundToDouble(), nz = cos(a).roundToDouble();
    final px = t.r * nx, py = t.y, pz = t.r * nz;
    final cx = tx + d * sin(angle) * cos(el), cy = ty + d * sin(el), cz = tz + d * cos(angle) * cos(el);
    // facing: how much this side points at the camera
    final vx = cx - px, vy = cy - py, vz = cz - pz;
    final vl = sqrt(vx * vx + vy * vy + vz * vz);
    final facing = ((((vx * nx + vz * nz) / vl) - 0.55) / 0.3).clamp(0.0, 1.0);
    if (facing <= 0.01) return const SizedBox();
    var fx = tx - cx, fy = ty - cy, fz = tz - cz;
    final fl = sqrt(fx * fx + fy * fy + fz * fz);
    fx /= fl;
    fy /= fl;
    fz /= fl;
    var rx = -fz, rz = fx;
    final rl = sqrt(rx * rx + rz * rz);
    rx /= rl;
    rz /= rl;
    final ux = -rz * fy, uy = rz * fx - rx * fz, uz = rx * fy;
    final ex = px - cx, ey = py - cy, ez = pz - cz;
    final depth = ex * fx + ey * fy + ez * fz;
    final tanV = tan(36 * pi / 360);
    final sx = ((ex * rx + ez * rz) / depth / (tanV * 1.2) + 1) / 2 * w;
    final sy = (1 - (ex * ux + ey * uy + ez * uz) / depth / tanV) / 2 * h;
    final ratio = t.goal > 0 ? t.value / t.goal : 0.0;
    return Positioned(
      left: sx,
      top: sy,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: Opacity(
          opacity: facing,
          child: Transform.scale(
            scale: 0.82 + 0.18 * facing,
            child: Container(
              padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
              decoration: BoxDecoration(color: const Color(0xE614171C), borderRadius: BorderRadius.circular(99), border: Border.all(color: t.color.withValues(alpha: 0.6))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  width: 34,
                  height: 34,
                  child: Stack(alignment: Alignment.center, children: [
                    SizedBox(width: 32, height: 32, child: CircularProgressIndicator(value: ratio.clamp(0, 1).toDouble(), strokeWidth: 3, color: t.color, backgroundColor: Colors.white12)),
                    Text('${(ratio * 100).round()}%', style: mono(8.5, color: Colors.white, w: FontWeight.w700)),
                  ]),
                ),
                const SizedBox(width: 6),
                Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t.name, style: inter(11, color: Colors.white, w: FontWeight.w700)),
                  Text('${t.value.round()} / ${t.goal.round()} ${t.unit}', style: mono(9, color: Colors.white70)),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
