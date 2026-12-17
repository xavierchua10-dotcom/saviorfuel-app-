// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Profile: who you are, your plan, look and feel, your data, help.
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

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

class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});
  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  String open = '';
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

  Widget _card(String id, IconData icon, String title, String sub, List<Widget> Function() body) {
    final isOpen = open == id;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(children: [
        InkWell(
          onTap: () {
            setState(() => open = isOpen ? '' : id);
            if (id == 'data') _loadBackups();
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Icon(icon, color: pal.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: osw(17)),
                  Text(sub, style: inter(12, color: pal.dim)),
                ]),
              ),
              Icon(isOpen ? Icons.expand_less : Icons.expand_more, color: pal.dim),
            ]),
          ),
        ),
        if (isOpen) Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body())),
      ]),
    );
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

  List<Widget> _plan() {
    final p = store.profile;
    final imperial = store.appSettings['unit'] == 'imperial';
    void profile(String k, dynamic v) {
      p[k] = v;
      store.save();
    }

    Widget pick(String label, String value, Map<String, String> options, ValueChanged<String> onPick) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(label, style: inter(14))),
            PopupMenuButton<String>(
              color: pal.panel3,
              onSelected: onPick,
              itemBuilder: (_) => [for (final e in options.entries) PopupMenuItem(value: e.key, child: Text(e.value, style: inter(14)))],
              child: Container(
                constraints: const BoxConstraints(maxWidth: 210),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: pal.panel2, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.line)),
                child: Text('${options[value] ?? options.values.first} ▾', overflow: TextOverflow.ellipsis, style: inter(13, w: FontWeight.w600)),
              ),
            ),
          ]),
        );

    final pcts = store.mealSplitPcts();
    final sum = pcts.values.fold<int>(0, (a, b) => a + b);
    final heightShown = imperial ? cmToIn(p['heightCm'] as num).round() : p['heightCm'] as num;
    final weightShown = imperial ? (kgToLb(p['weightKg'] as num) * 10).round() / 10 : p['weightKg'] as num;

    Widget goalRow(String label, String k) => _NumberRow(label, store.goals[k]!, (v) {
          if (v < (k == 'calories' ? 1 : 0)) return;
          store.goals[k] = tidyNum(v > 20000 ? 20000 : v);
          store.save();
        }, key: ValueKey('goal_$k'));

    return [
      _row('Units', 'For height and bodyweight below'),
      Align(
        alignment: Alignment.centerLeft,
        child: Seg(options: const {'metric': 'METRIC', 'imperial': 'IMPERIAL'}, value: imperial ? 'imperial' : 'metric', onChanged: (v) => _set('unit', v)),
      ),
      if (store.lastPlanTdee != null)
        Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: pal.panel2, borderRadius: BorderRadius.circular(12)),
          child: Text('Estimated maintenance (TDEE): ${store.lastPlanTdee} kcal/day — your goals were calculated from this.', style: inter(12.5, color: pal.dim, height: 1.4)),
        ),
      const SizedBox(height: 12),
      sectionLabel('Your details'),
      pick('Sex', '${p['sex']}', const {'male': 'Male', 'female': 'Female'}, (v) => profile('sex', v)),
      _NumberRow('Age', p['age'] as num, (v) {
        if (v >= ageLimits[0] && v <= ageLimits[1]) profile('age', v.round());
      }, key: const ValueKey('age')),
      _NumberRow('Height (${imperial ? 'in' : 'cm'})', heightShown, (v) {
        final cm = imperial ? inToCm(v) : v;
        if (cm >= heightLimits[0] && cm <= heightLimits[1]) profile('heightCm', cm.round());
      }, key: ValueKey('height$imperial')),
      _NumberRow('Bodyweight (${imperial ? 'lb' : 'kg'})', weightShown, (v) {
        final kg = imperial ? lbToKg(v) : v.toDouble();
        if (kg >= weightLimits[0] && kg <= weightLimits[1]) {
          p['weightKg'] = tidyNum((kg * 10).round() / 10);
          store.recordWeight(p['weightKg'] as num);
          store.save();
        }
      }, key: ValueKey('weight$imperial')),
      pick('Activity level', '${p['activityLevel']}', {for (final a in activityLevels) a.id: a.label}, (v) => profile('activityLevel', v)),
      pick('Goal', '${p['goal']}', {for (final g in goalOptions) g.id: g.label}, (v) => profile('goal', v)),
      Text(goalById(p['goal'] as String?).desc, style: inter(12, color: pal.dim)),
      const SizedBox(height: 10),
      PrimaryButton('Set my daily goals', onTap: () {
        FocusScope.of(context).unfocus();
        _applyPlan(computePlan(store.profile));
      }),
      const SizedBox(height: 6),
      Text('Works out calories and macros from your details. You can still change any number below.', textAlign: TextAlign.center, style: inter(12, color: pal.faint)),
      const SizedBox(height: 12),
      sectionLabel('Daily goals'),
      goalRow('Calories (kcal)', 'calories'),
      goalRow('Protein (g)', 'protein'),
      goalRow('Carbs (g)', 'carbs'),
      goalRow('Fat (g)', 'fat'),
      goalRow('Sugar (g)', 'sugar'),
      goalRow('Sodium (mg)', 'sodium'),
      goalRow('Water (ml)', 'water'),
      const SizedBox(height: 12),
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
                Text('${t.cal} kcal · P${t.p} C${t.c} F${t.f}', style: mono(10.5)),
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
        Text(sum == 100 ? '100% ✓' : '$sum% — should be 100%', style: inter(13, color: sum == 100 ? pal.accent : pal.danger, w: FontWeight.w700)),
      ]),
      TextButton(
          onPressed: () {
            store.appSettings.remove('mealSplit');
            store.save();
          },
          child: Text('Reset to default', style: inter(13, color: pal.dim))),
    ];
  }

  List<Widget> _look() {
    final s = store.appSettings;
    final light = s['theme'] == 'light';
    return [
      Row(children: [
        Expanded(child: Pill('Dark', active: !light, onTap: () => _set('theme', 'dark'))),
        const SizedBox(width: 8),
        Expanded(child: Pill('Light', active: light, onTap: () => _set('theme', 'light'))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Text(light ? 'Light style' : 'Dark style', style: inter(14, w: FontWeight.w600))),
        light
            ? Seg(
                options: const {'warm': 'Warm', 'clean': 'Clean', 'mint': 'Mint'},
                value: s['lightStyle'] == 'clean' || s['lightStyle'] == 'mint' ? '${s['lightStyle']}' : 'warm',
                onChanged: (v) => _set('lightStyle', v))
            : Seg(options: const {'classic': 'Classic', 'glow': 'Glow'}, value: s['darkStyle'] == 'glow' ? 'glow' : 'classic', onChanged: (v) => _set('darkStyle', v)),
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

  @override
  Widget build(BuildContext context) {
    final s = store.appSettings;
    final map = store.dayStats();
    final streak = store.streak(map);
    final name = '${s['name'] ?? ''}'.trim();
    final imperial = s['unit'] == 'imperial';
    final kg = store.profile['weightKg'] as num;
    final g = store.goals;
    var since = 'Ready to log your first meal';
    if (map.isNotEmpty) {
      final d = dateOfKey((map.keys.toList()..sort()).first);
      since = 'Logging since ${monthShort[d.month - 1]} ${d.year}';
    }

    Widget stat(String v, String l, {VoidCallback? onTap, bool accent = false}) => Expanded(
          child: AppCard(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(vertical: 12),
            onTap: onTap,
            child: Column(children: [
              Text(v, style: osw(22, color: accent ? pal.accent : pal.text)),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(l, style: inter(11, color: pal.dim)),
                if (onTap != null) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.edit, size: 11, color: pal.dim)),
              ]),
            ]),
          ),
        );

    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
      Row(children: [
        Container(
          width: 64,
          height: 64,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: pal.panel, shape: BoxShape.circle, border: Border.all(color: pal.accent, width: 2)),
          child: Image.asset(pal.light ? 'assets/images/logo-mark-light.png' : 'assets/images/logo-mark.png'),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name.isEmpty ? 'You' : name, style: osw(26)),
            Text(since, style: inter(12.5, color: pal.dim)),
          ]),
        ),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: OutlinedButton(onPressed: shareProfile, child: Text('Share profile', style: inter(13, color: pal.accent, w: FontWeight.w700)))),
        const SizedBox(width: 8),
        IconButton.outlined(onPressed: () => _editName(context), icon: Icon(Icons.edit_outlined, size: 18, color: pal.text)),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        stat('${streak.current}', 'Day streak', accent: true),
        stat('${store.meals.length}', 'Meals logged'),
        stat(s['weightAssumed'] == true ? '– ${imperial ? 'lb' : 'kg'}' : '${imperial ? kgToLb(kg).round() : kg} ${imperial ? 'lb' : 'kg'}', 'Weight', onTap: () => openWeightSheet(context)),
      ]),
      const SizedBox(height: 12),
      ListenableBuilder(
        listenable: cloud,
        builder: (context, _) => AppCard(
          onTap: () => cloud.signedIn ? openAccount(context) : openSignIn(context),
          child: Row(children: [
            Icon(Icons.cloud_outlined, color: pal.accent, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(cloud.signedIn ? (cloud.user!.email ?? cloud.user!.displayName ?? 'Signed in') : 'Back up your log', style: inter(14.5, w: FontWeight.w700)),
                Text(cloud.signedIn ? cloud.statusText : 'Sign in to keep it safe and use it on any phone', style: inter(12, color: pal.dim)),
              ]),
            ),
            Icon(Icons.chevron_right, color: pal.dim),
          ]),
        ),
      ),
      sectionLabel('Settings'),
      _card('plan', Icons.track_changes, 'My plan', '${g['calories']!.round()} kcal · P ${g['protein']} · C ${g['carbs']} · F ${g['fat']}', _plan),
      _card('look', Icons.palette_outlined, 'Look & feel',
          '${s['theme'] == 'light' ? 'Light' : (s['darkStyle'] == 'glow' ? 'Dark · Glow' : 'Dark')} · Haptics ${s['haptic'] == false ? 'off' : 'on'}', _look),
      _card('data', Icons.storage_outlined, 'Your data', '${store.meals.length} meals · Export / Import / Safety copies', _data),
      _card('about', Icons.info_outline, 'Help & about', 'Sources · Privacy · Share', _about),
      Center(child: Text('SaviorFuel v$appVersion', style: mono(11, color: pal.faint))),
      const SizedBox(height: 10),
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
      if (dangerOpen)
        OutlinedButton(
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
        ),
    ]);
  }
}
