// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Full-screen food search, Quick add and My Foods.
import 'dart:async';

import 'package:flutter/material.dart';

import 'foods.dart';
import 'meal_sheet.dart';
import 'scan.dart';
import 'store.dart';
import 'ui.dart';

/// Opens search. With [replacing] the chosen food is returned (AI scan "Search instead").
Future<Pick?> openFoodSearch(BuildContext context, {bool replacing = false}) =>
    Navigator.push<Pick>(context, MaterialPageRoute(builder: (_) => _SearchPage(replacing: replacing)));

/// Pick a food and log it. Shared by search and barcode.
Future<bool> logFood(BuildContext context, Food f) async {
  saveFoodToCache(f);
  store.save();
  return openMealSheet(context, pick: Pick.of(f));
}

class _SearchPage extends StatefulWidget {
  final bool replacing;
  const _SearchPage({required this.replacing});
  @override
  State<_SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<_SearchPage> {
  final input = TextEditingController();
  Timer? debounce;
  int request = 0, pending = 0;
  String query = '';
  List<Food> local = [], online = [];

  @override
  void initState() {
    super.initState();
    loadBuiltinFoods().then((_) {
      if (mounted) setState(() => _local());
    });
  }

  @override
  void dispose() {
    debounce?.cancel();
    input.dispose();
    super.dispose();
  }

  void _local() {
    if (query.length >= 2) local = [...searchSaved(query), ...searchBuiltin(query)];
  }

  void _changed(String v) {
    debounce?.cancel();
    final q = v.trim();
    final id = ++request;
    setState(() {
      query = q;
      online = [];
      local = [];
      pending = q.length >= 2 ? 2 : 0;
      _local();
    });
    if (q.length < 2) return;
    debounce = Timer(const Duration(milliseconds: 350), () {
      for (final fetch in [fetchUsda, fetchOff]) {
        fetch(q).then((list) {
          if (!mounted || id != request) return;
          setState(() {
            pending--;
            online = [...online, ...list];
          });
        });
      }
    });
  }

  Future<void> _pick(Food f) async {
    if (widget.replacing) {
      saveFoodToCache(f);
      Navigator.pop(context, Pick.of(f));
      return;
    }
    final nav = Navigator.of(context);
    if (await logFood(context, f)) nav.pop();
  }

  void _toggleFav(Food f) {
    for (final e in store.savedFoods) {
      if ('${e['product_name']}'.trim().toLowerCase() == f.key) {
        if (e['_fav'] == true) {
          e.remove('_fav');
        } else {
          e['_fav'] = true;
        }
      }
    }
    store.save();
    buzz();
    setState(_local);
  }

  Widget _row(Food f) {
    final meta = <String>[
      if (f.brand.trim().isNotEmpty) f.brand.split(',').first.trim(),
      if (f.mine) ...[f.servingLabel, 'My food'] else if (f.builtin) ...[f.servingLabel, 'Built-in · estimate'] else if (f.source == 'saved') ...[f.servingLabel, 'Saved'] else 'per 100 g',
      if (foodDataNote(f).isNotEmpty) '⚠ check data',
    ];
    final last = store.lastServ[f.name.toLowerCase().trim()];
    if (last is Map && last['t'] != null && !(last['u'] == 'serving' && last['q'] == 1) && !(last['u'] == 'g' && last['q'] == 100)) meta.add('last: ${last['t']}');
    final n = splitFoodName(f.name);
    return InkWell(
      onTap: () => _pick(f),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(children: [
          foodThumb(f.name, image: f.image),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n.main, style: inter(14.5, w: FontWeight.w600)),
              if (n.extra.isNotEmpty) Text(n.extra, style: inter(12, color: pal.dim)),
              Text(meta.join(' · '), style: inter(11.5, color: pal.faint)),
            ]),
          ),
          if (f.mine && !widget.replacing)
            IconButton(
              icon: Icon(Icons.edit_outlined, size: 19, color: pal.dim),
              onPressed: () async {
                await openMyFoodSheet(context, id: f.myId);
                if (mounted) setState(_local);
              },
            )
          else if (f.source == 'saved' && !f.builtin && !f.mine)
            IconButton(icon: Icon(f.fav ? Icons.star : Icons.star_border, size: 20, color: f.fav ? pal.star : pal.dim), onPressed: () => _toggleFav(f)),
          const SizedBox(width: 4),
          Text('${f.nut.cal.round()} kcal', style: mono(12, color: pal.accent, w: FontWeight.w700)),
        ]),
      ),
    );
  }

  Widget _label(String t) => Padding(padding: const EdgeInsets.fromLTRB(14, 14, 14, 4), child: Text(t.toUpperCase(), style: mono(11, spacing: 2, w: FontWeight.w700)));
  Widget _status(String t) => Padding(padding: const EdgeInsets.all(18), child: Text(t, textAlign: TextAlign.center, style: inter(13, color: pal.dim, height: 1.4)));

  List<Widget> _home() {
    final all = store.savedFoods.map(Food.fromSaved).toList();
    final mine = myFoodList();
    final favs = all.where((f) => f.fav).toList();
    final recents = all.where((f) => !f.fav).take(8).toList();
    final popular = (mine.isEmpty && all.isEmpty) ? popularFoods() : <Food>[];
    return [
      if (!widget.replacing)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: Row(children: [
            Expanded(
                child: OutlinedButton(
                    onPressed: () async {
                      final nav = Navigator.of(context);
                      if (await openQuickAdd(context)) nav.pop();
                    },
                    child: Text('+ Quick add', style: inter(13, color: pal.accent, w: FontWeight.w700)))),
            const SizedBox(width: 10),
            Expanded(
                child: OutlinedButton(
                    onPressed: () async {
                      await openMyFoodSheet(context);
                      if (mounted) setState(() {});
                    },
                    child: Text('+ New food', style: inter(13, color: pal.accent, w: FontWeight.w700)))),
          ]),
        ),
      if (mine.isNotEmpty) ...[_label('My foods'), ...mine.map(_row)],
      if (favs.isNotEmpty) ...[_label('Favorites'), ...favs.map(_row)],
      if (recents.isNotEmpty) ...[_label('Recent'), ...recents.map(_row)],
      if (popular.isNotEmpty) ...[_label('Popular in Malaysia'), ...popular.map(_row)],
      if (mine.isEmpty && all.isEmpty) _status('Foods you log show up here for one-tap logging. Tap the star to pin your favorites, or create your own with New food.'),
    ];
  }

  List<Widget> _results() {
    final rows = [...local, ...online];
    final exact = rows.any((f) => f.key == query.toLowerCase());
    final custom = (exact || widget.replacing)
        ? null
        : Padding(
            padding: const EdgeInsets.all(14),
            child: OutlinedButton(
              onPressed: () async {
                final nav = Navigator.of(context);
                if (await openMealSheet(context, customName: query)) nav.pop();
              },
              child: Text(rows.isEmpty ? 'Add “$query” as a custom food' : 'Not listed? Add “$query” as your own food',
                  textAlign: TextAlign.center, style: inter(13, color: pal.accent, w: FontWeight.w600)),
            ),
          );
    return [
      if (rows.isEmpty && custom != null) custom,
      ...rows.map(_row),
      if (pending > 0) _status(rows.isEmpty ? 'Searching...' : 'Searching more...') else if (rows.isEmpty) _status('No matches — add it as a custom food above, or type it in manually.'),
      if (rows.isNotEmpty && custom != null) custom,
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 8, 4),
            child: Row(children: [
              IconButton(onPressed: () => Navigator.pop(context), icon: Icon(Icons.arrow_back, color: pal.text)),
              Expanded(
                child: TextField(
                  controller: input,
                  autofocus: true,
                  style: inter(15),
                  textInputAction: TextInputAction.search,
                  decoration: fieldDeco('Search a food...').copyWith(
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            icon: Icon(Icons.close, color: pal.dim, size: 18),
                            onPressed: () {
                              input.clear();
                              _changed('');
                            }),
                  ),
                  onChanged: _changed,
                ),
              ),
              if (!widget.replacing)
                IconButton(
                  icon: Icon(Icons.qr_code_scanner, color: pal.accent),
                  onPressed: () async {
                    final nav = Navigator.of(context);
                    if (await openScanner(context, photo: false)) nav.pop();
                  },
                ),
            ]),
          ),
          Expanded(child: ListView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, children: query.length < 2 ? _home() : _results())),
        ]),
      ),
    );
  }
}

int _whole(TextEditingController c) {
  final v = double.tryParse(c.text.trim());
  return (v != null && v.isFinite && v > 0) ? v.round() : 0;
}

/// Log calories without picking a food. Returns true when saved.
Future<bool> openQuickAdd(BuildContext context) async {
  final cal = TextEditingController(), name = TextEditingController(), p = TextEditingController(), c = TextEditingController(), f = TextEditingController();
  final day = AddTarget.dayNow;
  final r = await showSheet<bool>(context, title: 'Quick add', builder: (ctx, _) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Know the calories but not the food? Log it in one step.', style: inter(13, color: pal.dim)),
      const SizedBox(height: 12),
      field(cal, '0', label: 'Calories', number: true, autofocus: true),
      const SizedBox(height: 10),
      field(name, 'Quick add', label: 'Name (optional)'),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: field(p, '0', label: 'Protein g', number: true)),
        const SizedBox(width: 8),
        Expanded(child: field(c, '0', label: 'Carbs g', number: true)),
        const SizedBox(width: 8),
        Expanded(child: field(f, '0', label: 'Fat g', number: true)),
      ]),
      const SizedBox(height: 16),
      PrimaryButton('Add to ${day == todayKey() ? 'today' : formatDateLabel(day)}', onTap: () {
        if (cal.text.trim().isEmpty) return toast('Add the calories first');
        final cat = AddTarget.categoryNow;
        store.meals.add(Meal(
          id: newId('m'),
          name: name.text.trim().isEmpty ? 'Quick add' : name.text.trim(),
          calories: _whole(cal),
          protein: _whole(p),
          carbs: _whole(c),
          fat: _whole(f),
          category: cat,
          loggedAt: stampForDay(day, DateTime.now().millisecondsSinceEpoch),
        ));
        store.setGroupCollapsed(cat, false);
        store.save();
        buzz();
        Navigator.pop(ctx, true);
        toast('Added ${_whole(cal)} kcal');
      }),
    ]);
  });
  return r == true;
}

/// Create or edit a My Food. With a [barcode], saving goes straight on to logging it.
Future<void> openMyFoodSheet(BuildContext context, {String? id, String? barcode, String? prefillName, String? hint}) async {
  Map<String, dynamic>? editing;
  for (final f in store.myFoods) {
    if (f['id'] == id) editing = f;
  }
  String s(String k) => editing?[k] == null || editing![k] == 0 ? '' : '${editing![k]}';
  final name = TextEditingController(text: editing != null ? s('name') : (prefillName ?? '')),
      serving = TextEditingController(text: s('serving')),
      cal = TextEditingController(text: s('calories')),
      p = TextEditingController(text: s('protein')),
      c = TextEditingController(text: s('carbs')),
      f = TextEditingController(text: s('fat'));
  final code = barcode ?? editing?['barcode'] as String?;
  final saved = await showSheet<Map<String, dynamic>>(context, title: editing != null ? 'Edit food' : 'New food', builder: (ctx, _) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (hint != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(hint, style: inter(13, color: pal.dim, height: 1.4))),
      field(name, 'e.g. Mum’s nasi lemak', label: 'Name'),
      const SizedBox(height: 10),
      field(serving, '1 plate', label: 'One serving is'),
      const SizedBox(height: 10),
      field(cal, '0', label: 'Calories per serving', number: true),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: field(p, '0', label: 'Protein g', number: true)),
        const SizedBox(width: 8),
        Expanded(child: field(c, '0', label: 'Carbs g', number: true)),
        const SizedBox(width: 8),
        Expanded(child: field(f, '0', label: 'Fat g', number: true)),
      ]),
      const SizedBox(height: 16),
      PrimaryButton('Save food', onTap: () {
        if (cal.text.trim().isEmpty) return toast('Add the calories first');
        if (name.text.trim().isEmpty) return toast('Give the food a name');
        final food = <String, dynamic>{
          'id': editing?['id'] ?? newId('mf'),
          'name': name.text.trim(),
          'serving': serving.text.trim(),
          'calories': _whole(cal),
          'protein': _whole(p),
          'carbs': _whole(c),
          'fat': _whole(f),
          if (code != null) 'barcode': code,
        };
        final at = store.myFoods.indexWhere((x) => x['id'] == food['id']);
        if (at >= 0) {
          store.myFoods[at] = food;
        } else {
          store.myFoods.insert(0, food);
        }
        store.save();
        buzz();
        Navigator.pop(ctx, food);
      }),
      if (editing != null)
        TextButton(
          onPressed: () async {
            final nav = Navigator.of(ctx);
            if (await confirmSheet(ctx, title: 'Delete this food?', name: '${editing!['name']}', note: 'It’s removed from My Foods. Meals you already logged stay as they are.')) {
              store.myFoods.removeWhere((x) => x['id'] == editing!['id']);
              store.save();
              nav.pop();
            }
          },
          child: Text('Delete this food', style: inter(14, color: pal.danger)),
        ),
    ]);
  });
  if (saved == null) return;
  if (barcode != null && editing == null && context.mounted) {
    toast('Saved — scan it again any time');
    await openMealSheet(context, pick: Pick.of(Food.fromMine(saved)));
  } else {
    toast('Saved to My Foods');
  }
}
