// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Add / edit meal sheet, delete, copy and the "Log again?" sheet.
import 'package:flutter/material.dart';

import 'foods.dart';
import 'store.dart';
import 'ui.dart';

/// Where the next meal goes; set by "Add to <meal>" on the Log tab.
class AddTarget {
  static String? category;
  static String? day; // the Log tab's chosen day (null = today)
  static String get categoryNow => category ?? suggestCategoryForNow();
  static String get dayNow => day ?? todayKey();
}

/// That calendar day at [timeOfDay]'s clock time, never in the future.
int stampForDay(String dayKey, int timeOfDay, [int? keep]) {
  if (keep != null && dateKey(keep) == dayKey) return keep;
  final d = dateOfKey(dayKey);
  final t = DateTime.fromMillisecondsSinceEpoch(timeOfDay);
  final stamp = DateTime(d.year, d.month, d.day, t.hour, t.minute, t.second).millisecondsSinceEpoch;
  final now = DateTime.now().millisecondsSinceEpoch;
  return stamp > now ? now : stamp;
}

/// Returns true when a meal was saved.
Future<bool> openMealSheet(BuildContext context, {Meal? editing, Pick? pick, String? customName}) async {
  final saved = await showSheet<bool>(context, title: editing != null ? 'Edit meal' : 'Add Meal', builder: (ctx, _) {
    return _MealForm(editing: editing, pick: pick, customName: customName);
  });
  if (saved == true) AddTarget.category = null;
  return saved == true;
}

class _MealForm extends StatefulWidget {
  final Meal? editing;
  final Pick? pick;
  final String? customName;
  const _MealForm({this.editing, this.pick, this.customName});
  @override
  State<_MealForm> createState() => _MealFormState();
}

class _MealFormState extends State<_MealForm> {
  final name = TextEditingController(), cal = TextEditingController(), pro = TextEditingController(), carb = TextEditingController(),
      fat = TextEditingController(), sugar = TextEditingController(), sodium = TextEditingController(), qty = TextEditingController();
  late String category, day;
  bool openDay = false, openCat = false, openNut = false, more = false;

  @override
  void initState() {
    super.initState();
    final e = widget.editing, p = widget.pick;
    category = e?.category ?? AddTarget.categoryNow;
    day = e != null ? dateKey(e.loggedAt) : AddTarget.dayNow;
    if (e != null) {
      name.text = e.name;
      _setNumbers(e.calories, e.protein, e.carbs, e.fat, e.sugar, e.sodium);
      more = e.sugar > 0 || e.sodium > 0;
    } else if (p != null) {
      name.text = p.name;
      qty.text = '${tidyNum(p.shownQty)}';
      _fromPick();
      more = p.total.sugar > 0 || p.total.sodium > 0;
    } else {
      name.text = widget.customName ?? '';
    }
    openNut = p == null;
  }

  @override
  void dispose() {
    for (final c in [name, cal, pro, carb, fat, sugar, sodium, qty]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setNumbers(num c, num p, num cb, num f, num s, num so) {
    cal.text = '${tidyNum(c)}';
    pro.text = '${tidyNum(p)}';
    carb.text = '${tidyNum(cb)}';
    fat.text = '${tidyNum(f)}';
    sugar.text = '${tidyNum(s)}';
    sodium.text = '${tidyNum(so)}';
  }

  void _fromPick() {
    final t = widget.pick!.total;
    _setNumbers(t.cal.round(), t.protein.round(), t.carbs.round(), t.fat.round(), t.sugar.round(), t.sodium.round());
  }

  int _n(TextEditingController c) {
    final v = double.tryParse(c.text.trim());
    return (v != null && v.isFinite && v > 0) ? v.round() : 0;
  }

  void _submit() {
    final nm = name.text.trim();
    if (nm.isEmpty || cal.text.trim().isEmpty) {
      toast(nm.isEmpty ? 'Give the meal a name' : 'Add the calories first');
      return;
    }
    final c = _n(cal), p = _n(pro), cb = _n(carb), f = _n(fat);
    if (c > 10000 || p > 1000 || cb > 1000 || f > 1000) {
      toast('Those numbers look too high for one meal. Please check them.');
      return;
    }
    final e = widget.editing;
    String? movedTo;
    if (e != null) {
      final oldKey = dateKey(e.loggedAt);
      e
        ..name = nm
        ..calories = c
        ..protein = p
        ..carbs = cb
        ..fat = f
        ..sugar = _n(sugar)
        ..sodium = _n(sodium)
        ..category = category
        ..loggedAt = stampForDay(day, e.loggedAt, e.loggedAt);
      if (dateKey(e.loggedAt) != oldKey) movedTo = dateKey(e.loggedAt);
    } else {
      widget.pick?.remember();
      final stamp = stampForDay(day, DateTime.now().millisecondsSinceEpoch);
      store.meals.add(Meal(id: newId('m'), name: nm, calories: c, protein: p, carbs: cb, fat: f, sugar: _n(sugar), sodium: _n(sodium), category: category, loggedAt: stamp));
      if (dateKey(stamp) != todayKey()) movedTo = dateKey(stamp);
    }
    store.setGroupCollapsed(category, false);
    store.save();
    buzz();
    Navigator.pop(context, true);
    if (movedTo != null) {
      toast('${e != null ? 'Moved to' : 'Added to'} ${formatDateLabel(movedTo)} — see History');
    } else if (e != null) {
      toast('Changes saved');
    }
  }

  Widget _sumRow(String label, Widget value, bool open, VoidCallback onTap, {String action = 'Change'}) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(color: pal.panel2, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            SizedBox(width: 72, child: Text(label, style: inter(13, color: pal.dim))),
            Expanded(child: value),
            Text(action, style: inter(12, color: pal.accent, w: FontWeight.w600)),
            Icon(open ? Icons.expand_less : Icons.expand_more, color: pal.dim, size: 18),
          ]),
        ),
      );

  Widget _serving(Pick p) {
    final units = p.units;
    void step(int dir) {
      final u = p.unit;
      final v = p.qty + dir * u.step;
      setState(() {
        p.qty = v < 0 ? 0 : (v * 100).round() / 100;
        qty.text = '${tidyNum(p.shownQty)}';
        _fromPick();
      });
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.panel2, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          foodThumb(p.name, image: p.image),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(TextSpan(style: inter(13, color: pal.dim), children: [
              TextSpan(text: '${p.from}: '),
              TextSpan(text: p.name, style: inter(13, w: FontWeight.w700)),
              if (p.brand.isNotEmpty) TextSpan(text: ' (${p.brand})'),
            ])),
          ),
        ]),
        if (units.length > 1) ...[
          const SizedBox(height: 10),
          Text('Serving size', style: inter(12, color: pal.dim)),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final u in units)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Pill(u.label, active: u.id == p.unit.id, onTap: () {
                    setState(() {
                      p.setUnit(u.id);
                      qty.text = '${tidyNum(p.shownQty)}';
                      _fromPick();
                    });
                  }),
                ),
            ]),
          ),
        ],
        if (p.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('⚠ ${p.note}', style: inter(12, color: pal.proteinText, height: 1.4))),
        const SizedBox(height: 10),
        Row(children: [
          Text('Amount', style: inter(12, color: pal.dim)),
          const Spacer(),
          IconButton.filledTonal(onPressed: () => step(-1), icon: const Icon(Icons.remove, size: 18)),
          SizedBox(
            width: 76,
            child: field(qty, '0', number: true, onChanged: (v) {
              setState(() {
                p.qty = (double.tryParse(v) ?? 0).clamp(0, 100000).toDouble();
                _fromPick();
              });
            }),
          ),
          IconButton.filledTonal(onPressed: () => step(1), icon: const Icon(Icons.add, size: 18)),
          SizedBox(width: 66, child: Text(p.equivalent, textAlign: TextAlign.right, style: mono(11))),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pick, e = widget.editing;
    final photo = store.photoBytes(e?.photoId);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (p != null) _serving(p),
      if (photo != null) ...[
        GestureDetector(
          onTap: () => showDialog<void>(context: context, builder: (c) => GestureDetector(onTap: () => Navigator.pop(c), child: InteractiveViewer(child: Image.memory(photo)))),
          child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(photo, height: 160, fit: BoxFit.cover)),
        ),
        Row(children: [
          Expanded(child: Text('Photo stays on this phone', style: inter(12, color: pal.dim))),
          TextButton(
              onPressed: () {
                store.removePhoto(e!.id);
                setState(() {});
                toast('Photo removed');
              },
              child: Text('Remove photo', style: inter(12, color: pal.danger))),
        ]),
      ],
      field(name, 'Meal name', autofocus: p == null && e == null && widget.customName == null),
      _sumRow('Day', Text(formatDateLabel(day), style: inter(14, w: FontWeight.w600)), openDay, () => setState(() => openDay = !openDay)),
      if (openDay)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (i, label) in ['Today', 'Yesterday', '2 days ago'].indexed)
              Pill(label, active: day == dateKeyDaysAgo(i), onTap: () => setState(() {
                    day = dateKeyDaysAgo(i);
                    openDay = false;
                  })),
            Pill('Pick a date', active: false, onTap: () async {
              final d = await showDatePicker(context: context, initialDate: dateOfKey(day), firstDate: DateTime(2020), lastDate: DateTime.now());
              if (d != null && mounted) {
                setState(() {
                  day = keyOf(d);
                  openDay = false;
                });
              }
            }),
          ]),
        ),
      _sumRow('Meal', Text(categoryLabel(category), style: inter(14, w: FontWeight.w600)), openCat, () => setState(() => openCat = !openCat)),
      if (openCat)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in mealCategories)
              Pill(c.label, active: category == c.id, onTap: () => setState(() {
                    category = c.id;
                    openCat = false;
                  })),
          ]),
        ),
      _sumRow(
          'Nutrition',
          Row(children: [
            Text('${_n(cal)} kcal · ', style: inter(14, w: FontWeight.w600)),
            Flexible(child: macroLine(_n(pro), _n(carb), _n(fat))),
          ]),
          openNut,
          () => setState(() => openNut = !openNut),
          action: 'Edit'),
      if (openNut) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: field(cal, '0', label: 'Calories', number: true, onChanged: (_) => setState(() {}))),
          const SizedBox(width: 10),
          Expanded(child: field(pro, '0', label: 'Protein (g)', number: true, onChanged: (_) => setState(() {}))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: field(carb, '0', label: 'Carbs (g)', number: true, onChanged: (_) => setState(() {}))),
          const SizedBox(width: 10),
          Expanded(child: field(fat, '0', label: 'Fat (g)', number: true, onChanged: (_) => setState(() {}))),
        ]),
        const SizedBox(height: 10),
        if (!more)
          TextButton(onPressed: () => setState(() => more = true), child: Text('+ More details (sugar, sodium)', style: inter(13, color: pal.accent)))
        else
          Row(children: [
            Expanded(child: field(sugar, '0', label: 'Sugar (g)', number: true)),
            const SizedBox(width: 10),
            Expanded(child: field(sodium, '0', label: 'Sodium (mg)', number: true)),
          ]),
      ],
      const SizedBox(height: 16),
      PrimaryButton(e != null ? 'Save changes' : '+ Add Meal', onTap: _submit),
      if (e != null)
        TextButton(
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await requestDeleteMeal(context, e)) nav.pop(false);
          },
          child: Text('Delete this meal', style: inter(14, color: pal.danger, w: FontWeight.w600)),
        ),
    ]);
  }
}

void deleteMeal(Meal m) {
  store.meals.removeWhere((x) => x.id == m.id);
  store.save();
  buzz();
  toast('Meal deleted', action: 'Undo', onAction: () {
    store.meals.add(m);
    store.save();
  });
}

Future<bool> requestDeleteMeal(BuildContext context, Meal m) async {
  final ok = await confirmSheet(context,
      title: 'Delete this food?',
      name: m.name,
      detail: 'P${m.protein} · C${m.carbs} · F${m.fat}',
      kcal: '${m.calories}',
      note: 'It will be removed from your log and from the day’s totals.');
  if (ok) deleteMeal(m);
  return ok;
}

void copyMealToToday(Meal m, [String? category]) {
  final copy = m.copy(id: newId('m'), loggedAt: DateTime.now().millisecondsSinceEpoch, category: category);
  store.meals.add(copy);
  store.setGroupCollapsed(copy.category ?? 'other', false);
  store.save();
  buzz();
  toast(category != null ? 'Added to ${categoryLabel(category)}' : 'Copied to today');
}

Future<void> openLogAgain(BuildContext context, Meal m) async {
  var category = suggestCategoryForNow();
  final photo = store.photoBytes(m.photoId);
  final days = DateTime.now().difference(dateOfKey(dateKey(m.loggedAt))).inDays;
  final when = dateKey(m.loggedAt) == todayKey()
      ? 'today'
      : (dateKey(m.loggedAt) == dateKeyDaysAgo(1) ? 'yesterday' : (days < 7 ? '$days days ago' : formatDateLabel(dateKey(m.loggedAt))));
  await showSheet<void>(context, title: 'Log again?', builder: (ctx, set) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        photo != null
            ? ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(photo, width: 56, height: 56, fit: BoxFit.cover))
            : foodThumb(m.name, size: 56),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tidyName(m.name), style: inter(15, w: FontWeight.w700)),
            Text('P${m.protein.round()} · C${m.carbs.round()} · F${m.fat.round()} · last logged $when', style: inter(12, color: pal.dim)),
          ]),
        ),
        Text('${m.calories.round()}', style: osw(24)),
      ]),
      const SizedBox(height: 14),
      Text('Add to today as', style: inter(13, color: pal.dim)),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final c in mealCategories) Pill(c.label, active: category == c.id, onTap: () => set(() => category = c.id)),
      ]),
      const SizedBox(height: 16),
      PrimaryButton('+ Log today · ${m.calories.round()} kcal', onTap: () {
        Navigator.pop(ctx);
        copyMealToToday(m, category);
      }),
      TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: inter(14, color: pal.dim))),
    ]);
  });
}
