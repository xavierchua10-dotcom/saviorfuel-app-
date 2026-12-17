// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// The 1080x1350 pictures behind "Share profile" and "Share my week".
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'insights.dart';
import 'store.dart';
import 'ui.dart';

const _w = 1080.0, _h = 1350.0;
const _accent = Color(0xFFA6E36B), _text = Color(0xFFE9E6DF), _muted = Color(0xFFA1A7B0), _card = Color(0xFF1F232B), _line = Color(0xFF434A57);

Future<ui.Image?> _logo() async {
  try {
    final data = await rootBundle.load('assets/images/logo-mark.png');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    return (await codec.getNextFrame()).image;
  } catch (_) {
    return null;
  }
}

/// [align]: 0 left, 0.5 centre, 1 right; [y] is the text baseline.
void _txt(Canvas c, String t, double x, double y, double size, Color color, {String font = 'Oswald', FontWeight w = FontWeight.w700, double align = 0, double spacing = 0}) {
  final p = TextPainter(
    text: TextSpan(text: t, style: TextStyle(fontFamily: font, fontSize: size, fontWeight: w, color: color, letterSpacing: spacing)),
    textDirection: TextDirection.ltr,
  )..layout();
  p.paint(c, Offset(x - p.width * align, y - p.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
}

void _box(Canvas c, Rect r, double radius, {Color? fill, Color? stroke, double width = 3}) {
  final rr = RRect.fromRectAndRadius(r, Radius.circular(radius));
  if (fill != null) c.drawRRect(rr, Paint()..color = fill);
  if (stroke != null) {
    c.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = stroke);
  }
}

Future<void> _share(void Function(Canvas, ui.Image?) draw, String fileName, String title) async {
  try {
    final logo = await _logo();
    final rec = ui.PictureRecorder();
    draw(Canvas(rec, const Rect.fromLTWH(0, 0, _w, _h)), logo);
    final image = await rec.endRecording().toImage(_w.toInt(), _h.toInt());
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    await SharePlus.instance.share(ShareParams(files: [XFile.fromData(png, mimeType: 'image/png')], fileNameOverrides: [fileName], title: title));
  } catch (e) {
    debugPrint('SaviorFuel share: $e');
    toast('Could not share the picture');
  }
}

void _frame(Canvas c, ui.Image? logo) {
  _box(c, const Rect.fromLTWH(40, 40, _w - 80, _h - 80), 48, stroke: _accent.withValues(alpha: 0.55), width: 4);
  if (logo != null) {
    c.drawImageRect(logo, Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()), const Rect.fromLTWH(90, 100, 120, 120), Paint()..filterQuality = FilterQuality.high);
  }
  _txt(c, 'SAVIORFUEL', _w / 2, _h - 100, 34, _accent, align: 0.5, spacing: 10);
}

Future<void> shareProfile() async {
  final map = store.dayStats();
  final streak = store.streak(map);
  final top = topFoods();
  final name = '${store.appSettings['name'] ?? ''}'.trim();
  String since = '';
  if (map.isNotEmpty) {
    final d = dateOfKey((map.keys.toList()..sort()).first);
    since = '${monthShort[d.month - 1]} ${d.year}';
  }
  await _share((c, logo) {
    c.drawRect(
        const Rect.fromLTWH(0, 0, _w, _h),
        Paint()
          ..shader = ui.Gradient.linear(Offset.zero, const Offset(_w, _h), const [Color(0xFF1B2314), Color(0xFF14161A), Color(0xFF14161A)], const [0, 0.55, 1]));
    _frame(c, logo);
    _txt(c, (name.isEmpty ? 'SaviorFuel' : name).toUpperCase(), 240, 175, 76, _text);
    _txt(c, since.isEmpty ? 'SAVIORFUEL' : 'LOGGING SINCE ${since.toUpperCase()}', 242, 222, 28, _accent, font: 'Mono', w: FontWeight.w500, spacing: 3);
    final cells = [('${streak.current}', 'DAY STREAK', _accent), ('${map.length}', 'DAYS LOGGED', _text), ('${store.meals.length}', 'MEALS LOGGED', _text), ('${streak.best}', 'BEST STREAK', _accent)];
    for (var i = 0; i < cells.length; i++) {
      final x = 90.0 + (i % 2) * 460, y = 300.0 + (i ~/ 2) * 250;
      _box(c, Rect.fromLTWH(x, y, 440, 210), 32, fill: _card, stroke: _line);
      _txt(c, cells[i].$1, x + 36, y + 118, 100, cells[i].$3);
      _txt(c, cells[i].$2, x + 38, y + 172, 26, _muted, font: 'Mono', spacing: 4);
    }
    _txt(c, 'TOP FOODS', 100, 860, 28, _muted, font: 'Mono', spacing: 5);
    final list = top.isEmpty ? [(name: 'Log a few meals to fill this in', n: 0)] : top;
    for (var i = 0; i < list.length; i++) {
      final y = 930.0 + i * 100;
      c.drawLine(Offset(90, y - 56), Offset(_w - 90, y - 56), Paint()..color = const Color(0xFF343A45)..strokeWidth = 2);
      final label = list[i].name.length > 26 ? '${list[i].name.substring(0, 25)}…' : list[i].name;
      _txt(c, label, 100, y, 44, _text, font: 'Inter', w: FontWeight.w600);
      if (list[i].n > 0) _txt(c, '${list[i].n} ×', _w - 100, y, 52, _accent, align: 1);
    }
  }, 'saviorfuel-profile.png', 'My SaviorFuel profile');
}

Future<void> shareWeek() async {
  final week = WeekData();
  if (week.logged.isEmpty) return;
  final goal = store.goals['calories']!.toDouble();
  final name = '${store.appSettings['name'] ?? ''}'.trim();
  String day(String k) {
    final d = dateOfKey(k);
    return '${monthShort[d.month - 1]} ${d.day}';
  }

  await _share((c, logo) {
    c.drawRect(const Rect.fromLTWH(0, 0, _w, _h), Paint()..color = const Color(0xFF14161A));
    _frame(c, logo);
    _txt(c, 'YOUR WEEK', 240, 175, 76, _text);
    final sub = '${day(dateKeyDaysAgo(6))} – ${day(todayKey())}';
    _txt(c, '${name.isEmpty ? '' : '${name.toUpperCase()}  ·  '}${sub.toUpperCase()}', 242, 222, 28, _accent, font: 'Mono', w: FontWeight.w500, spacing: 3);

    const left = 100.0, right = _w - 100, base = 800.0, top = 440.0, hgt = base - top;
    final maxV = [goal * 1.15, week.highest, 1.0].reduce(max);
    const slot = (right - left) / 7, bw = 78.0;
    if (goal > 0) {
      final gy = base - goal / maxV * hgt;
      final p = Paint()
        ..color = _muted.withValues(alpha: 0.7)
        ..strokeWidth = 3;
      for (var x = left; x < right; x += 26) {
        c.drawLine(Offset(x, gy), Offset(min(x + 14, right), gy), p);
      }
      for (var x = left; x < left + 70; x += 26) {
        c.drawLine(Offset(x, 330), Offset(x + 14, 330), p);
      }
      _txt(c, 'GOAL ${commas(goal)} KCAL', left + 90, 339, 24, _muted, font: 'Mono', spacing: 3);
    }
    for (var i = 0; i < week.days.length; i++) {
      final d = week.days[i];
      final x = left + slot * i + slot / 2;
      final h = d.logged ? max(8.0, d.t.calories / maxV * hgt) : 8.0;
      final color = !d.logged ? const Color(0xFF333A44) : (goal > 0 && d.t.calories > goal * 1.1 ? const Color(0xFFFF8A65) : _accent);
      _box(c, Rect.fromLTWH(x - bw / 2, base - h, bw, h), 16, fill: color);
      if (d.logged) _txt(c, '${d.t.calories.round()}', x, base - h - 16, 26, _text, font: 'Mono', w: FontWeight.w700, align: 0.5);
      _txt(c, d.isToday ? 'Today' : d.label, x, base + 52, 28, d.isToday ? _accent : _muted, font: 'Inter', w: FontWeight.w600, align: 0.5);
    }
    final cells = [
      (commas(week.avg((t) => t.calories)), 'AVG KCAL', _text),
      ('${week.logged.length}/7', 'DAYS LOGGED', _accent),
      (goal > 0 ? '${week.onTarget}' : '–', 'ON TARGET', _accent),
    ];
    for (var i = 0; i < cells.length; i++) {
      final x = 90.0 + i * 310;
      _box(c, Rect.fromLTWH(x, 960, 280, 200), 32, fill: _card, stroke: _line);
      _txt(c, cells[i].$1, x + 32, 1072, 80, cells[i].$3);
      _txt(c, cells[i].$2, x + 34, 1126, 24, _muted, font: 'Mono', spacing: 3);
    }
  }, 'saviorfuel-week.png', 'My SaviorFuel week');
}
