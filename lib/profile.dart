// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Profile: who you are, your plan, look and feel, your data, help.
import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'pro.dart';
import 'reminders.dart';
import 'share_cards.dart';
import 'signin.dart';
import 'store.dart';
import 'sync.dart';
import 'ui.dart';

const appVersion = '1.0.0';
const siteUrl = 'https://xavierchua10-dotcom.github.io/SaviorFuel-/';

String _num(num v) => '${tidyNum((v * 10).round() / 10)}';

Future<void> openWeightSheet(BuildContext context) async {
  var imperial = store.appSettings['unit'] == 'imperial';
  final current = store.profile['weightKg'] as num;
  final c = TextEditingController(text: _num(imperial ? kgToLb(current) : current));
  var error = '';
  var saved = false;
  await showSheet<void>(context, title: 'Your weight', builder: (ctx, set) {
    void step(int dir) {
      final cur = double.tryParse(c.text) ?? (imperial ? kgToLb(current) : current.toDouble());
      final v = cur + dir * (imperial ? 0.2 : 0.1);
      set(() {
        c.text = _num(v < 0 ? 0 : v);
        error = '';
      });
    }

    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton.filledTonal(onPressed: () => step(-1), icon: const Icon(Icons.remove)),
        const SizedBox(width: 14),
        SizedBox(
          width: 140,
          child: TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.center,
            style: osw(34),
            decoration: fieldDeco(''),
          ),
        ),
        const SizedBox(width: 14),
        IconButton.filledTonal(onPressed: () => step(1), icon: const Icon(Icons.add)),
      ]),
      const SizedBox(height: 10),
      Seg(
          options: const {'metric': 'KG', 'imperial': 'LB'},
          value: imperial ? 'imperial' : 'metric',
          onChanged: (v) {
            final next = v == 'imperial';
            if (next == imperial) return;
            final cur = double.tryParse(c.text);
            set(() {
              if (cur != null) c.text = _num(next ? kgToLb(cur) : lbToKg(cur));
              imperial = next;
            });
          }),
      if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error, style: inter(13, color: pal.danger))),
      const SizedBox(height: 8),
      Text('Your daily goals only change when you say so.', style: inter(12, color: pal.dim)),
      const SizedBox(height: 14),
      PrimaryButton('Save weight', onTap: () {
        final n = double.tryParse(c.text.replaceAll(',', '.'));
        final kg = n == null ? null : (imperial ? lbToKg(n) : n);
        if (kg == null || kg < weightLimits[0] || kg > weightLimits[1]) {
          set(() => error = 'Weight should be between ${imperial ? '${kgToLb(weightLimits[0]).ceil()} and ${kgToLb(weightLimits[1]).floor()} lb' : '${weightLimits[0]} and ${weightLimits[1]} kg'}.');
          return;
        }
        final prev = store.profile['weightKg'] as num;
        final assumed = store.appSettings['weightAssumed'] == true;
        store.profile['weightKg'] = tidyNum((kg * 10).round() / 10);
        store.appSettings['unit'] = imperial ? 'imperial' : 'metric';
        if (store.goalsWeightKg == null && store.lastPlanTdee != null) store.goalsWeightKg = prev;
        store.recordWeight(store.profile['weightKg'] as num);
        store.save();
        saved = true;
        Navigator.pop(ctx);
        toast('Weight saved');
        _wasAssumed = assumed;
      }),
    ]);
  });
  if (saved && context.mounted) await _maybeOfferGoals(context);
}

bool _wasAssumed = false;

void _applyPlan(Plan plan) {
  final prevGoals = Map<String, num>.of(store.goals);
  final prevTdee = store.lastPlanTdee, prevBase = store.goalsWeightKg;
  store.goals = {...store.goals, 'calories': plan.calories, 'protein': plan.protein, 'carbs': plan.carbs, 'fat': plan.fat};
  store.lastPlanTdee = plan.tdee;
  store.goalsWeightKg = store.profile['weightKg'] as num;
  store.save();
  toast('Daily goals set: ${plan.calories} kcal', action: 'Undo', onAction: () {
    store.goals = prevGoals;
    store.lastPlanTdee = prevTdee;
    store.goalsWeightKg = prevBase;
    store.save();
  });
}

/// After a weight change of 2 kg or more, offer to match the goals to it.
Future<void> _maybeOfferGoals(BuildContext context) async {
  final base = store.goalsWeightKg;
  if (base == null) return;
  final now = store.profile['weightKg'] as num;
  if ((now - base).abs() < 2) return;
  final plan = computePlan(store.profile);
  final g = store.goals;
  if ((plan.calories - g['calories']!).abs() < 30 && (plan.protein - g['protein']!).abs() < 5) return;
  final imperial = store.appSettings['unit'] == 'imperial';
  String mass(num kg) => imperial ? '${_num(kgToLb(kg))} lb' : '${_num(kg)} kg';
  var answered = false;
  await showSheet<void>(context, title: 'Update your goals?', builder: (ctx, _) {
    Widget row(String l, num a, num b, String unit) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(l, style: inter(14))),
            Text('${commas(a)}$unit', style: inter(13, color: pal.faint).copyWith(decoration: TextDecoration.lineThrough)),
            const SizedBox(width: 12),
            Text('${commas(b)}$unit', style: osw(17, color: pal.accent)),
          ]),
        );
    return Column(children: [
      Text(
          _wasAssumed
              ? 'Your goals were based on a typical ${mass(base)} because setup was skipped. Want your targets to match ${mass(now)}?'
              : 'You’re ${now < base ? 'down' : 'up'} ${mass((now - base).abs())} since you set your goals. Want your targets to match ${mass(now)}?',
          style: inter(13.5, color: pal.dim, height: 1.4)),
      const SizedBox(height: 12),
      row('Calories', g['calories']!, plan.calories, ''),
      row('Protein', g['protein']!, plan.protein, ' g'),
      row('Carbs', g['carbs']!, plan.carbs, ' g'),
      row('Fat', g['fat']!, plan.fat, ' g'),
      const SizedBox(height: 14),
      PrimaryButton('Update my goals', onTap: () {
        answered = true;
        Navigator.pop(ctx);
        _applyPlan(plan);
      }),
      TextButton(
          onPressed: () {
            answered = true;
            Navigator.pop(ctx);
            store.goalsWeightKg = now;
            store.save();
          },
          child: Text('Keep my current goals', style: inter(14, color: pal.dim))),
    ]);
  });
  if (!answered) debugPrint('SaviorFuel: goals prompt dismissed');
}

Future<void> _editName(BuildContext context) async {
  final c = TextEditingController(text: '${store.appSettings['name'] ?? ''}');
  await showSheet<void>(context, title: 'Your name', builder: (ctx, _) {
    void save() {
      store.appSettings['name'] = c.text.trim();
      store.save();
      Navigator.pop(ctx);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Shown on your profile and share card.', style: inter(13, color: pal.dim)),
      const SizedBox(height: 10),
      field(c, 'Your name', autofocus: true, maxLength: 24),
      const SizedBox(height: 14),
      PrimaryButton('Save', onTap: save),
    ]);
  });
}

/// A number setting that saves as you type.
class _NumberRow extends StatefulWidget {
  final String label;
  final num value;
  final ValueChanged<num> onChanged;
  const _NumberRow(this.label, this.value, this.onChanged, {super.key});
  @override
  State<_NumberRow> createState() => _NumberRowState();
}

class _NumberRowState extends State<_NumberRow> {
  late final TextEditingController c = TextEditingController(text: _num(widget.value));
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (!focus.hasFocus) c.text = _num(widget.value);
    });
  }

  @override
  void didUpdateWidget(_NumberRow old) {
    super.didUpdateWidget(old);
    if (!focus.hasFocus && old.value != widget.value) c.text = _num(widget.value);
  }

  @override
  void dispose() {
    c.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(widget.label, style: inter(14))),
          SizedBox(
            width: 108,
            child: TextField(
              controller: c,
              focusNode: focus,
              textAlign: TextAlign.right,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: inter(15, w: FontWeight.w600),
              decoration: fieldDeco(''),
              onChanged: (v) {
                final n = num.tryParse(v);
                if (n != null) widget.onChanged(n);
              },
              onTapOutside: (_) => focus.unfocus(),
            ),
          ),
        ]),
      );
}

/// Minus, value, plus. Hold a button to keep stepping.
class _Stepper extends StatefulWidget {
  final String value, unit, label;
  final ValueChanged<int> onStep;
  final VoidCallback? onValueTap;
  const _Stepper(this.value, this.unit, this.label, this.onStep, {this.onValueTap});
  @override
  State<_Stepper> createState() => _StepperState();
}

class _StepperState extends State<_Stepper> {
  Timer? _t;

  void _start(int d) {
    widget.onStep(d);
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 450), () {
      _t = Timer.periodic(const Duration(milliseconds: 90), (_) => widget.onStep(d));
    });
  }

  void _stop() {
    _t?.cancel();
    _t = null;
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Widget _btn(int d, IconData icon, String label) => Semantics(
        button: true,
        label: label,
        onTap: () => widget.onStep(d),
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _start(d),
            onTapUp: (_) => _stop(),
            onTapCancel: _stop,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: pal.panel2, shape: BoxShape.circle),
              child: Icon(icon, size: 22, color: pal.accent),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        _btn(-1, Icons.remove, '${widget.label} down'),
        GestureDetector(
          onTap: widget.onValueTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            constraints: const BoxConstraints(minWidth: 82),
            alignment: Alignment.center,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: widget.value, style: osw(24)),
              if (widget.unit.isNotEmpty) TextSpan(text: ' ${widget.unit}', style: inter(12, w: FontWeight.w600, color: pal.dim)),
            ])),
          ),
        ),
        _btn(1, Icons.add, '${widget.label} up'),
      ]);
}

class ProfileTab extends StatefulWidget {
  /// Null for the tab itself; otherwise the settings page to show.
  final String? section;
  const ProfileTab({super.key, this.section});
  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  bool backupsOpen = false, dangerOpen = false;
  List<Map<String, dynamic>> backups = [];

  @override
  void initState() {
    super.initState();
    _loadBackups();
  }

  Future<void> _loadBackups() async {
    final b = await store.readBackups();
    if (mounted) setState(() => backups = b);
  }

  Widget _row(String label, String sub, {String? action, VoidCallback? onTap}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: inter(14, w: FontWeight.w600)),
              if (sub.isNotEmpty) Text(sub, style: inter(12, color: pal.dim)),
            ]),
          ),
          if (action != null) OutlinedButton(onPressed: onTap, child: Text(action, style: inter(13, color: pal.accent, w: FontWeight.w700))),
        ]),
      );

  void _set(String key, dynamic value) {
    store.appSettings[key] = value;
    store.save();
  }

  // ---- My plan: result on top, inputs below, the Set button pinned at the bottom.

  static const _protein = Color(0xFFF2C230), _carbs = Color(0xFF5AA9F0), _fat = Color(0xFFF0705A);

  Widget _planHero(Plan plan) {
    final onGreen = pal.light;
    final fg = onGreen ? pal.onAccent : pal.text;
    final cP = onGreen ? _protein : pal.protein, cC = onGreen ? _carbs : pal.carbs, cF = onGreen ? _fat : pal.fat;
    final kP = plan.protein * 4, kC = plan.carbs * 4, kF = plan.fat * 9;
    int flex(num v) => v <= 0 ? 1 : (v * 1000).round();
    final total = (kP + kC + kF) == 0 ? 1 : (kP + kC + kF);
    Widget seg(Color c, num v) => Expanded(flex: flex(v / total), child: Container(height: 8, color: c));
    Widget key(Color c, String t, int g) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text('$t ${g}g', style: inter(13, w: FontWeight.w600, color: fg)),
        ]);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: onGreen ? pal.accent : pal.panel,
        borderRadius: BorderRadius.circular(22),
        border: onGreen ? null : Border.all(color: pal.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(commas(plan.calories), style: osw(46, color: onGreen ? fg : pal.accent)),
          const SizedBox(width: 6),
          Text('kcal', style: inter(15, w: FontWeight.w600, color: fg)),
          const Spacer(),
          Text('Maintenance ${commas(plan.tdee)}', style: inter(13, w: FontWeight.w600, color: fg)),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Row(children: [seg(cP, kP), const SizedBox(width: 2), seg(cC, kC), const SizedBox(width: 2), seg(cF, kF)]),
        ),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          key(cP, 'Protein', plan.protein),
          key(cC, 'Carbs', plan.carbs),
          key(cF, 'Fat', plan.fat),
        ]),
      ]),
    );
  }

  Widget _choice(String label, String sub, bool on, VoidCallback onTap, {bool center = true}) => Material(
        color: on ? pal.panel2 : pal.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: on ? pal.accent : pal.line, width: 2)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 62),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            alignment: center ? Alignment.center : Alignment.centerLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
              children: [
                Text(label, textAlign: center ? TextAlign.center : TextAlign.start, style: inter(14, w: FontWeight.w600)),
                Text(sub, textAlign: center ? TextAlign.center : TextAlign.start, style: inter(12, color: pal.dim)),
              ],
            ),
          ),
        ),
      );

  Widget _group(String label, Widget child) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(label, style: inter(13, w: FontWeight.w600, color: pal.dim))),
        child,
      ]);

  Widget _planPage() {
    final p = store.profile;
    final imperial = store.appSettings['unit'] == 'imperial';
    final plan = computePlan(p);
    final g = store.goals;
    final matches = g['calories'] == plan.calories && g['protein'] == plan.protein && g['carbs'] == plan.carbs && g['fat'] == plan.fat;
    final name = '${store.appSettings['name'] ?? ''}'.trim();

    void profile(String k, dynamic v) {
      p[k] = v;
      store.save();
    }

    String pct(double v) => v == 0 ? 'Same as now' : '${v > 0 ? '+' : '\u2212'}${(v.abs() * 100).round()}%';
    final cm = (p['heightCm'] as num).toDouble(), kg = (p['weightKg'] as num).toDouble();
    final inches = cmToIn(cm).round();
    final heightText = imperial ? '${inches ~/ 12}\u2032${inches % 12}\u2033' : '${cm.round()}';
    final weightText = _num(imperial ? kgToLb(kg) : kg);

    Widget row(String label, Widget control, {bool last = false}) => Container(
          constraints: const BoxConstraints(minHeight: 60),
          decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: pal.panel2))),
          child: Row(children: [Expanded(child: Text(label, style: inter(15, w: FontWeight.w600))), control]),
        );

    final goalCards = _group(
        'Goal',
        Row(children: [
          for (var i = 0; i < goalOptions.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _choice(goalOptions[i].label, pct(goalOptions[i].pct), p['goal'] == goalOptions[i].id, () => profile('goal', goalOptions[i].id))),
          ],
        ]));

    Widget actCard(ActivityLevel a) {
      final parts = a.label.split(' \u00b7 ');
      return _choice(parts.first, parts.length > 1 ? parts[1] : '', p['activityLevel'] == a.id, () => profile('activityLevel', a.id), center: false);
    }

    final acts = activityLevels;
    final activity = _group(
        'How active are you?',
        Column(children: [
          for (var i = 0; i + 1 < 4; i += 2) ...[
            Row(children: [Expanded(child: actCard(acts[i])), const SizedBox(width: 8), Expanded(child: actCard(acts[i + 1]))]),
            const SizedBox(height: 8),
          ],
          if (acts.length > 4) SizedBox(width: double.infinity, child: actCard(acts[4])),
        ]));

    final details = AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(children: [
        row('Sex', Seg(options: const {'male': 'MALE', 'female': 'FEMALE'}, value: '${p['sex']}', onChanged: (v) => profile('sex', v))),
        row(
            'Age',
            _Stepper('${p['age']}', 'yrs', 'Age', (d) {
              final v = (p['age'] as num).round() + d;
              if (v >= ageLimits[0] && v <= ageLimits[1]) profile('age', v);
            })),
        row(
            'Height',
            _Stepper(heightText, imperial ? '' : 'cm', 'Height', (d) {
              final next = imperial ? inToCm(inches + d) : cm + d;
              if (next >= heightLimits[0] && next <= heightLimits[1]) profile('heightCm', next.round());
            })),
        row(
            'Bodyweight',
            _Stepper(weightText, imperial ? 'lb' : 'kg', 'Weight', (d) {
              final next = imperial ? lbToKg(kgToLb(kg).round() + d) : kg + d * 0.5;
              if (next >= weightLimits[0] && next <= weightLimits[1]) {
                p['weightKg'] = tidyNum((next * 10).round() / 10);
                store.recordWeight(p['weightKg'] as num);
                store.save();
              }
            }, onValueTap: () => openWeightSheet(context))),
        row('Units', Seg(options: const {'metric': 'METRIC', 'imperial': 'IMPERIAL'}, value: imperial ? 'imperial' : 'metric', onChanged: (v) => _set('unit', v)), last: true),
      ]),
    );

    Widget goalRow(String label, String k) => _NumberRow(label, store.goals[k]!, (v) {
          if (v < (k == 'calories' ? 1 : 0)) return;
          store.goals[k] = tidyNum(v > 20000 ? 20000 : v);
          store.save();
        }, key: ValueKey('goal_$k'));

    final pcts = store.mealSplitPcts();
    final sum = pcts.values.fold<int>(0, (a, b) => a + b);

    return Scaffold(
      backgroundColor: pal.bg,
      appBar: AppBar(
        backgroundColor: pal.bg,
        foregroundColor: pal.text,
        title: Text('My plan', style: osw(26)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Material(
              color: pal.panel,
              shape: StadiumBorder(side: BorderSide(color: pal.line)),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => _editName(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(name.isEmpty ? 'Add name' : name, style: inter(14, w: FontWeight.w600)),
                    const SizedBox(width: 6),
                    Icon(Icons.edit_outlined, size: 14, color: pal.accent),
                  ]),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 2, 16, 12), child: _planHero(plan)),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 18), children: [
            goalCards,
            const SizedBox(height: 14),
            activity,
            const SizedBox(height: 14),
            details,
            const SizedBox(height: 14),
            AppCard(
              margin: EdgeInsets.zero,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                sectionLabel('Daily goals'),
                Text('Set from your plan above. You can still change any number.', style: inter(12, color: pal.dim)),
                const SizedBox(height: 6),
                goalRow('Calories (kcal)', 'calories'),
                goalRow('Protein (g)', 'protein'),
                goalRow('Carbs (g)', 'carbs'),
                goalRow('Fat (g)', 'fat'),
                goalRow('Sugar (g)', 'sugar'),
                goalRow('Sodium (mg)', 'sodium'),
                goalRow('Water (ml)', 'water'),
              ]),
            ),
            const SizedBox(height: 14),
            AppCard(
              margin: EdgeInsets.zero,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                sectionLabel('Meal split'),
                Text('How your daily goals are shared across meals.', style: inter(12, color: pal.dim)),
                for (final c in mealCategories)
                  () {
                    final t = store.mealTarget(c.id);
                    void step(int d) => _set('mealSplit', {...pcts, c.id: (pcts[c.id]! + d).clamp(0, 100)});
                    return Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c.label, style: inter(14, w: FontWeight.w600)),
                          Text('${t.cal} kcal \u00b7 P${t.p} C${t.c} F${t.f}', style: mono(10.5)),
                        ]),
                      ),
                      IconButton(onPressed: pcts[c.id]! <= 0 ? null : () => step(-5), icon: const Icon(Icons.remove, size: 18)),
                      SizedBox(width: 40, child: Text('${pcts[c.id]}%', textAlign: TextAlign.center, style: osw(15))),
                      IconButton(onPressed: pcts[c.id]! >= 100 ? null : () => step(5), icon: const Icon(Icons.add, size: 18)),
                    ]);
                  }(),
                Row(children: [
                  Text('Total', style: inter(13)),
                  const Spacer(),
                  Text(sum == 100 ? '100% \u2713' : '$sum% \u2014 should be 100%', style: inter(13, color: sum == 100 ? pal.accent : pal.danger, w: FontWeight.w700)),
                ]),
                TextButton(
                    onPressed: () {
                      store.appSettings.remove('mealSplit');
                      store.save();
                    },
                    child: Text('Reset to default', style: inter(13, color: pal.dim))),
              ]),
            ),
          ]),
        ),
        Container(
          color: pal.bg,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 14),
            child: PrimaryButton(matches ? 'Goals set' : 'Set my daily goals', icon: matches ? Icons.check_rounded : null, onTap: () {
              FocusScope.of(context).unfocus();
              _applyPlan(plan);
            }),
          ),
        ),
      ]),
    );
  }

  List<Widget> _look() {
    final s = store.appSettings;
    final light = s['appTheme'] != 'dark';
    return [
      Row(children: [
        Expanded(child: Pill('Dark', active: !light, onTap: () => _set('appTheme', 'dark'))),
        const SizedBox(width: 8),
        Expanded(child: Pill('Light', active: light, onTap: () => _set('appTheme', 'light'))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Text(light ? 'Light style' : 'Dark style', style: inter(14, w: FontWeight.w600))),
        light
            ? Seg(
                options: const {'warm': 'Warm', 'clean': 'Clean', 'mint': 'Mint'},
                value: s['appLight'] == 'clean' || s['appLight'] == 'warm' ? '${s['appLight']}' : 'mint',
                onChanged: (v) => _set('appLight', v))
            : Seg(options: const {'classic': 'Classic', 'glow': 'Glow'}, value: s['appDark'] == 'glow' ? 'glow' : 'classic', onChanged: (v) => _set('appDark', v)),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Haptic feedback', style: inter(14, w: FontWeight.w600)),
            Text('Short vibration when you log a meal', style: inter(12, color: pal.dim)),
          ]),
        ),
        Seg(options: const {'on': 'ON', 'off': 'OFF'}, value: s['haptic'] == false ? 'off' : 'on', onChanged: (v) => _set('haptic', v == 'on')),
      ]),
    ];
  }

  // ---- Meal reminders: a switch and a time for breakfast, lunch and dinner.

  Widget _remindRow(ReminderMeal m) {
    final on = reminderOn(m.id);
    final min = reminderMinutes(m);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text(m.label, style: inter(15, w: FontWeight.w600))),
          Switch(
            value: on,
            onChanged: (v) async {
              if (v && !await askNotificationPermission()) {
                toast('Allow notifications for SaviorFuel in Android settings');
                return;
              }
              setReminder(m.id, on: v);
            },
          ),
        ]),
        if (on)
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            IconButton(
              tooltip: 'Earlier by 30 minutes',
              onPressed: min > m.lo ? () => setReminder(m.id, min: min - 30) : null,
              icon: const Icon(Icons.remove),
            ),
            Text(fmtMinutes(min), style: osw(24)),
            IconButton(
              tooltip: 'Later by 30 minutes',
              onPressed: min < m.hi ? () => setReminder(m.id, min: min + 30) : null,
              icon: const Icon(Icons.add),
            ),
          ]),
      ]),
    );
  }

  List<Widget> _remind() {
    final anyOn = reminderMeals.any((m) => reminderOn(m.id));
    return [
      Text('A nudge at meal time to log your food. Skipped if you already logged that meal.', style: inter(12, color: pal.dim)),
      const SizedBox(height: 10),
      SoftCard(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('All meals', style: osw(18)),
              Text('Breakfast, lunch and dinner', style: inter(12.5, color: pal.dim)),
            ]),
          ),
          Switch(
            value: anyOn,
            onChanged: (v) async {
              if (v && !await askNotificationPermission()) {
                toast('Allow notifications for SaviorFuel in Android settings');
                return;
              }
              for (final m in reminderMeals) {
                setReminder(m.id, on: v);
              }
            },
          ),
        ]),
      ),
      const SizedBox(height: 4),
      for (final m in reminderMeals) _remindRow(m),
    ];
  }

  /// Pro: every meal as one spreadsheet row.
  Future<void> _exportCsv() async {
    if (!proPlan.isPro) {
      await openProPage(context);
      return;
    }
    try {
      String n(num v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
      // quotes doubled, and a leading = + - @ made harmless so a spreadsheet never runs a food name as a formula
      String q(String t) => '"${(RegExp(r'^[=+\-@]').hasMatch(t) ? "'$t" : t).replaceAll('"', '""')}"';
      final out = StringBuffer('date,time,meal,food,calories,protein_g,carbs_g,fat_g,fiber_g,sugar_g,sodium_mg\n');
      for (final m in [...store.meals]..sort((a, b) => a.loggedAt - b.loggedAt)) {
        out.writeln([dateKey(m.loggedAt), formatTime(m.loggedAt), q(categoryLabel(m.category)), q(m.name), n(m.calories), n(m.protein), n(m.carbs), n(m.fat), n(m.fiber), n(m.sugar), n(m.sodium)].join(','));
      }
      await SharePlus.instance.share(ShareParams(files: [XFile.fromData(utf8.encode(out.toString()), mimeType: 'text/csv')], fileNameOverrides: ['saviorfuel-log-${todayKey()}.csv']));
    } catch (e) {
      debugPrint('SaviorFuel csv: $e');
      toast('Could not export the CSV');
    }
  }

  Future<void> _export() async {
    try {
      final bytes = utf8.encode(store.exportJson());
      await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'application/json')], fileNameOverrides: ['saviorfuel-backup-${todayKey()}.json']));
    } catch (e) {
      debugPrint('SaviorFuel export: $e');
      toast('Could not export the backup');
    }
  }

  Future<void> _import() async {
    try {
      final file = await openFile();
      if (file == null || !mounted) return;
      final data = Store.parseBackup(utf8.decode(await file.readAsBytes()));
      if (!mounted) return;
      final ok = await confirmSheet(context,
          title: 'Replace everything?',
          note: 'Everything on this phone is replaced with this backup. A safety copy of what you have now is kept first.',
          confirmLabel: 'Replace',
          soft: true);
      if (!ok) return;
      await store.importBackup(data);
      await _loadBackups();
      toast('Backup restored');
    } catch (e) {
      debugPrint('SaviorFuel import: $e');
      toast('That file doesn\'t look like a valid SaviorFuel backup.');
    }
  }

  String _when(int ts) => '${formatDateLabel(dateKey(ts))} ${formatTime(ts)}';

  List<Widget> _data() => [
        _row('Export backup', 'Save a JSON file of your log', action: 'Export', onTap: _export),
        _row('Export CSV', 'A spreadsheet of your log (Pro)', action: 'Export', onTap: _exportCsv),
        _row('Import backup', 'Restore from a JSON file, also from the web app', action: 'Import', onTap: _import),
        _row('Safety copies', backups.isEmpty ? 'None yet — one is saved each day' : '${backups.length} saved on this phone · latest ${_when(backups.first['ts'] as int)}',
            action: backups.isEmpty ? null : (backupsOpen ? 'Hide' : 'View'), onTap: () => setState(() => backupsOpen = !backupsOpen)),
        if (backupsOpen)
          for (final b in backups)
            _row(_when(b['ts'] as int), '${(b['meals'] as List? ?? []).length} meals · ${b['reason'] == 'daily' ? 'daily copy' : b['reason']}', action: 'Restore', onTap: () async {
              if (!await confirmSheet(context, title: 'Add back missing meals?', note: 'Anything in this copy that is missing now is added back. Nothing is deleted.', confirmLabel: 'Restore', soft: true)) {
                return;
              }
              final n = await store.restoreCopy(b);
              await _loadBackups();
              toast(n == 0 ? 'Nothing was missing' : 'Added back $n meal${n == 1 ? '' : 's'}');
            }),
      ];

  Future<void> _link(String url) async {
    if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) toast('Could not open the link');
  }

  List<Widget> _about() => [
        _row('Food data', 'USDA FoodData Central · Open Food Facts (photos CC BY-SA) · ${store.savedFoods.length} foods saved for offline search'),
        _row('About SaviorFuel', '© 2026 Xavier Chua (Savior). All rights reserved. The app\'s code and design may not be copied or reused.'),
        _row('Share SaviorFuel', 'Send the app to a friend', action: 'Share', onTap: () => SharePlus.instance.share(ShareParams(text: 'SaviorFuel — a simple food and macro tracker. $siteUrl'))),
        _row('Privacy policy', 'What\'s stored, and what leaves your device', action: 'Read', onTap: () => _link('${siteUrl}privacy.html')),
        _row('Instagram', '@im.savior_', action: 'Open', onTap: () => _link('https://instagram.com/im.savior_')),
      ];

  String _lookName() {
    final s = store.appSettings;
    if (s['appTheme'] == 'dark') return s['appDark'] == 'glow' ? 'Dark glow' : 'Dark';
    return s['appLight'] == 'warm' ? 'Warm light' : (s['appLight'] == 'clean' ? 'Clean light' : 'Light green');
  }

  static const _titles = {'plan': 'My plan', 'look': 'Look', 'data': 'Your data', 'help': 'Help', 'remind': 'Meal reminders'};

  Widget _page(String section) {
    if (section == 'plan') return _planPage();
    final body = switch (section) {
      'look' => _look(),
      'remind' => _remind(),
      'data' => [
          ..._data(),
          const SizedBox(height: 16),
          InkWell(
            onTap: () => setState(() => dangerOpen = !dangerOpen),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Text('DANGER ZONE', style: mono(11, spacing: 2, color: pal.danger, w: FontWeight.w700)),
                const Spacer(),
                Icon(dangerOpen ? Icons.expand_less : Icons.expand_more, size: 18, color: pal.danger),
              ]),
            ),
          ),
          if (dangerOpen) _eraseButton(),
        ],
      _ => [
          _row('Share my profile', 'A card with your streak and stats', action: 'Share', onTap: shareProfile),
          ..._about(),
          const SizedBox(height: 10),
          Center(child: Text('SaviorFuel v$appVersion', style: mono(11, color: pal.faint))),
        ],
    };
    return Scaffold(
      appBar: AppBar(backgroundColor: pal.bg, foregroundColor: pal.text, title: Text(_titles[section]!, style: osw(22))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body)),
      ]),
    );
  }

  Widget _eraseButton() => OutlinedButton(
        style: OutlinedButton.styleFrom(side: BorderSide(color: pal.danger), padding: const EdgeInsets.symmetric(vertical: 14)),
        onPressed: () async {
          final ok = await confirmSheet(context,
              title: 'Erase everything?',
              note: cloud.signedIn
                  ? 'All logged meals are removed and your goals reset. Because you’re signed in, this also erases your online backup. This can’t be undone.'
                  : 'All logged meals are removed and your goals reset. This can’t be undone.',
              confirmLabel: 'Erase everything');
          if (!ok) return;
          await store.makeSafetyCopy('before erase');
          store.eraseAll();
          await _loadBackups();
        },
        child: Text('Erase all data', style: inter(14, color: pal.danger, w: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    final section = widget.section;
    if (section != null) return ListenableBuilder(listenable: store, builder: (context, _) => _page(section));

    final goal = store.goals['calories']!;
    final rows = [
      ('plan', 'My plan', '${commas(goal)} kcal a day', Icons.flag_outlined),
      ('look', 'Look', _lookName(), Icons.palette_outlined),
      ('data', 'Your data', 'Export and import', Icons.folder_outlined),
      ('help', 'Help', 'Sources and privacy', Icons.help_outline),
    ];
    final name = '${store.appSettings['name'] ?? ''}'.trim();
    final streak = store.streak(store.dayStats());

    Widget tile(int i) => Expanded(
          child: SoftCard(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.all(16),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ProfileTab(section: rows[i].$1))),
            child: SizedBox(
              height: 100,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: pal.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
                  child: Icon(rows[i].$4, color: pal.accent, size: 24),
                ),
                const Spacer(),
                Text(rows[i].$2, style: osw(17)),
                Text(rows[i].$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(12, color: pal.dim)),
              ]),
            ),
          ),
        );

    return ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: [
      Text('Profile', style: osw(34, height: 1.1)),
      const SizedBox(height: 12),
      SoftCard(
        padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
        onTap: () => _editName(context),
        child: Row(children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: pal.accent, borderRadius: BorderRadius.circular(18)),
            child: Text(name.isEmpty ? 'S' : name.substring(0, 1).toUpperCase(), style: osw(26, color: pal.onAccent)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name.isEmpty ? 'Add your name' : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: osw(22)),
              Text('${commas(goal)} kcal goal${streak.current > 0 ? ' · ${streak.current}-day streak' : ''}', style: inter(13, color: pal.dim)),
            ]),
          ),
          IconButton(
            tooltip: 'Share my profile',
            onPressed: shareProfile,
            style: IconButton.styleFrom(backgroundColor: pal.accent.withValues(alpha: 0.14), foregroundColor: pal.accent, fixedSize: const Size(44, 44)),
            icon: const Icon(Icons.ios_share, size: 20),
          ),
        ]),
      ),
      ListenableBuilder(
        listenable: cloud,
        builder: (context, _) => SoftCard(
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
          onTap: () => cloud.signedIn ? openAccount(context) : openSignIn(context),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(cloud.signedIn ? (cloud.user!.email ?? cloud.user!.displayName ?? 'Signed in') : 'Back up your log', style: osw(18)),
                Text(cloud.signedIn ? cloud.statusText : 'Sign in to use it on any phone', style: inter(13, color: pal.dim)),
              ]),
            ),
            const SizedBox(width: 8),
            cloud.signedIn
                ? Icon(Icons.chevron_right, color: pal.dim)
                : FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: pal.accent, foregroundColor: pal.onAccent, minimumSize: const Size(0, 44)),
                    onPressed: () => openSignIn(context),
                    child: Text('Sign in', style: inter(14, w: FontWeight.w700, color: pal.onAccent)),
                  ),
          ]),
        ),
      ),
      ListenableBuilder(
        listenable: proPlan,
        builder: (context, _) => SoftCard(
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
          onTap: () => openProPage(context),
          child: Row(children: [
            Icon(Icons.auto_awesome, color: pal.accent, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('SaviorFuel Pro', style: osw(18)),
                Text(proPlan.isDev ? 'Developer · Pro forever' : (proPlan.isPro ? 'You are Pro' : 'More scans and Savior chat'), style: inter(13, color: pal.dim)),
              ]),
            ),
            Icon(Icons.chevron_right, color: pal.dim),
          ]),
        ),
      ),
      SoftCard(
        padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ProfileTab(section: 'remind'))),
        child: Row(children: [
          Icon(Icons.notifications_outlined, color: pal.accent, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Meal reminders', style: osw(18)),
              Text(reminderSummary(), style: inter(13, color: pal.dim)),
            ]),
          ),
          Icon(Icons.chevron_right, color: pal.dim),
        ]),
      ),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [tile(0), const SizedBox(width: 12), tile(1)]),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [tile(2), const SizedBox(width: 12), tile(3)]),
      const SizedBox(height: 20),
      Center(child: Text('SaviorFuel · © 2026 Xavier Chua (Savior)', style: inter(11, color: pal.faint))),
    ]);
  }
}
