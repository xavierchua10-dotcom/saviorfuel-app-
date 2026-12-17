// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// The Log tab: headline, 3D hero ring, tiles and the day's meals.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'foods.dart';
import 'meal_sheet.dart';
import 'scan.dart';
import 'search.dart';
import 'signin.dart';
import 'store.dart';
import 'sync.dart';
import 'ui.dart';

class LogTab extends StatelessWidget {
  /// Jump to the Scan tab (the "+ ADD MEAL" buttons).
  final VoidCallback onAdd;
  const LogTab({super.key, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final viewKey = AddTarget.dayNow;
    final isToday = viewKey == todayKey();
    final meals = store.mealsForDay(viewKey);
    final t = totalsFor(meals);
    final g = store.goals;
    final goal = g['calories']!;
    final left = goal - t.calories;
    final over = goal > 0 && t.calories > goal;
    final hr = DateTime.now().hour;
    final greet = isToday ? '${hr < 12 ? 'Good morning' : hr < 18 ? 'Good afternoon' : 'Good evening'} 👋' : formatDateLabel(viewKey);
    final big = goal > 0 ? left.abs() : t.calories;
    final word = goal > 0 ? (over ? 'over' : (isToday ? 'to go' : 'left')) : 'eaten';

    // Hero card: what's next, plus a tip from what's left.
    String lab, title, tip;
    if (!isToday) {
      lab = formatDateLabel(viewKey).toUpperCase();
      title = '${commas(t.calories)} kcal eaten';
      tip = 'Editing this day. Add or fix meals here.';
    } else if (goal > 0 && left <= 0) {
      lab = 'TODAY';
      title = over ? 'Over goal' : 'Goal reached';
      tip = over ? 'You are ${commas(left.abs())} kcal over. A lighter next meal evens it out.' : 'You hit your calories for today. Nice.';
    } else {
      var next = suggestCategoryForNow();
      var noneAhead = false;
      if (goal > 0) {
        final start = mealCategories.indexWhere((c) => c.id == next);
        var found = false;
        for (var i = start; i < mealCategories.length; i++) {
          final id = mealCategories[i].id;
          final target = store.mealTarget(id);
          if (target.cal <= 0) continue;
          if (target.cal - totalsFor(meals.where((m) => m.category == id)).calories > 0) {
            next = id;
            found = true;
            break;
          }
        }
        noneAhead = !found;
      }
      lab = noneAhead ? 'ANYTIME' : 'NEXT UP';
      title = noneAhead ? '${commas(left)} kcal left' : categoryLabel(next);
      final tg = store.mealTarget(next);
      final got = totalsFor(meals.where((m) => m.category == next));
      final remK = tg.cal - got.calories, remP = tg.p - got.protein;
      if (noneAhead) {
        tip = 'Add a snack, or log anything you missed earlier today.';
      } else if (goal <= 0) {
        tip = 'Log what you eat to see how your day adds up.';
      } else if (tg.cal <= 0) {
        tip = 'No target set for this meal. Change it in My plan.';
      } else if (remK <= 0) {
        tip = 'You’ve covered your ${title.toLowerCase()} target.';
      } else {
        tip = 'Aim for about ${(remK / 10).round() * 10} kcal${remP > 0 ? ' and ${remP.round()}g protein' : ''}.';
      }
    }

    void setDay(String key) {
      AddTarget.day = key.compareTo(todayKey()) >= 0 ? null : key;
      store.touch();
    }

    final showNudge = store.appSettings['signinNudgeDismissed'] != true && !cloud.signedIn && store.meals.isNotEmpty;
    final water = store.waterFor(viewKey);
    final waterGoal = (g['water'] ?? 2500).round();

    Meal? prev;
    for (final m in store.meals) {
      if (dateKey(m.loggedAt).compareTo(viewKey) < 0 && (prev == null || m.loggedAt > prev.loggedAt)) prev = m;
    }

    Widget macroChip(String l, double v, num gl, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: pal.panel2, borderRadius: BorderRadius.circular(99)),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$l ', style: mono(11, color: color, w: FontWeight.w700)),
            TextSpan(text: '${v.round()}/$gl', style: mono(12, color: pal.text, w: FontWeight.w700)),
          ])),
        );

    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
      if (showNudge)
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Save your log', style: inter(14, w: FontWeight.w700)),
                Text('Sign in to back it up and use it on any phone', style: inter(12, color: pal.dim)),
              ]),
            ),
            TextButton(onPressed: () => openSignIn(context), child: Text('Sign in', style: inter(13, color: pal.accent, w: FontWeight.w700))),
            IconButton(
                onPressed: () {
                  store.appSettings['signinNudgeDismissed'] = true;
                  store.save();
                },
                icon: Icon(Icons.close, size: 18, color: pal.dim)),
          ]),
        ),
      Text(greet, style: inter(14, color: pal.dim)),
      const SizedBox(height: 2),
      TweenAnimationBuilder<double>(
        key: ValueKey('head$viewKey'),
        tween: Tween(end: big.toDouble()),
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => Text.rich(TextSpan(style: osw(34, height: 1.15), children: [
          TextSpan(text: commas(v), style: TextStyle(color: over ? pal.danger : pal.text, fontSize: 40)),
          const TextSpan(text: ' kcal '),
          TextSpan(text: word, style: TextStyle(color: over ? pal.danger : pal.accent)),
        ])),
      ),
      const SizedBox(height: 4),
      Row(children: [
        Icon(Icons.radio_button_checked, size: 14, color: pal.dim),
        const SizedBox(width: 6),
        Expanded(child: Text('${meals.length}${meals.length == 1 ? ' meal ' : ' meals '}${isToday ? 'today' : 'logged'}', style: inter(12.5, color: pal.dim))),
        if (!isToday) TextButton(onPressed: () => setDay(todayKey()), child: Text('Today', style: inter(12.5, color: pal.accent, w: FontWeight.w700))),
        IconButton(visualDensity: VisualDensity.compact, onPressed: () => setDay(addDaysKey(viewKey, -1)), icon: Icon(Icons.chevron_left, color: pal.text)),
        IconButton(visualDensity: VisualDensity.compact, onPressed: isToday ? null : () => setDay(addDaysKey(viewKey, 1)), icon: const Icon(Icons.chevron_right)),
      ]),
      const SizedBox(height: 6),
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(children: [
          Center(
            child: HeroRing(fractions: [
              goal > 0 ? t.calories / goal : 0,
              g['protein']! > 0 ? t.protein / g['protein']! : 0,
              g['carbs']! > 0 ? t.carbs / g['carbs']! : 0,
              g['fat']! > 0 ? t.fat / g['fat']! : 0,
            ]),
          ),
          const SizedBox(height: 18),
          Text(lab, style: mono(11, spacing: 2, w: FontWeight.w700, color: pal.accent)),
          const SizedBox(height: 2),
          Text(title, style: osw(24)),
          const SizedBox(height: 4),
          Text(tip, textAlign: TextAlign.center, style: inter(13, color: pal.dim, height: 1.4)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.center, children: [
            macroChip('P', t.protein, g['protein']!, pal.proteinText),
            macroChip('C', t.carbs, g['carbs']!, pal.carbs),
            macroChip('F', t.fat, g['fat']!, pal.fat),
          ]),
          const SizedBox(height: 12),
          PrimaryButton('+ ADD MEAL', onTap: onAdd),
          TextButton(onPressed: () => openScanner(context, photo: true), child: Text('Scan food →', style: inter(13, color: pal.accent, w: FontWeight.w700))),
        ]),
      ),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: AppCard(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Icon(Icons.water_drop, size: 17, color: pal.water), const SizedBox(width: 6), Text('WATER', style: osw(14))]),
                const SizedBox(height: 4),
                Text('${fmtWater(water)} / ${fmtWater(waterGoal)}', style: mono(11)),
                const SizedBox(height: 8),
                bar(waterGoal > 0 ? water / waterGoal : 0, pal.water, height: 6),
                const SizedBox(height: 8),
                Row(children: [
                  if (water > 0)
                    IconButton.filledTonal(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          store.addWater(viewKey, -250);
                          buzz();
                        },
                        icon: const Icon(Icons.remove, size: 16)),
                  Expanded(
                    child: TextButton(
                      style: TextButton.styleFrom(backgroundColor: pal.panel2, padding: EdgeInsets.zero),
                      onPressed: () {
                        store.addWater(viewKey, 250);
                        buzz();
                      },
                      child: Text('+250 ml', style: inter(12, color: pal.water, w: FontWeight.w700)),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AppCard(
              padding: const EdgeInsets.all(12),
              onTap: () => openFoodSearch(context),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.star, size: 22, color: pal.star),
                const SizedBox(height: 6),
                Text('FAVOURITES', style: osw(14)),
                Text('Re-log in one tap', style: inter(12, color: pal.dim)),
              ]),
            ),
          ),
        ]),
      ),
      if (meals.isEmpty)
        AppCard(
          child: Column(children: [
            Text('Nothing logged ${isToday ? 'yet' : 'this day'}', style: osw(18)),
            const SizedBox(height: 6),
            Text(
              'Snap your plate or search a food.${isToday && prev != null ? '\n${dateKey(prev.loggedAt) == dateKeyDaysAgo(1) ? 'Yesterday' : 'On ${formatDateLabel(dateKey(prev.loggedAt))}'} you had ${splitFoodName(tidyName(prev.name)).main}, ${prev.calories.round()} kcal.' : ''}',
              textAlign: TextAlign.center,
              style: inter(13, color: pal.dim, height: 1.4),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: isToday && prev != null ? () => copyMealToToday(prev!) : onAdd,
              child: Text(isToday && prev != null ? 'LOG IT AGAIN' : 'ADD A MEAL', style: osw(14, color: pal.accent)),
            ),
          ]),
        )
      else ...[
        for (final c in mealCategories)
          if (meals.any((m) => m.category == c.id)) _MealGroup(id: c.id, label: c.label, meals: meals.where((m) => m.category == c.id).toList(), onAdd: onAdd),
        if (meals.any((m) => !mealCategories.any((c) => c.id == m.category)))
          _MealGroup(id: 'other', label: 'Other', meals: meals.where((m) => !mealCategories.any((c) => c.id == m.category)).toList(), onAdd: onAdd),
      ],
    ]);
  }
}

String fmtWater(int ml) => ml >= 1000 ? '${tidyNum((ml / 10).round() / 100)} L' : '$ml ml';

class _MealGroup extends StatelessWidget {
  final String id, label;
  final List<Meal> meals;
  final VoidCallback onAdd;
  const _MealGroup({required this.id, required this.label, required this.meals, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final collapsed = store.groupCollapsed(id);
    final subtotal = totalsFor(meals).calories;
    final byPhoto = <String, List<Meal>>{};
    for (final m in meals) {
      if (m.photoId != null && store.photoBytes(m.photoId) != null) byPhoto.putIfAbsent(m.photoId!, () => []).add(m);
    }
    final done = <String>{};
    final rows = <Widget>[];
    for (final m in meals) {
      final group = m.photoId == null ? null : byPhoto[m.photoId];
      if (group == null || group.length < 2) {
        rows.add(MealRow(m));
      } else if (done.add(m.photoId!)) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Row(children: [
            ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(store.photoBytes(m.photoId)!, width: 44, height: 44, fit: BoxFit.cover)),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Photo plate', style: inter(13, w: FontWeight.w700)),
              Text('${group.length} foods · ${commas(totalsFor(group).calories)} kcal', style: mono(11)),
            ]),
          ]),
        ));
        rows.addAll(group.map((x) => MealRow(x, inPhotoGroup: true)));
      }
    }
    return Column(children: [
      InkWell(
        onTap: () {
          store.setGroupCollapsed(id, !collapsed);
          store.save(sync: false);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
          child: Row(children: [
            Icon(collapsed ? Icons.chevron_right : Icons.expand_more, size: 20, color: pal.dim),
            const SizedBox(width: 4),
            Text(label.toUpperCase(), style: mono(11.5, spacing: 1.4, w: FontWeight.w700, color: pal.text)),
            if (collapsed) Text('  ${meals.length}${meals.length == 1 ? ' food' : ' foods'}', style: mono(11)),
            const Spacer(),
            Text('${commas(subtotal)} kcal', style: mono(12, color: pal.accent, w: FontWeight.w700)),
          ]),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        alignment: Alignment.topCenter,
        child: collapsed
            ? const SizedBox(width: double.infinity)
            : AppCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  ...rows,
                  if (id != 'other')
                    TextButton(
                      onPressed: () {
                        AddTarget.category = id;
                        onAdd();
                      },
                      child: Text('+ Add to ${label.toLowerCase()}', style: inter(13, color: pal.accent, w: FontWeight.w600)),
                    ),
                ]),
              ),
      ),
    ]);
  }
}

/// Swipe left to delete, tap to edit.
class MealRow extends StatelessWidget {
  final Meal m;
  final bool inPhotoGroup;
  const MealRow(this.m, {super.key, this.inPhotoGroup = false});

  @override
  Widget build(BuildContext context) {
    final photo = inPhotoGroup ? null : store.photoBytes(m.photoId);
    return Dismissible(
      key: ValueKey('row_${m.id}'),
      direction: DismissDirection.endToStart,
      background: Container(color: pal.danger, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: Text('Delete', style: inter(13, color: Colors.white, w: FontWeight.w700))),
      onDismissed: (_) => deleteMeal(m),
      child: InkWell(
        onTap: () => openMealSheet(context, editing: m),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            photo != null
                ? ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(photo, width: 44, height: 44, fit: BoxFit.cover))
                : foodThumb(m.name),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tidyName(m.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(14.5, w: FontWeight.w600)),
                const SizedBox(height: 2),
                macroLine(m.protein, m.carbs, m.fat, size: 11.5),
              ]),
            ),
            const SizedBox(width: 8),
            Text('${m.calories}', style: osw(19)),
            if (dateKey(m.loggedAt) != todayKey())
              IconButton(visualDensity: VisualDensity.compact, onPressed: () => copyMealToToday(m), icon: Icon(Icons.copy, size: 17, color: pal.dim)),
            Icon(Icons.chevron_right, size: 18, color: pal.faint),
          ]),
        ),
      ),
    );
  }
}

/// Glossy tilted rings (calories, protein, carbs, fat). Drag sideways to spin;
/// it coasts, then eases back to face front.
class HeroRing extends StatefulWidget {
  final List<double> fractions;
  const HeroRing({super.key, required this.fractions});
  @override
  State<HeroRing> createState() => _HeroRingState();
}

class _HeroRingState extends State<HeroRing> with SingleTickerProviderStateMixin {
  late final Ticker ticker;
  double rot = -pi * 1.1, vel = 0, idle = 10;
  Duration last = Duration.zero;
  bool dragging = false;

  @override
  void initState() {
    super.initState();
    ticker = createTicker(_tick)..start();
  }

  void _tick(Duration now) {
    final dt = ((now - last).inMicroseconds / 1e6).clamp(0.001, 0.05).toDouble();
    last = now;
    if (dragging) return;
    if (vel.abs() > 0.02) {
      rot += vel * dt;
      vel *= pow(0.06, dt).toDouble();
      idle = 0;
    } else {
      vel = 0;
      idle += dt;
      final target = (rot / (2 * pi)).round() * 2 * pi;
      if ((target - rot).abs() < 0.002) {
        rot = target;
        if (idle > 3) _stop();
      } else if (idle > 2.2) {
        rot += (target - rot) * min(1.0, dt * 2.6);
      }
    }
    setState(() {});
  }

  void _stop() {
    ticker.stop();
    last = Duration.zero;
  }

  void _wake() {
    if (!ticker.isActive) {
      last = Duration.zero;
      ticker.start();
    }
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {
        dragging = true;
        vel = 0;
        _wake();
      },
      onHorizontalDragUpdate: (d) => setState(() => rot += d.delta.dx * 0.012),
      onHorizontalDragEnd: (d) {
        dragging = false;
        idle = 0;
        vel = (d.velocity.pixelsPerSecond.dx * 0.012).clamp(-14, 14).toDouble();
        _wake();
      },
      onHorizontalDragCancel: () => dragging = false,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, k, __) => TweenAnimationBuilder<_Fracs>(
          tween: _FracsTween(end: _Fracs(widget.fractions)),
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeOutCubic,
          builder: (_, f, __) => SizedBox(
            width: 270,
            height: 230,
            child: CustomPaint(painter: _RingPainter([for (final v in f.v) v * k], rot, widget.fractions[0] > 1)),
          ),
        ),
      ),
    );
  }
}

class _Fracs {
  final List<double> v;
  _Fracs(List<double> raw) : v = [for (final x in raw) x.clamp(0, 1).toDouble()];
  @override
  bool operator ==(Object other) => other is _Fracs && other.v.join(',') == v.join(',');
  @override
  int get hashCode => v.join(',').hashCode;
}

class _FracsTween extends Tween<_Fracs> {
  _FracsTween({super.end});
  @override
  _Fracs lerp(double t) => _Fracs([for (var i = 0; i < 4; i++) begin!.v[i] + (end!.v[i] - begin!.v[i]) * t]);
}

class _RingPainter extends CustomPainter {
  final List<double> fr;
  final double rot;
  final bool over;
  _RingPainter(this.fr, this.rot, this.over);

  static const radii = [3.15, 2.6, 2.12, 1.64];
  static const widths = [0.5, 0.36, 0.36, 0.36];

  @override
  void paint(Canvas canvas, Size size) {
    // Camera at (0, 10.4, 8.1) looking at (0, 0.2, 0).
    const camY = 10.4, camZ = 8.1, lookY = 0.2;
    final fl = sqrt((lookY - camY) * (lookY - camY) + camZ * camZ);
    final fy = (lookY - camY) / fl, fz = -camZ / fl;
    final uy = -fz, uz = fy;
    final focal = size.width / 2 / tan(30 * pi / 360) * 0.96;
    Offset pr(double r, double a, double y) {
      final x = r * cos(a), z = -r * sin(a);
      final dy = y - camY, dz = z - camZ;
      final depth = dy * fy + dz * fz;
      return Offset(size.width / 2 + x / depth * focal, size.height / 2 - (dy * uy + dz * uz) / depth * focal);
    }

    Path sector(double ri, double ro, double a0, double sweep, double y) {
      final n = max(2, (sweep / (2 * pi) * 80).ceil());
      final path = Path();
      for (var i = 0; i <= n; i++) {
        final p = pr(ro, a0 - sweep * i / n, y);
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      for (var i = n; i >= 0; i--) {
        final p = pr(ri, a0 - sweep * i / n, y);
        path.lineTo(p.dx, p.dy);
      }
      return path..close();
    }

    Path cap(double r, double a, double radius, double y) {
      final cx = r * cos(a), cz = -r * sin(a);
      final path = Path();
      for (var i = 0; i < 20; i++) {
        final b = i / 20 * 2 * pi;
        final px = cx + radius * cos(b), pz = cz + radius * sin(b);
        final p = pr(sqrt(px * px + pz * pz), atan2(-pz, px), y);
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      return path..close();
    }

    final colors = [over ? pal.danger : pal.accent, pal.protein, pal.carbs, pal.fat];
    final track = Color.lerp(pal.panel2, Colors.black, pal.light ? 0.08 : 0.2)!;
    final a0 = pi / 2 + rot;
    final paint = Paint()..isAntiAlias = true;
    const layers = 9;

    // Extrude by stacking slices from the bottom up.
    for (var l = 0; l <= layers; l++) {
      final top = l == layers;
      for (var i = 0; i < 4; i++) {
        final ri = radii[i] - widths[i] / 2, ro = radii[i] + widths[i] / 2;
        final h = l / layers * 0.35;
        paint.color = top ? Color.lerp(track, Colors.white, 0.04)! : Color.lerp(track, Colors.black, 0.3)!;
        canvas.drawPath(sector(ri, ro, a0, 2 * pi, h), paint);
        if (fr[i] <= 0.001) continue;
        final f = max(fr[i], 0.015);
        final sweep = 2 * pi * min(f, 0.9999);
        final y = 0.17 + l / layers * 0.4;
        paint.color = top ? Color.lerp(colors[i], Colors.white, 0.08)! : Color.lerp(colors[i], Colors.black, 0.42 - 0.2 * l / layers)!;
        final arc = sector(ri + 0.03, ro - 0.03, a0, sweep, y);
        canvas.drawPath(arc, paint);
        if (f < 0.999) {
          canvas.drawPath(cap(radii[i], a0, widths[i] / 2 - 0.03, y), paint);
          canvas.drawPath(cap(radii[i], a0 - sweep, widths[i] / 2 - 0.03, y), paint);
        }
        if (top) {
          final n = max(2, (sweep / (2 * pi) * 80).ceil());
          final shine = Path();
          for (var s = 0; s <= n; s++) {
            final p = pr(radii[i] + widths[i] * 0.12, a0 - sweep * s / n, y);
            s == 0 ? shine.moveTo(p.dx, p.dy) : shine.lineTo(p.dx, p.dy);
          }
          canvas.drawPath(
              shine,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeCap = StrokeCap.round
                ..strokeWidth = 2.2
                ..color = Colors.white.withValues(alpha: 0.4));
        }
      }
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => true;
}
