// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Food data: built-in list, saved foods, USDA / Open Food Facts, pictures.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'store.dart';
import 'ui.dart';

/// The SaviorFuel server (Firebase Functions) keeps the Gemini and Play keys private.
const workerUrl = 'https://asia-southeast1-saviorfuel-64e86.cloudfunctions.net/api';

/// The Worker only answers requests from SaviorFuel's own site, so the app says who it is.
const workerOrigin = 'https://xavierchua10-dotcom.github.io';

const offHeaders = {'User-Agent': 'SaviorFuel/1.0'};

class Nut {
  final double cal, protein, carbs, fat, fiber, sugar, sodium; // sodium in mg
  const Nut({this.cal = 0, this.protein = 0, this.carbs = 0, this.fat = 0, this.fiber = 0, this.sugar = 0, this.sodium = 0});
  Nut scale(double k) => Nut(cal: cal * k, protein: protein * k, carbs: carbs * k, fat: fat * k, fiber: fiber * k, sugar: sugar * k, sodium: sodium * k);
}

class Measure {
  final String label;
  final double grams;
  const Measure(this.label, this.grams);
}

/// One row in search results. [source] is 'saved', 'usda' or 'off'.
class Food {
  final String name, brand, image, note, source, servingLabel;
  final Nut nut;
  final bool mine, builtin, fav;
  final bool missingMacros;
  final String? myId, servingSizeText;
  final double? servingGrams;
  final List<Measure> measures;

  const Food({
    required this.name,
    this.brand = '',
    this.image = '',
    this.note = '',
    required this.source,
    this.servingLabel = '100g',
    required this.nut,
    this.mine = false,
    this.builtin = false,
    this.fav = false,
    this.missingMacros = false,
    this.myId,
    this.servingSizeText,
    this.servingGrams,
    this.measures = const [],
  });

  String get key => name.trim().toLowerCase();
  bool get per100 => RegExp(r'^\s*100\s*g\s*$', caseSensitive: false).hasMatch(servingLabel);

  static double _d(dynamic v) {
    final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    return (n == null || !n.isFinite) ? 0 : n;
  }

  static Food fromSaved(Map<String, dynamic> j) {
    final n = j['nutriments'] is Map ? j['nutriments'] as Map : {};
    return Food(
      name: '${j['product_name'] ?? ''}',
      brand: '${j['brands'] ?? ''}',
      image: '${j['_image'] ?? ''}',
      note: '${j['_note'] ?? ''}',
      source: 'saved',
      servingLabel: '${j['_servingLabel'] ?? '100g'}',
      fav: j['_fav'] == true,
      builtin: j['_builtin'] == true,
      servingGrams: j['_servingGrams'] is num ? (j['_servingGrams'] as num).toDouble() : null,
      servingSizeText: j['_servingSizeText'] as String?,
      measures: [
        for (final m in (j['_measures'] as List? ?? []))
          if (m is Map) Measure('${m['label']}', _d(m['grams'])),
      ],
      nut: Nut(
        cal: _d(n['energy-kcal_100g']),
        protein: _d(n['proteins_100g']),
        carbs: _d(n['carbohydrates_100g']),
        fat: _d(n['fat_100g']),
        fiber: _d(n['fiber_100g']),
        sugar: _d(n['sugars_100g']),
        sodium: _d(n['sodium_100g_mg']),
      ),
    );
  }

  static Food fromMine(Map<String, dynamic> f) => Food(
        name: '${f['name']}',
        source: 'saved',
        mine: true,
        myId: '${f['id']}',
        servingLabel: '${f['serving'] ?? ''}'.isEmpty ? '1 serving' : '${f['serving']}',
        nut: Nut(cal: _d(f['calories']), protein: _d(f['protein']), carbs: _d(f['carbs']), fat: _d(f['fat']), fiber: _d(f['fiber'])),
      );
}

List<Food> myFoodList() => store.myFoods.map(Food.fromMine).toList();

/// Sanity check for database numbers. Returns a warning or ''.
String foodDataNote(Food f) {
  if (f.source == 'saved') return f.note;
  if (f.missingMacros) return 'This food has some macro data missing, so it counts as 0 — your totals may come out low.';
  final n = f.nut;
  final fromMacros = 4 * n.protein + 4 * n.carbs + 9 * n.fat;
  if (n.cal >= 60 && fromMacros > 0 && (n.cal - fromMacros).abs() / n.cal > 0.35) {
    return 'Its calories (${n.cal.round()}) and macros (about ${fromMacros.round()} kcal worth) don’t agree — worth checking the label.';
  }
  return '';
}

// ---- pictures ----
List<MapEntry<RegExp, String>> _iconRules = [], _emojiRules = [];

Future<void> loadFoodRules() async {
  final j = jsonDecode(await rootBundle.loadString('assets/food_rules.json')) as Map;
  List<MapEntry<RegExp, String>> parse(List l) =>
      [for (final r in l) MapEntry(RegExp(r[0] as String, caseSensitive: false), r[1] as String)];
  _iconRules = parse(j['icons'] as List);
  _emojiRules = parse(j['emoji'] as List);
}

final Map<String, String?> _iconCache = {};
String? foodIcon(String name) => _iconCache.putIfAbsent(name, () {
      for (final r in _iconRules) {
        if (r.key.hasMatch(name)) return r.value;
      }
      return null;
    });

String foodEmoji(String name) {
  for (final r in _emojiRules) {
    if (r.key.hasMatch(name)) return r.value;
  }
  return '🍽️';
}

/// Packaged-food names often arrive in ALL CAPS; show them normally.
String tidyName(String n) {
  if (!RegExp('[A-Z]').hasMatch(n) || n != n.toUpperCase()) return n;
  return n.toLowerCase().replaceAllMapped(RegExp(r"(^|[\s\-/(])('?)([a-z])"), (m) => '${m[1]}${m[2]}${m[3]!.toUpperCase()}');
}

({String main, String extra}) splitFoodName(String name) {
  final m = RegExp(r'^(.+?)\s*\((.+)\)\s*$').firstMatch(name);
  return m != null ? (main: m[1]!, extra: m[2]!) : (main: name, extra: '');
}

/// The square picture beside a food: web photo, dish icon, or emoji.
Widget foodThumb(String name, {String image = '', double size = 44}) {
  Widget fallback() {
    final ico = foodIcon(name);
    return ico != null
        ? Image.asset('assets/icons/$ico.webp', width: size * 0.92, height: size * 0.92, cacheWidth: 160)
        : Text(foodEmoji(name), style: TextStyle(fontSize: size * 0.5));
  }

  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(color: pal.panel2, borderRadius: BorderRadius.circular(size * 0.28)),
    child: image.startsWith('https://')
        ? Image.network(image, width: size, height: size, fit: BoxFit.cover, headers: offHeaders, errorBuilder: (_, __, ___) => fallback())
        : fallback(),
  );
}

// ---- built-in foods ----
const _builtinFiles = [
  'rice-noodles-breakfast', 'malaysian-dishes', 'kuih-desserts-drinks', 'western-staples', 'fruit-veg-asian-more',
  'malaysian-part1-malay', 'malaysian-part2-chinese-kopitiam', 'malaysian-part3-indian-mamak', 'malaysian-part4-nyonya-east-malaysia',
  'malaysian-part5-drinks-fruit-staples', 'nutrition-part1-chains', 'nutrition-part2-packaged-brands', 'nutrition-part3-sg-th-id-ph-bn',
  'nutrition-part4-japan-korea-vn-china', 'nutrition-part5-western-mideast-indian', 'nutrition-part6-raw-ingredients',
  'nutrition-part7-snacks-bakery-fitness', 'nutrition2-part1-indonesian', 'nutrition2-part2-indo-brands-malaysian-regional',
  'nutrition2-part3-convenience-hk-taiwan', 'nutrition2-part4-thai-vn-khmer-lao-burmese', 'nutrition3-part1-south-asian',
  'nutrition3-part2-european-american-latin', 'nutrition3-part3-produce-meat-seafood', 'nutrition3-part4-healthy-special-diet',
  'nutrition3-part5-dessert-cafe-bakery',
];

List<Food> builtinFoods = [];
Future<void>? _builtinLoading;

Future<void> loadBuiltinFoods() => _builtinLoading ??= () async {
      final all = <Food>[];
      for (final file in _builtinFiles) {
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
          final label = p[1] + ((g > 0 && !hasUnit) ? ' (${tidyNum(g)} g)' : '');
          all.add(Food(
            name: p[0],
            source: 'saved',
            builtin: true,
            servingLabel: label,
            nut: Nut(cal: n(3), protein: n(4), carbs: n(5), fat: n(6), sugar: n(7), sodium: n(8)),
          ));
        }
      }
      builtinFoods = all;
    }();

/// Every typed word must appear; word-start matches come first.
List<Food> searchBuiltin(String query) {
  final q = query.trim().toLowerCase();
  if (q.length < 2) return [];
  final toks = q.split(RegExp(r'\s+'));
  final have = {...myFoodList().map((f) => f.key), ...store.savedFoods.map((f) => '${f['product_name']}'.trim().toLowerCase())};
  final scored = <({Food f, double s})>[];
  for (var i = 0; i < builtinFoods.length; i++) {
    final f = builtinFoods[i];
    final k = f.key;
    if (have.contains(k)) continue;
    var score = 0.0;
    var ok = true;
    for (final t in toks) {
      final at = k.indexOf(t);
      if (at < 0) {
        ok = false;
        break;
      }
      final prev = at > 0 ? k[at - 1] : ' ';
      if (!(prev == ' ' || prev == '(' || prev == '/')) score += 2;
    }
    if (!ok) continue;
    if (toks.length == 1 && k.startsWith(q)) score -= 1;
    scored.add((f: f, s: score + i / 100000));
  }
  scored.sort((a, b) => a.s.compareTo(b.s));
  return scored.take(12).map((x) => x.f).toList();
}

List<Food> searchSaved(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return [];
  return [
    ...myFoodList().where((f) => f.key.contains(q)),
    ...store.savedFoods.map(Food.fromSaved).where((f) => f.key.contains(q)).take(8),
  ];
}

List<Food> popularFoods() {
  final out = <Food>[];
  for (final q in ['nasi lemak', 'roti canai', 'teh tarik', 'mee goreng', 'char kuey teow', 'laksa']) {
    final hit = searchBuiltin(q);
    if (hit.isNotEmpty && !out.any((f) => f.key == hit.first.key)) out.add(hit.first);
  }
  return out;
}

// ---- online ----
double? _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

Food? _usdaFood(Map food) {
  final n = <String, double>{};
  double? atwater;
  for (final fn in (food['foodNutrients'] as List? ?? [])) {
    if (fn is! Map) continue;
    final name = '${fn['nutrientName'] ?? ''}', unit = fn['unitName'], v = _num(fn['value']);
    if (v == null) continue;
    if (unit == 'KCAL' && name.startsWith('Energy (Atwater')) {
      atwater ??= v;
    } else if (name == 'Energy' && unit == 'KCAL') {
      n['cal'] = v;
    } else if (name == 'Protein') {
      n['protein'] = v;
    } else if (name == 'Carbohydrate, by difference') {
      n['carbs'] = v;
    } else if (name == 'Total lipid (fat)') {
      n['fat'] = v;
    } else if (name == 'Fiber, total dietary') {
      n['fiber'] = v;
    } else if (name == 'Sugars, total including NLEA' || name == 'Total Sugars' || name == 'Sugars, Total') {
      n['sugar'] = v;
    } else if (name == 'Sodium, Na') {
      n['sodium'] = v;
    }
  }
  final cal = n['cal'] ?? atwater;
  final name = '${food['description'] ?? ''}'.replaceAll(RegExp(r'\s*\([^)]*USDA[^)]*\)', caseSensitive: false), '').trim();
  if (name.isEmpty || cal == null) return null;
  final measures = <Measure>[];
  for (final m in (food['foodMeasures'] as List? ?? [])) {
    if (m is! Map) continue;
    final g = _num(m['gramWeight']) ?? 0;
    final text = '${m['disseminationText'] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (g <= 0 || text.isEmpty || text.toLowerCase().contains('quantity not specified')) continue;
    final label = text.replaceFirst(RegExp(r'^1\s+'), '');
    if (!measures.any((x) => x.label == label)) measures.add(Measure(label, g));
  }
  return Food(
    name: name,
    brand: '${food['brandOwner'] ?? ''}',
    source: 'usda',
    missingMacros: n['protein'] == null || n['carbs'] == null || n['fat'] == null,
    measures: measures.take(4).toList(),
    nut: Nut(cal: cal, protein: n['protein'] ?? 0, carbs: n['carbs'] ?? 0, fat: n['fat'] ?? 0, fiber: n['fiber'] ?? 0, sugar: n['sugar'] ?? 0, sodium: n['sodium'] ?? 0),
  );
}

Future<List<Map>> _usdaRaw(String q, {bool branded = false}) async {
  final url = Uri.parse('$workerUrl/usda?q=${Uri.encodeQueryComponent(q)}${branded ? '&type=branded' : ''}');
  final res = await http.get(url, headers: {'Origin': workerOrigin}).timeout(const Duration(seconds: 7));
  if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
  return ((jsonDecode(utf8.decode(res.bodyBytes)) as Map)['foods'] as List? ?? []).whereType<Map>().toList();
}

const _offFields = 'product_name,brands,nutriments,serving_quantity,serving_size,image_front_thumb_url,image_thumb_url,image_small_url';

Food? _offFood(Map p) {
  final name = '${p['product_name'] ?? ''}'.trim();
  if (name.isEmpty || p['nutriments'] is! Map) return null;
  final n = p['nutriments'] as Map;
  double v(String k) => _num(n[k]) ?? 0;
  var kcal = v('energy-kcal_100g');
  if (kcal <= 0) {
    final kj = _num(n['energy-kj_100g']) ?? v('energy_100g');
    if (kj > 0) kcal = (kj / 4.184).roundToDouble();
  }
  if (kcal <= 0) kcal = (4 * v('proteins_100g') + 4 * v('carbohydrates_100g') + 9 * v('fat_100g')).roundToDouble();
  final sq = _num(p['serving_quantity']);
  final brands = p['brands'];
  return Food(
    name: name,
    brand: brands is List ? brands.join(',') : '${brands ?? ''}',
    source: 'off',
    image: '${p['image_front_thumb_url'] ?? p['image_thumb_url'] ?? p['image_small_url'] ?? ''}',
    servingGrams: (sq != null && sq > 0) ? sq : null,
    servingSizeText: p['serving_size']?.toString(),
    missingMacros: n['proteins_100g'] == null || n['carbohydrates_100g'] == null || n['fat_100g'] == null,
    nut: Nut(cal: kcal, protein: v('proteins_100g'), carbs: v('carbohydrates_100g'), fat: v('fat_100g'), fiber: v('fiber_100g'), sugar: v('sugars_100g'), sodium: v('sodium_100g') * 1000),
  );
}

final Map<String, ({DateTime at, List<Food> list})> _searchCache = {};

Future<List<Food>> _cached(String key, Future<List<Food>> Function() fetch) async {
  final hit = _searchCache[key];
  if (hit != null && DateTime.now().difference(hit.at).inMinutes < 10) return hit.list;
  try {
    final list = await fetch();
    _searchCache[key] = (at: DateTime.now(), list: list);
    if (_searchCache.length > 80) _searchCache.remove(_searchCache.keys.first);
    return list;
  } catch (e) {
    debugPrint('SaviorFuel: search failed $key $e');
    return [];
  }
}

Future<List<Food>> fetchUsda(String q) => _cached('usda|${q.toLowerCase()}', () async => (await _usdaRaw(q)).map(_usdaFood).whereType<Food>().toList());

Future<List<Food>> fetchOff(String q) => _cached('off|${q.toLowerCase()}', () async {
      final url = Uri.parse(
          'https://world.openfoodfacts.org/cgi/search.pl?search_terms=${Uri.encodeQueryComponent(q)}&search_simple=1&action=process&json=1&page_size=10&fields=$_offFields');
      final res = await http.get(url, headers: offHeaders).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      return ((jsonDecode(utf8.decode(res.bodyBytes)) as Map)['products'] as List? ?? [])
          .whereType<Map>()
          .map(_offFood)
          .whereType<Food>()
          .where((f) => f.nut.cal > 0)
          .toList();
    });

String _strip(String c) => c.replaceFirst(RegExp(r'^0+'), '');

/// Result of a barcode lookup. [food] null means not found; [offline] means it could not be checked.
Future<({Food? food, String name, bool offline})> lookupBarcode(String code) async {
  for (final f in store.myFoods) {
    if (f['barcode'] != null && _strip('${f['barcode']}') == _strip(code)) return (food: Food.fromMine(f), name: '', offline: false);
  }
  var offline = false;
  var partial = '';
  try {
    final url = Uri.parse('https://world.openfoodfacts.org/api/v2/product/${Uri.encodeComponent(code)}.json?fields=$_offFields');
    final res = await http.get(url, headers: offHeaders).timeout(const Duration(seconds: 10));
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    if (data['status'] == 1 && data['product'] is Map) {
      final f = _offFood(data['product'] as Map);
      if (f != null && f.nut.cal > 0) return (food: f, name: '', offline: false);
      partial = f?.name ?? '';
    }
  } catch (e) {
    offline = true;
  }
  try {
    for (final raw in await _usdaRaw(code, branded: true)) {
      if (_strip('${raw['gtinUpc'] ?? ''}') != _strip(code)) continue;
      var f = _usdaFood(raw);
      if (f == null) break;
      final sz = _num(raw['servingSize']) ?? 0;
      if (sz > 0 && '${raw['servingSizeUnit'] ?? ''}'.toLowerCase().startsWith('g')) {
        final label = '${raw['householdServingFullText'] ?? 'serving'}'.replaceAll(RegExp(r'\s+'), ' ').trim();
        f = Food(name: f.name, brand: f.brand, source: 'usda', nut: f.nut, measures: [Measure(label, sz)], missingMacros: f.missingMacros);
      }
      return (food: f, name: '', offline: false);
    }
  } catch (e) {
    debugPrint('SaviorFuel: USDA barcode $e');
  }
  return (food: null, name: partial, offline: offline);
}

// ---- serving picker ----
const ozGrams = 28.3495;

class ServingUnit {
  final String id, label;
  final double? grams;
  final double step, defaultQty;
  const ServingUnit(this.id, this.label, this.grams, this.step, this.defaultQty);
}

double? parseServingGrams(String text) {
  final m = RegExp(r'\(\s*(\d+(?:\.\d+)?)\s*g(?:ram|rams|m)?\b', caseSensitive: false).firstMatch(text) ??
      RegExp(r'^\s*(\d+(?:\.\d+)?)\s*g(?:ram|rams|m)?\s*$', caseSensitive: false).firstMatch(text);
  return m == null ? null : double.tryParse(m[1]!);
}

/// A picked food plus how it is being measured.
class Pick {
  final String name, brand, image, from, note, servingLabel;
  final Nut? per100, whole;
  final double? servingGrams;
  final List<Measure> measures;
  String unitId = 'g';
  double qty = 100;

  Pick._({required this.name, this.brand = '', this.image = '', required this.from, this.note = '', this.servingLabel = '', this.per100, this.whole, this.servingGrams, this.measures = const []});

  factory Pick.of(Food f) {
    final brand = f.brand.split(',').first.trim();
    Pick p;
    if (f.source == 'saved') {
      final from = f.mine ? 'From My Foods' : (f.builtin ? 'Built-in food (estimate)' : 'From your saved foods');
      if (f.per100) {
        p = Pick._(name: f.name, brand: brand, image: f.image, from: from, note: f.note, servingGrams: f.servingGrams, servingLabel: f.servingSizeText ?? '', measures: f.measures, per100: f.nut);
      } else {
        final sg = parseServingGrams(f.servingLabel);
        p = Pick._(name: f.name, image: f.image, from: from, note: f.note, whole: f.nut, servingLabel: f.servingLabel, servingGrams: sg, per100: sg != null && sg > 0 ? f.nut.scale(100 / sg) : null);
      }
    } else {
      p = Pick._(name: f.name, brand: brand, image: f.image, from: 'From search', note: foodDataNote(f), per100: f.nut, servingGrams: f.source == 'off' ? f.servingGrams : null, servingLabel: f.source == 'off' ? (f.servingSizeText ?? '') : '', measures: f.measures);
    }
    p._init();
    return p;
  }

  List<ServingUnit> get units => [
        if ((servingGrams ?? 0) > 0) ServingUnit('serving', 'Serving${servingLabel.isNotEmpty ? ' · $servingLabel' : ''}', servingGrams, 0.5, 1)
        else if (whole != null) ServingUnit('serving', 'Serving${servingLabel.isNotEmpty ? ' · $servingLabel' : ''}', null, 0.5, 1),
        for (var i = 0; i < measures.length && i < 4; i++) ServingUnit('m$i', '${measures[i].label} · ${measures[i].grams.round()} g', measures[i].grams, 0.5, 1),
        if (per100 != null) const ServingUnit('g', 'g', 1, 10, 100),
        if (per100 != null) const ServingUnit('oz', 'oz', ozGrams, 0.5, 1),
      ];

  ServingUnit get unit => units.firstWhere((u) => u.id == unitId, orElse: () => units.first);

  void _init() {
    final list = units;
    var u = list.first;
    if (u.id != 'serving') u = list.firstWhere((x) => x.id == 'g', orElse: () => u);
    unitId = u.id;
    qty = u.defaultQty;
    final last = store.lastServ[name.toLowerCase().trim()];
    if (last is Map && last['q'] is num && (last['q'] as num) > 0 && list.any((x) => x.id == last['u'])) {
      unitId = last['u'] as String;
      qty = (last['q'] as num).toDouble();
    }
  }

  void setUnit(String id) {
    final old = unit;
    final next = units.firstWhere((u) => u.id == id);
    qty = (old.grams != null && next.grams != null) ? qty * old.grams! / next.grams! : next.defaultQty;
    unitId = id;
  }

  Nut get total {
    final u = unit;
    return u.grams == null ? whole!.scale(qty) : per100!.scale(qty * u.grams! / 100);
  }

  double get shownQty => unitId == 'g' ? qty.roundToDouble() : (qty * 100).round() / 100;

  String get equivalent {
    final g = unit.grams;
    if (g == null) return '';
    if (unitId == 'g') return '= ${tidyNum((qty * g / ozGrams * 10).round() / 10)} oz';
    return '= ${tidyNum((qty * g * 10).round() / 10)} g';
  }

  /// Remember the serving used last for this food.
  void remember() {
    if (qty <= 0) return;
    final q = tidyNum(shownQty);
    final u = unit;
    final t = u.id == 'serving' ? (q == 1 ? 'serving' : 'servings') : (u.id == 'g' || u.id == 'oz') ? u.id : u.label.split(' · ').first;
    final k = name.toLowerCase().trim();
    store.lastServ.remove(k);
    store.lastServ[k] = {'u': u.id, 'q': q, 't': '$q $t'};
    while (store.lastServ.length > 200) {
      store.lastServ.remove(store.lastServ.keys.first);
    }
  }
}

/// Keeps a picked food on the phone so it can be found again offline.
void saveFoodToCache(Food f) {
  if (f.mine || (f.source == 'saved' && !f.builtin)) return;
  final k = f.key;
  if (k.isEmpty) return;
  final prevFav = store.savedFoods.any((e) => '${e['product_name']}'.trim().toLowerCase() == k && e['_fav'] == true);
  final per100 = f.source != 'saved';
  final entry = <String, dynamic>{
    'product_name': f.name,
    'brands': f.brand.split(',').first,
    '_image': f.image,
    '_note': foodDataNote(f),
    '_source': 'saved',
    '_servingLabel': per100 ? '100g' : f.servingLabel,
    'nutriments': {
      'energy-kcal_100g': tidyNum(f.nut.cal),
      'proteins_100g': tidyNum(f.nut.protein),
      'carbohydrates_100g': tidyNum(f.nut.carbs),
      'fat_100g': tidyNum(f.nut.fat),
      'fiber_100g': tidyNum(f.nut.fiber),
      'sugars_100g': tidyNum(f.nut.sugar),
      'sodium_100g_mg': tidyNum(f.nut.sodium),
    },
    if (per100) '_servingGrams': f.servingGrams,
    if (per100) '_servingSizeText': f.servingSizeText,
    if (per100) '_measures': [for (final m in f.measures) {'label': m.label, 'grams': m.grams}],
    if (f.builtin) '_builtin': true,
    if (prevFav) '_fav': true,
  };
  store.savedFoods.removeWhere((e) => '${e['product_name']}'.trim().toLowerCase() == k);
  store.savedFoods.insert(0, entry);
  if (store.savedFoods.length > 200) store.savedFoods.length = 200;
}
