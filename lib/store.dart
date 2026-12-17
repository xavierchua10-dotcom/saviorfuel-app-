// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Data layer. The JSON shape is the same as the web app's, so a backup
// exported there imports here, and cloud sync works across both.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class MealCategory {
  final String id, label, emoji;
  const MealCategory(this.id, this.label, this.emoji);
}

const mealCategories = [
  MealCategory('breakfast', 'Breakfast', '🍳'),
  MealCategory('morning-snack', 'Morning Snacks', '🍎'),
  MealCategory('lunch', 'Lunch', '🍱'),
  MealCategory('evening-snack', 'Evening Snacks', '☕'),
  MealCategory('dinner', 'Dinner', '🍛'),
];

String categoryLabel(String? id) {
  for (final c in mealCategories) {
    if (c.id == id) return c.label;
  }
  return 'Other';
}

String suggestCategoryForNow() {
  final h = DateTime.now().hour;
  if (h < 10) return 'breakfast';
  if (h < 12) return 'morning-snack';
  if (h < 15) return 'lunch';
  if (h < 18) return 'evening-snack';
  return 'dinner';
}

const defaultMealSplit = {'breakfast': 25, 'morning-snack': 10, 'lunch': 30, 'evening-snack': 10, 'dinner': 25};

class ActivityLevel {
  final String id, label;
  final double mult;
  const ActivityLevel(this.id, this.label, this.mult);
}

const activityLevels = [
  ActivityLevel('sedentary', 'Sedentary · no exercise', 1.2),
  ActivityLevel('light', 'Light · 1-3 days/wk', 1.375),
  ActivityLevel('moderate', 'Moderate · 3-5 days/wk', 1.55),
  ActivityLevel('active', 'Very active · 6-7 days/wk', 1.725),
  ActivityLevel('extra', 'Extra active · hard job + training', 1.9),
];

class GoalOption {
  final String id, label, desc;
  final double pct, protein;
  const GoalOption(this.id, this.label, this.pct, this.protein, this.desc);
}

const goalOptions = [
  GoalOption('lose', 'Lose weight', -0.20, 2.0, 'About 20% under maintenance, with high protein to keep your muscle.'),
  GoalOption('maintain', 'Maintain', 0, 1.6, 'Around maintenance calories with balanced protein.'),
  GoalOption('gain', 'Build muscle', 0.10, 2.0, 'About 10% over maintenance, with high protein to build muscle.'),
];

GoalOption goalById(String? id) => goalOptions.firstWhere((g) => g.id == id, orElse: () => goalOptions[1]);

const ageLimits = [10, 100];
const heightLimits = [100, 250];
const weightLimits = [30, 300];

double cmToIn(num cm) => cm / 2.54;
double inToCm(num v) => v * 2.54;
double kgToLb(num kg) => kg * 2.20462;
double lbToKg(num lb) => lb / 2.20462;

const Map<String, num> defaultGoals = {'calories': 2000, 'protein': 150, 'carbs': 200, 'fat': 65, 'sugar': 50, 'sodium': 2300, 'water': 2500};
const Map<String, dynamic> defaultProfile = {'sex': 'male', 'age': 25, 'heightCm': 170, 'weightKg': 70, 'activityLevel': 'moderate', 'goal': 'maintain'};
const Map<String, dynamic> defaultAppSettings = {'unit': 'metric', 'haptic': true, 'theme': 'dark', 'aiScanConsent': false};

/// Whole numbers are kept as ints so they print and sync like the web app's.
num tidyNum(num v) => v == v.roundToDouble() ? v.round() : v;

num _clampNum(dynamic v, num maxV) {
  final n = v is num ? v : num.tryParse('${v ?? ''}');
  if (n == null || !n.isFinite || n <= 0) return 0;
  return tidyNum(min(n, maxV));
}

class Meal {
  String id, name;
  num calories, protein, carbs, fat, fiber, sugar, sodium;
  int loggedAt;
  String? category, photoId;

  Meal({
    required this.id,
    required this.name,
    this.calories = 0,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.fiber = 0,
    this.sugar = 0,
    this.sodium = 0,
    required this.loggedAt,
    this.category,
    this.photoId,
  });

  static Meal? fromJson(dynamic m) {
    if (m is! Map) return null;
    final t = m['loggedAt'] is num ? (m['loggedAt'] as num) : num.tryParse('${m['loggedAt']}');
    if (t == null || !t.isFinite || t <= 0) return null;
    var name = '${m['name'] ?? 'Food'}';
    if (name.length > 120) name = name.substring(0, 120);
    final id = '${m['id'] ?? ''}';
    return Meal(
      id: id.isEmpty ? newId('m') : id,
      name: name,
      calories: _clampNum(m['calories'], 20000),
      protein: _clampNum(m['protein'], 2000),
      carbs: _clampNum(m['carbs'], 2000),
      fat: _clampNum(m['fat'], 2000),
      fiber: _clampNum(m['fiber'], 1000),
      sugar: _clampNum(m['sugar'], 2000),
      sodium: _clampNum(m['sodium'], 50000),
      loggedAt: t.toInt(),
      category: m['category'] is String ? m['category'] as String : null,
      photoId: (m['photoId'] is String && (m['photoId'] as String).isNotEmpty) ? m['photoId'] as String : null,
    );
  }

  Map<String, dynamic> toJson({bool withPhoto = true}) => {
        'id': id,
        'name': name,
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
        'fiber': fiber,
        'sugar': sugar,
        'sodium': sodium,
        'loggedAt': loggedAt,
        if (category != null) 'category': category,
        if (withPhoto && photoId != null) 'photoId': photoId,
      };

  Meal copy({String? id, int? loggedAt, String? category}) => Meal(
        id: id ?? this.id,
        name: name,
        calories: calories,
        protein: protein,
        carbs: carbs,
        fat: fat,
        fiber: fiber,
        sugar: sugar,
        sodium: sodium,
        loggedAt: loggedAt ?? this.loggedAt,
        category: category ?? this.category,
        photoId: photoId,
      );
}

final _rand = Random();
String newId(String prefix) =>
    '${prefix}_${DateTime.now().millisecondsSinceEpoch}_${_rand.nextInt(1 << 30).toRadixString(36)}';

// ---- dates ----
String _p2(int n) => n.toString().padLeft(2, '0');
String dateKey(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.year}-${_p2(d.month)}-${_p2(d.day)}';
}

String keyOf(DateTime d) => '${d.year}-${_p2(d.month)}-${_p2(d.day)}';
DateTime dateOfKey(String key) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2], 12);
}

String todayKey() => keyOf(DateTime.now());
String addDaysKey(String key, int n) {
  final d = dateOfKey(key);
  return keyOf(DateTime(d.year, d.month, d.day + n, 12));
}

String dateKeyDaysAgo(int n) => addDaysKey(todayKey(), -n);

const weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const weekdayLong = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const monthLong = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

String formatDateLabel(String key) {
  if (key == todayKey()) return 'Today';
  if (key == dateKeyDaysAgo(1)) return 'Yesterday';
  final d = dateOfKey(key);
  return '${weekdayShort[d.weekday - 1]}, ${monthShort[d.month - 1]} ${d.day}';
}

String formatTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${_p2(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// 12345 -> "12,345"
String commas(num v) {
  final s = v.round().abs().toString();
  final out = StringBuffer(v.round() < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}

class Totals {
  double calories = 0, protein = 0, carbs = 0, fat = 0, fiber = 0, sugar = 0, sodium = 0;
}

Totals totalsFor(Iterable<Meal> meals) {
  final t = Totals();
  for (final m in meals) {
    t.calories += m.calories;
    t.protein += m.protein;
    t.carbs += m.carbs;
    t.fat += m.fat;
    t.fiber += m.fiber;
    t.sugar += m.sugar;
    t.sodium += m.sodium;
  }
  return t;
}

int pct(num value, num goal) => goal <= 0 ? 0 : (value / goal * 100).round().clamp(0, 100).toInt();
int pctUncapped(num value, num goal) => goal <= 0 ? 0 : max(0, (value / goal * 100).round());

/// 'on' = 75%..110% of the calorie goal.
String dayStatus(num calories, num goal) {
  if (goal <= 0 || calories <= 0) return 'none';
  final p = calories / goal;
  if (p > 1.1) return 'over';
  if (p >= 0.75) return 'on';
  return 'low';
}

class DayStats {
  final String key;
  final List<Meal> meals = [];
  double calories = 0;
  DayStats(this.key);
}

class Plan {
  final int tdee, calories, protein, carbs, fat;
  const Plan(this.tdee, this.calories, this.protein, this.carbs, this.fat);
}

Plan computePlan(Map<String, dynamic> p) {
  final w = (p['weightKg'] as num).toDouble(), h = (p['heightCm'] as num).toDouble(), a = (p['age'] as num).toDouble();
  final male = p['sex'] == 'male';
  final bmr = 10 * w + 6.25 * h - 5 * a + (male ? 5 : -161);
  final mult = activityLevels.firstWhere((x) => x.id == p['activityLevel'], orElse: () => activityLevels[2]).mult;
  final tdee = bmr * mult;
  final goal = goalById(p['goal'] as String?);
  final calories = max(male ? 1500 : 1200, (tdee * (1 + goal.pct)).round());
  final protein = (w * goal.protein).round();
  final fatCal = calories * 0.25;
  final fat = (fatCal / 9).round();
  final carbs = (max(0, calories - protein * 4 - fatCal) / 4).round();
  return Plan(tdee.round(), calories, protein, carbs, fat);
}

class Store extends ChangeNotifier {
  List<Meal> meals = [];
  Map<String, num> goals = Map.of(defaultGoals);
  Map<String, dynamic> profile = Map.of(defaultProfile);
  Map<String, dynamic> appSettings = Map.of(defaultAppSettings);
  List<Map<String, dynamic>> savedFoods = [];
  List<Map<String, dynamic>> myFoods = [];
  Map<String, num> water = {};
  Map<String, num> weights = {};
  Map<String, String> photos = {};
  Map<String, dynamic> lastServ = {};
  num? lastPlanTdee;
  num? goalsWeightKg;

  Directory? _dir;
  Future<void> _writing = Future.value();
  bool _photosDirty = false;
  final Map<String, Uint8List> _photoBytes = {};

  /// Called after every local change (cloud sync hooks in here).
  VoidCallback? onSaved;

  File? _file(String name) => _dir == null ? null : File('${_dir!.path}/$name');

  Future<void> load() async {
    _dir = await getApplicationDocumentsDirectory();
    final f = _file('saviorfuel.json')!;
    if (await f.exists()) {
      final raw = await f.readAsString();
      try {
        apply(jsonDecode(raw) as Map<String, dynamic>);
      } catch (e) {
        debugPrint('SaviorFuel: unreadable store $e');
        await _file('saviorfuel_unreadable.json')!.writeAsString(raw);
      }
    }
    final pf = _file('photos.json')!;
    if (await pf.exists()) {
      try {
        photos = (jsonDecode(await pf.readAsString()) as Map).map((k, v) => MapEntry('$k', '$v'));
      } catch (_) {}
    }
    await makeSafetyCopy('daily');
  }

  static Map<String, num> _numMap(dynamic m) {
    final out = <String, num>{};
    if (m is Map) {
      m.forEach((k, v) {
        if (v is num && v.isFinite) out['$k'] = tidyNum(v);
      });
    }
    return out;
  }

  static List<Map<String, dynamic>> _maps(dynamic l) =>
      l is List ? l.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : [];

  static Map<String, num> cleanWeights(dynamic w) {
    final out = _numMap(w);
    out.removeWhere((k, v) => !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(k) || v < weightLimits[0] || v > weightLimits[1]);
    return out;
  }

  void apply(Map<String, dynamic> j) {
    meals = (j['meals'] is List) ? (j['meals'] as List).map(Meal.fromJson).whereType<Meal>().toList() : [];
    goals = {...defaultGoals, ..._numMap(j['goals'])};
    profile = {...defaultProfile, if (j['profile'] is Map) ...Map<String, dynamic>.from(j['profile'] as Map)};
    appSettings = {...defaultAppSettings, if (j['appSettings'] is Map) ...Map<String, dynamic>.from(j['appSettings'] as Map)};
    savedFoods = _maps(j['savedFoods']);
    myFoods = _maps(j['myFoods']);
    water = _numMap(j['water']);
    weights = cleanWeights(j['weights']);
    lastServ = j['lastServ'] is Map ? Map<String, dynamic>.from(j['lastServ'] as Map) : {};
    lastPlanTdee = j['lastPlanTdee'] is num ? j['lastPlanTdee'] as num : null;
    goalsWeightKg = j['goalsWeightKg'] is num ? j['goalsWeightKg'] as num : null;
  }

  Map<String, dynamic> toJson() => {
        'meals': meals.map((m) => m.toJson()).toList(),
        'goals': goals,
        'profile': profile,
        'appSettings': appSettings,
        'savedFoods': savedFoods,
        'myFoods': myFoods,
        'water': water,
        'weights': weights,
        'lastServ': lastServ,
        if (lastPlanTdee != null) 'lastPlanTdee': lastPlanTdee,
        if (goalsWeightKg != null) 'goalsWeightKg': goalsWeightKg,
      };

  /// Rebuild the screen and write to disk.
  void save({bool sync = true}) {
    notifyListeners();
    final json = jsonEncode(toJson());
    final photoJson = _photosDirty ? jsonEncode(photos) : null;
    _photosDirty = false;
    _writing = _writing.then((_) async {
      try {
        if (_dir == null) return;
        final tmp = _file('saviorfuel.tmp')!;
        await tmp.writeAsString(json, flush: true);
        await tmp.rename(_file('saviorfuel.json')!.path);
        if (photoJson != null) await _file('photos.json')!.writeAsString(photoJson);
      } catch (e) {
        debugPrint('SaviorFuel: save failed $e');
      }
    });
    if (sync) onSaved?.call();
  }

  void touch() => notifyListeners();

  // ---- meals ----
  Meal? mealById(String id) {
    for (final m in meals) {
      if (m.id == id) return m;
    }
    return null;
  }

  List<Meal> mealsForDay(String key) =>
      meals.where((m) => dateKey(m.loggedAt) == key).toList()..sort((a, b) => b.loggedAt - a.loggedAt);

  Map<String, DayStats> dayStats() {
    final map = <String, DayStats>{};
    for (final m in meals) {
      final k = dateKey(m.loggedAt);
      final d = map.putIfAbsent(k, () => DayStats(k));
      d.meals.add(m);
      d.calories += m.calories;
    }
    return map;
  }

  ({int current, int best}) streak(Map<String, DayStats> map) {
    var cur = 0;
    var d = map.containsKey(todayKey()) ? 0 : 1;
    while (map.containsKey(dateKeyDaysAgo(d))) {
      cur++;
      d++;
    }
    var best = 0, run = 0;
    String? prev;
    for (final k in map.keys.toList()..sort()) {
      run = (prev != null && addDaysKey(prev, 1) == k) ? run + 1 : 1;
      best = max(best, run);
      prev = k;
    }
    return (current: cur, best: best);
  }

  // ---- meal split ----
  Map<String, int> mealSplitPcts() {
    final u = appSettings['mealSplit'];
    return {
      for (final c in mealCategories)
        c.id: (u is Map && u[c.id] is num && u[c.id] >= 0 && u[c.id] <= 100) ? (u[c.id] as num).round() : defaultMealSplit[c.id]!,
    };
  }

  ({int cal, int p, int c, int f}) mealTarget(String id, [int mult = 1]) {
    final pc = (mealSplitPcts()[id] ?? 0) / 100;
    return (
      cal: (goals['calories']! * pc * mult).round(),
      p: (goals['protein']! * pc * mult).round(),
      c: (goals['carbs']! * pc * mult).round(),
      f: (goals['fat']! * pc * mult).round(),
    );
  }

  bool groupCollapsed(String id) {
    final m = appSettings['collapsedMeals'];
    return m is Map && m[id] == true;
  }

  void setGroupCollapsed(String id, bool v) {
    final m = Map<String, dynamic>.from(appSettings['collapsedMeals'] is Map ? appSettings['collapsedMeals'] as Map : {});
    if (v) {
      m[id] = true;
    } else {
      m.remove(id);
    }
    appSettings['collapsedMeals'] = m;
  }

  // ---- water / weight ----
  int waterFor(String key) => max(0, (water[key] ?? 0).round());
  void addWater(String key, int delta) {
    final next = max(0, waterFor(key) + delta);
    if (next == 0) {
      water.remove(key);
    } else {
      water[key] = next;
    }
    save();
  }

  void recordWeight(num kg) {
    weights[todayKey()] = tidyNum((kg * 10).round() / 10);
    appSettings.remove('weightAssumed');
  }

  List<MapEntry<String, num>> weightSeries() {
    final keys = weights.keys.toList()..sort();
    if (keys.isEmpty) {
      return appSettings['weightAssumed'] == true ? [] : [MapEntry(todayKey(), profile['weightKg'] as num)];
    }
    return [for (final k in keys) MapEntry(k, weights[k]!)];
  }

  // ---- photos ----
  Uint8List? photoBytes(String? id) {
    if (id == null) return null;
    final s = photos[id];
    if (s == null) return null;
    return _photoBytes.putIfAbsent(id, () => base64Decode(s.substring(s.indexOf(',') + 1)));
  }

  void addPhoto(String id, Uint8List jpeg) {
    photos[id] = 'data:image/jpeg;base64,${base64Encode(jpeg)}';
    capPhotos();
  }

  void capPhotos() {
    final when = <String, int>{};
    for (final m in meals) {
      if (m.photoId != null) when[m.photoId!] = max(when[m.photoId!] ?? 0, m.loggedAt);
    }
    if (photos.length > 60) {
      final ids = photos.keys.toList()..sort((a, b) => (when[b] ?? 0) - (when[a] ?? 0));
      for (final id in ids.skip(60)) {
        photos.remove(id);
      }
    }
    _photosDirty = true;
  }

  void removePhoto(String mealId) {
    final m = mealById(mealId);
    final pid = m?.photoId;
    if (m == null || pid == null) return;
    m.photoId = null;
    if (!meals.any((x) => x.photoId == pid)) {
      photos.remove(pid);
      _photosDirty = true;
    }
    save();
  }

  // ---- backup ----
  String exportJson() => const JsonEncoder.withIndent('  ').convert({...toJson(), 'photos': photos});

  /// Throws if the text is not a SaviorFuel backup.
  static Map<String, dynamic> parseBackup(String text) {
    final j = jsonDecode(text);
    if (j is! Map || j['meals'] is! List) throw const FormatException('Not a SaviorFuel backup');
    return Map<String, dynamic>.from(j);
  }

  Future<void> importBackup(Map<String, dynamic> j) async {
    await makeSafetyCopy('before import');
    apply(j);
    photos = {};
    _photoBytes.clear();
    if (j['photos'] is Map) {
      (j['photos'] as Map).forEach((k, v) {
        if (v is String && v.startsWith('data:image/jpeg;base64,') && meals.any((m) => m.photoId == k)) photos['$k'] = v;
      });
    }
    _photosDirty = true;
    save();
  }

  Future<List<Map<String, dynamic>>> readBackups() async {
    final f = _file('backups.json');
    if (f == null || !await f.exists()) return [];
    try {
      return _maps(jsonDecode(await f.readAsString()));
    } catch (_) {
      return [];
    }
  }

  Future<void> makeSafetyCopy(String reason) async {
    if (_dir == null || (meals.isEmpty && savedFoods.isEmpty && myFoods.isEmpty)) return;
    try {
      final list = await readBackups();
      if (reason == 'daily' && list.isNotEmpty && list[0]['reason'] == 'daily' && dateKey(list[0]['ts'] as int) == todayKey()) return;
      list.insert(0, {
        'ts': DateTime.now().millisecondsSinceEpoch,
        'reason': reason,
        'meals': meals.map((m) => m.toJson()).toList(),
        'goals': goals,
        'profile': profile,
        'savedFoods': savedFoods,
        'myFoods': myFoods,
        'water': water,
      });
      await _file('backups.json')!.writeAsString(jsonEncode(list.take(5).toList()));
    } catch (e) {
      debugPrint('SaviorFuel: safety copy failed $e');
    }
  }

  /// Adds back what is missing; never deletes. Returns meals added.
  Future<int> restoreCopy(Map<String, dynamic> b) async {
    await makeSafetyCopy('before restore');
    final have = meals.map((m) => m.id).toSet();
    var added = 0;
    for (final m in (b['meals'] as List? ?? []).map(Meal.fromJson).whereType<Meal>()) {
      if (!have.contains(m.id)) {
        meals.add(m);
        added++;
      }
    }
    String fk(Map f) => '${f['id'] ?? f['product_name'] ?? f['name']}'.toLowerCase();
    void merge(List<Map<String, dynamic>> cur, dynamic other) {
      final seen = cur.map(fk).toSet();
      for (final f in _maps(other)) {
        if (seen.add(fk(f))) cur.add(f);
      }
    }

    merge(savedFoods, b['savedFoods']);
    merge(myFoods, b['myFoods']);
    _numMap(b['water']).forEach((k, v) => water.putIfAbsent(k, () => v));
    save();
    return added;
  }

  void eraseAll() {
    meals = [];
    goals = Map.of(defaultGoals);
    profile = Map.of(defaultProfile);
    appSettings = {...defaultAppSettings, 'welcomed': true};
    savedFoods = [];
    myFoods = [];
    water = {};
    weights = {};
    photos = {};
    lastServ = {};
    lastPlanTdee = null;
    goalsWeightKg = null;
    _photosDirty = true;
    save();
  }
}

final store = Store();
