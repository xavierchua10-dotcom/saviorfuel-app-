// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Meal reminders: a notification at breakfast, lunch and dinner time asking you
// to log your food. Everything stays on the phone (local notifications).
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'store.dart';

class ReminderMeal {
  final String id, label;
  final int defMin, lo, hi; // minutes after midnight
  const ReminderMeal(this.id, this.label, this.defMin, this.lo, this.hi);
}

const reminderMeals = [
  ReminderMeal('breakfast', 'Breakfast', 8 * 60, 5 * 60, 11 * 60),
  ReminderMeal('lunch', 'Lunch', 12 * 60 + 30, 11 * 60, 15 * 60),
  ReminderMeal('dinner', 'Dinner', 19 * 60, 17 * 60, 22 * 60 + 30),
];

/// Set when a reminder is tapped: the meal id to open "Add meal" for ('' = none).
final pendingAdd = ValueNotifier<String?>(null);

final _plugin = FlutterLocalNotificationsPlugin();
bool _ready = false;
Timer? _debounce;

const _details = NotificationDetails(
  android: AndroidNotificationDetails(
    'meals',
    'Meal reminders',
    channelDescription: 'A nudge to log your food at meal time',
    importance: Importance.high,
    priority: Priority.high,
  ),
);

void _tapped(NotificationResponse r) => pendingAdd.value = r.payload ?? '';

Future<void> initReminders() async {
  if (_ready || !Platform.isAndroid) return;
  try {
    const init = InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher'));
    await _plugin.initialize(init, onDidReceiveNotificationResponse: _tapped);
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch != null && launch.didNotificationLaunchApp) {
      pendingAdd.value = launch.notificationResponse?.payload ?? '';
    }
    _ready = true;
    // Log a meal (or change a setting) and today's reminders are worked out again.
    store.addListener(() {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 1500), rescheduleReminders);
    });
    await rescheduleReminders();
  } catch (e) {
    debugPrint('reminders init failed: $e');
  }
}

Map<String, dynamic> _cfg(String id) {
  final r = store.appSettings['reminders'];
  if (r is Map && r[id] is Map) return Map<String, dynamic>.from(r[id] as Map);
  return {};
}

bool reminderOn(String id) => _cfg(id)['on'] == true;

int reminderMinutes(ReminderMeal m) {
  final v = _cfg(m.id)['min'];
  return v is num ? v.toInt().clamp(m.lo, m.hi).toInt() : m.defMin;
}

void setReminder(String id, {bool? on, int? min}) {
  final all = Map<String, dynamic>.from(store.appSettings['reminders'] is Map ? store.appSettings['reminders'] as Map : {});
  final c = _cfg(id);
  if (on != null) c['on'] = on;
  if (min != null) c['min'] = min;
  all[id] = c;
  store.appSettings['reminders'] = all;
  store.save();
}

String fmtMinutes(int min) {
  final h24 = min ~/ 60, m = min % 60;
  final h = h24 % 12 == 0 ? 12 : h24 % 12;
  return '$h:${m.toString().padLeft(2, '0')} ${h24 < 12 ? 'AM' : 'PM'}';
}

/// "On · 8:00, 12:30" or "Off", for the Profile card.
String reminderSummary() {
  final on = [for (final m in reminderMeals) if (reminderOn(m.id)) fmtMinutes(reminderMinutes(m)).replaceAll(RegExp(r' (AM|PM)'), '')];
  return on.isEmpty ? 'Off' : 'On · ${on.join(', ')}';
}

Future<bool> askNotificationPermission() async {
  if (!Platform.isAndroid) return false;
  try {
    final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await a?.requestNotificationsPermission() ?? false;
  } catch (_) {
    return false;
  }
}

/// Queues the next three weeks of reminders. A meal already logged today
/// skips today's reminder for it. Opening the app tops the queue up again.
Future<void> rescheduleReminders() async {
  if (!_ready) return;
  try {
    await _plugin.cancelAll();
    final now = DateTime.now();
    final today = todayKey();
    final loggedToday = <String>{
      for (final m in store.meals)
        if (m.category != null && keyOf(DateTime.fromMillisecondsSinceEpoch(m.loggedAt)) == today) m.category!,
    };
    var id = 100;
    for (final meal in reminderMeals) {
      if (!reminderOn(meal.id)) continue;
      final min = reminderMinutes(meal);
      for (var d = 0; d < 21; d++) {
        final at = DateTime(now.year, now.month, now.day + d, min ~/ 60, min % 60);
        if (!at.isAfter(now)) continue;
        if (d == 0 && loggedToday.contains(meal.id)) continue;
        final u = at.toUtc();
        await _plugin.zonedSchedule(
          id++,
          '${meal.label} time',
          'Tap to log what you ate.',
          tz.TZDateTime.utc(u.year, u.month, u.day, u.hour, u.minute),
          _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: meal.id,
        );
      }
    }
  } catch (e) {
    debugPrint('reminders schedule failed: $e');
  }
}

/// Shows one reminder right now, so you can see what it looks like.
Future<void> sendTestReminder() async {
  if (!_ready) return;
  final id = suggestCategoryForNow();
  await _plugin.show(1, '${categoryLabel(id)} time', 'Tap to log what you ate.', _details, payload: id);
}
