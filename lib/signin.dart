// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Sign-in, account screen and the first-run setup.
import 'package:flutter/material.dart';

import 'reminders.dart';
import 'store.dart';
import 'sync.dart';
import 'ui.dart';

Future<void> openSignIn(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _SignInPage()));
Future<void> openAccount(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _AccountPage()));

Widget _head(String sub) => Column(children: [
      Image.asset(pal.light ? 'assets/images/logo-mark-light.png' : 'assets/images/logo-mark.png', width: 84, height: 84),
      const SizedBox(height: 10),
      Text('SaviorFuel', style: osw(30)),
      Text(sub, textAlign: TextAlign.center, style: inter(14, color: pal.dim)),
    ]);

Widget _page(List<Widget> children) => Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (_, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 48),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ),
      ),
    );

class _SignInPage extends StatefulWidget {
  const _SignInPage();
  @override
  State<_SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<_SignInPage> {
  final email = TextEditingController(), password = TextEditingController();
  bool useEmail = false, create = false, busy = false, bad = true;
  String msg = '';

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      busy = true;
      msg = '';
    });
    try {
      await f();
      if (mounted) {
        Navigator.pop(context);
        toast('Signed in');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          bad = true;
          msg = Cloud.message(e);
        });
      }
    }
  }

  void _submit() {
    if (email.text.trim().isEmpty) return setState(() => msg = 'Enter a valid email address.');
    if (password.text.isEmpty) return setState(() => msg = 'Enter your password.');
    _run(() => cloud.signInEmail(email.text.trim(), password.text, create: create));
  }

  Widget _link(String t, VoidCallback onTap) => TextButton(onPressed: busy ? null : onTap, child: Text(t, style: inter(14, color: pal.dim, w: FontWeight.w600)));

  @override
  Widget build(BuildContext context) {
    final message = msg.isEmpty
        ? const SizedBox(height: 8)
        : Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(msg, textAlign: TextAlign.center, style: inter(13, color: bad ? pal.danger : pal.accent)));
    if (!useEmail) {
      return _page([
        _head('Track your food. Never lose your log.'),
        const SizedBox(height: 28),
        for (final (icon, t) in [
          (Icons.cloud_done_outlined, 'Your log is backed up'),
          (Icons.smartphone, 'Same data on every phone'),
          (Icons.photo_camera_outlined, 'Photos stay on this phone'),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(children: [Icon(icon, color: pal.accent), const SizedBox(width: 12), Text(t, style: inter(15))]),
          ),
        const SizedBox(height: 24),
        PrimaryButton(busy ? 'Signing in…' : 'Continue with Google',
            color: Colors.white,
            textColor: const Color(0xFF1C1E23),
            onTap: busy
                ? null
                : () {
                    if (!cloud.googleAvailable) {
                      setState(() {
                        bad = true;
                        msg = 'Google sign-in isn’t switched on in this app yet. Use email instead.';
                      });
                    } else {
                      _run(cloud.signInGoogle);
                    }
                  }),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: busy ? null : () => setState(() {
                useEmail = true;
                msg = '';
              }),
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
          icon: Icon(Icons.mail_outline, color: pal.text, size: 18),
          label: Text('Use email instead', style: inter(14, w: FontWeight.w700)),
        ),
        message,
        _link('Not now', () => Navigator.pop(context)),
        Text('Your log stays on this phone until you sign in.', textAlign: TextAlign.center, style: inter(12, color: pal.faint)),
      ]);
    }
    return _page([
      _head('Track your food. Never lose your log.'),
      const SizedBox(height: 24),
      Text(create ? 'Create your account' : 'Welcome back', style: osw(22)),
      const SizedBox(height: 12),
      TextField(controller: email, keyboardType: TextInputType.emailAddress, autocorrect: false, style: inter(15), decoration: fieldDeco('Email')),
      const SizedBox(height: 10),
      field(password, create ? 'Password (6+ characters)' : 'Password', obscure: true),
      message,
      PrimaryButton(busy ? 'Please wait…' : (create ? 'Create account' : 'Sign in'), onTap: busy ? null : _submit),
      _link(create ? 'Already have an account? Sign in' : 'New here? Create an account', () => setState(() {
            create = !create;
            msg = '';
          })),
      if (!create)
        _link('Forgot password?', () async {
          if (email.text.trim().isEmpty) return setState(() => msg = 'Enter a valid email address.');
          try {
            await cloud.resetPassword(email.text.trim());
            if (mounted) {
              setState(() {
                bad = false;
                msg = 'Check your email for a reset link.';
              });
            }
          } catch (e) {
            if (mounted) {
              setState(() {
                bad = true;
                msg = Cloud.message(e);
              });
            }
          }
        }),
      _link('Back', () => setState(() {
            useEmail = false;
            msg = '';
          })),
    ]);
  }
}

class _AccountPage extends StatefulWidget {
  const _AccountPage();
  @override
  State<_AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<_AccountPage> {
  String msg = '';

  Future<void> _delete() async {
    if (!await confirmSheet(context,
        title: 'Delete your account?', note: 'Your account and everything stored online is deleted. This can’t be undone. The log on this phone stays.', confirmLabel: 'Delete account')) {
      return;
    }
    if (!mounted) return;
    String? password;
    if (!cloud.usesGoogle) {
      final c = TextEditingController();
      password = await showSheet<String>(context, title: 'Enter your password', builder: (ctx, _) {
        return Column(children: [
          field(c, 'Password', obscure: true, autofocus: true),
          const SizedBox(height: 12),
          PrimaryButton('Confirm', onTap: () => Navigator.pop(ctx, c.text)),
        ]);
      });
      if (password == null || password.isEmpty) return;
    }
    if (!mounted) return;
    setState(() => msg = 'Deleting…');
    try {
      await cloud.deleteAccount(password: password);
      if (mounted) Navigator.pop(context);
      toast('Account deleted');
    } catch (e) {
      if (mounted) setState(() => msg = Cloud.message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: cloud,
      builder: (_, __) => _page([
        _head(cloud.user?.email ?? cloud.user?.displayName ?? 'Signed in'),
        const SizedBox(height: 36),
        Text(cloud.statusText, textAlign: TextAlign.center, style: inter(14, color: pal.dim)),
        const SizedBox(height: 14),
        PrimaryButton('Sync now', onTap: cloud.syncNow),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () async {
            try {
              await cloud.signOut();
              if (context.mounted) Navigator.pop(context);
              toast('Signed out. Your log is still on this phone.');
            } catch (e) {
              setState(() => msg = Cloud.message(e));
            }
          },
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
          child: Text('Sign out', style: inter(14, w: FontWeight.w700)),
        ),
        if (msg.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(msg, textAlign: TextAlign.center, style: inter(13, color: pal.danger))),
        TextButton(onPressed: () => Navigator.pop(context), child: Text('Close', style: inter(14, color: pal.dim))),
        TextButton(onPressed: _delete, child: Text('Delete my account and cloud data', style: inter(13, color: pal.danger))),
        Text('Signing out keeps your log on this phone. Deleting removes your account and everything stored online; the log on this phone stays.',
            textAlign: TextAlign.center, style: inter(12, color: pal.faint, height: 1.4)),
      ]),
    );
  }
}

/// First-run setup: hello, about you, goal, your daily target.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeState();
}

class _WelcomeState extends State<WelcomeScreen> {
  int step = 0;
  bool imperial = false, weightAssumed = false;
  String sex = 'male', goal = 'maintain', activity = 'moderate';
  final age = TextEditingController(), height = TextEditingController(), weight = TextEditingController();
  final assumed = <String>[];
  Map<String, dynamic>? profile;
  Plan? plan;

  void _build() {
    final h = double.tryParse(height.text), w = double.tryParse(weight.text), a = int.tryParse(age.text);
    assumed.clear();
    final ageOk = a != null && a >= ageLimits[0] && a <= ageLimits[1];
    if (!ageOk) assumed.add('age ${defaultProfile['age']}');
    final cm = h == null ? null : (imperial ? inToCm(h) : h);
    final hOk = cm != null && cm >= heightLimits[0] && cm <= heightLimits[1];
    if (!hOk) assumed.add(imperial ? '${cmToIn(defaultProfile['heightCm'] as num).round()} in' : '${defaultProfile['heightCm']} cm');
    final kg = w == null ? null : (imperial ? lbToKg(w) : w);
    final wOk = kg != null && kg >= weightLimits[0] && kg <= weightLimits[1];
    weightAssumed = !wOk;
    if (!wOk) assumed.add(imperial ? '${kgToLb(defaultProfile['weightKg'] as num).round()} lb' : '${defaultProfile['weightKg']} kg');
    profile = {
      'sex': sex,
      'age': ageOk ? a : defaultProfile['age'],
      'heightCm': hOk ? cm.round() : defaultProfile['heightCm'],
      'weightKg': wOk ? tidyNum((kg * 10).round() / 10) : defaultProfile['weightKg'],
      'activityLevel': activity,
      'goal': goal,
    };
    plan = computePlan(profile!);
  }

  void _done(bool apply) {
    store.appSettings['welcomed'] = true;
    final p = plan;
    if (apply && p != null) {
      store.profile = profile!;
      store.goals = {...store.goals, 'calories': p.calories, 'protein': p.protein, 'carbs': p.carbs, 'fat': p.fat};
      store.lastPlanTdee = p.tdee;
      if (weightAssumed) {
        store.appSettings['weightAssumed'] = true;
      } else {
        store.goalsWeightKg = profile!['weightKg'] as num;
        store.recordWeight(profile!['weightKg'] as num);
      }
      store.appSettings['unit'] = imperial ? 'imperial' : 'metric';
    }
    store.save();
    if (apply && p != null) toast('Daily target set: ${p.calories} kcal');
  }

  Future<void> _remindersOn() async {
    if (await askNotificationPermission()) {
      for (final m in reminderMeals) {
        setReminder(m.id, on: true);
      }
    } else {
      toast('Allow notifications for SaviorFuel in Android settings to get reminders');
    }
    _done(true);
  }

  void _unit(bool toImperial) {
    if (toImperial == imperial) return;
    final h = double.tryParse(height.text), w = double.tryParse(weight.text);
    if (h != null && h > 0) height.text = '${(toImperial ? cmToIn(h) : inToCm(h)).round()}';
    if (w != null && w > 0) weight.text = '${(toImperial ? kgToLb(w) : lbToKg(w)).round()}';
    setState(() => imperial = toImperial);
  }

  @override
  Widget build(BuildContext context) {
    Widget title(String t, String sub) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: osw(28)),
          const SizedBox(height: 4),
          Text(sub, style: inter(14, color: pal.dim, height: 1.4)),
          const SizedBox(height: 18),
        ]);
    Widget skip(String t, VoidCallback onTap) => TextButton(onPressed: onTap, child: Text(t, style: inter(14, color: pal.dim)));
    Widget next(String t, VoidCallback onTap) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 4), child: PrimaryButton(t, onTap: onTap));
    void go(int s) {
      FocusScope.of(context).unfocus();
      setState(() {
        step = s;
        if (s == 3) _build();
      });
    }

    final body = <Widget>[];
    switch (step) {
      case 0:
        body.addAll([
          _head('Log your meals, see your macros and hit your daily goals. Let’s set your target in 30 seconds.'),
          const SizedBox(height: 16),
          next('Get started', () => go(1)),
          if (cloud.ready) skip('Already have an account? Sign in', () => openSignIn(context)),
          skip('Skip setup', () => _done(false)),
        ]);
      case 1:
        body.addAll([
          title('About you', 'Used only to estimate your daily calories. It stays on this device.'),
          Row(children: [
            Seg(options: const {'m': 'kg / cm', 'i': 'lb / in'}, value: imperial ? 'i' : 'm', onChanged: (v) => _unit(v == 'i')),
            const Spacer(),
            Seg(options: const {'male': 'Male', 'female': 'Female'}, value: sex, onChanged: (v) => setState(() => sex = v)),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: field(age, '${defaultProfile['age']}', label: 'Age', number: true)),
            const SizedBox(width: 8),
            Expanded(child: field(height, imperial ? '${cmToIn(170).round()}' : '170', label: 'Height (${imperial ? 'in' : 'cm'})', number: true)),
            const SizedBox(width: 8),
            Expanded(child: field(weight, imperial ? '${kgToLb(70).round()}' : '70', label: 'Weight (${imperial ? 'lb' : 'kg'})', number: true)),
          ]),
          next('Next', () => go(2)),
          skip('Skip for now', () => _done(false)),
        ]);
      case 2:
        body.addAll([
          title('Your goal', 'Pick what fits you. You can change it any time in Settings.'),
          for (final o in goalOptions)
            AppCard(
              onTap: () => setState(() => goal = o.id),
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Icon(goal == o.id ? Icons.radio_button_checked : Icons.radio_button_off, color: goal == o.id ? pal.accent : pal.dim),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(o.label, style: osw(17)),
                    Text(o.desc, style: inter(12.5, color: pal.dim)),
                  ]),
                ),
              ]),
            ),
          Text('Activity level', style: inter(13, color: pal.dim)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final a in activityLevels) Pill(a.label, active: activity == a.id, onTap: () => setState(() => activity = a.id)),
          ]),
          next('See my plan', () => go(3)),
          skip('Skip for now', () => _done(false)),
        ]);
      case 3:
        final p = plan!;
        Widget tile(String l, int v, Color c) => Expanded(
              child: AppCard(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(children: [Text('${v}g', style: osw(22, color: c)), Text(l, style: inter(12, color: pal.dim))]),
              ),
            );
        body.addAll([
          Text('Your daily target', textAlign: TextAlign.center, style: osw(26)),
          Text(commas(p.calories), textAlign: TextAlign.center, style: osw(60, color: pal.accent)),
          Text('kcal / day', textAlign: TextAlign.center, style: inter(14, color: pal.dim)),
          const SizedBox(height: 16),
          Row(children: [tile('Protein', p.protein, pal.proteinText), tile('Carbs', p.carbs, pal.carbs), tile('Fat', p.fat, pal.fat)]),
          const SizedBox(height: 14),
          Text(
              assumed.isNotEmpty
                  ? 'A rough start: you skipped some details, so we used typical values (${assumed.join(', ')}). Add yours in Profile for a better number.'
                  : 'An estimate to start from. Adjust any number later in Settings.',
              textAlign: TextAlign.center,
              style: inter(13, color: pal.dim, height: 1.4)),
          next('Next', () => go(4)),
          skip('Back', () => go(2)),
        ]);
      default:
        body.addAll([
          title('Meal reminders', 'A nudge at meal time to log your food. Change the times any time in Profile.'),
          for (final m in reminderMeals)
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(children: [
                Expanded(child: Text(m.label, style: osw(17))),
                Text(fmtMinutes(m.defMin), style: inter(15, color: pal.dim, w: FontWeight.w600)),
              ]),
            ),
          next('Turn on', _remindersOn),
          skip('Not now', () => _done(true)),
        ]);
    }

    return PopScope(
      canPop: step == 0,
      onPopInvokedWithResult: (did, _) {
        if (!did && step > 0) setState(() => step--);
      },
      child: _page([
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < 5; i++)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == step ? 22 : 8,
              height: 8,
              decoration: BoxDecoration(color: i <= step ? pal.accent : pal.panel3, borderRadius: BorderRadius.circular(8)),
            ),
        ]),
        const SizedBox(height: 24),
        ...body,
      ]),
    );
  }
}
