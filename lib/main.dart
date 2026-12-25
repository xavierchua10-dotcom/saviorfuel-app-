// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'fit_scale.dart';
import 'foods.dart';
import 'history.dart';
import 'insights.dart';
import 'log.dart';
import 'pro.dart';
import 'profile.dart';
import 'reminders.dart';
import 'scan.dart';
import 'signin.dart';
import 'store.dart';
import 'sync.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await loadFoodRules();
  await store.load();
  runApp(const SaviorFuelApp());
  // Neither of these should hold up the first frame.
  cloud.init();
  proPlan.init();
  initReminders();
  loadBuiltinFoods();
}

class SaviorFuelApp extends StatelessWidget {
  const SaviorFuelApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = pal;
        final scheme = ColorScheme.fromSeed(seedColor: p.accent, brightness: p.light ? Brightness.light : Brightness.dark).copyWith(
          primary: p.accent,
          onPrimary: p.onAccent,
          surface: p.panel,
          onSurface: p.text,
          secondaryContainer: p.panel3,
          onSecondaryContainer: p.text,
          error: p.danger,
        );
        return MaterialApp(
          title: 'SaviorFuel',
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: messengerKey,
          theme: ThemeData(useMaterial3: true, colorScheme: scheme, scaffoldBackgroundColor: p.bg, fontFamily: 'Inter'),
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: (p.light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light)
                .copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: p.bg, systemNavigationBarIconBrightness: p.light ? Brightness.dark : Brightness.light),
            child: FitScale(child: child ?? const SizedBox.shrink()),
          ),
          home: store.appSettings['welcomed'] == true || store.meals.isNotEmpty ? const Shell() : const WelcomeScreen(),
        );
      },
    );
  }
}

class Shell extends StatefulWidget {
  final int initialTab;
  const Shell({super.key, this.initialTab = 0});
  @override
  State<Shell> createState() => ShellState();
}

class ShellState extends State<Shell> {
  late int tab = widget.initialTab;
  DateTime? _backAt;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // Back on screen: the day may have changed, and there may be things to sync.
    _life = AppLifecycleListener(onResume: () {
      store.touch();
      cloud.flush();
      rescheduleReminders();
    });
    // A meal reminder was tapped: open "Add meal" for that meal.
    pendingAdd.addListener(_openPending);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPending());
  }

  void _openPending() {
    final c = pendingAdd.value;
    if (c == null || !mounted) return;
    pendingAdd.value = null;
    go(0);
    openAddSheet(context, category: c.isEmpty ? null : c);
  }

  @override
  void dispose() {
    pendingAdd.removeListener(_openPending);
    _life.dispose();
    super.dispose();
  }

  void go(int i) {
    FocusScope.of(context).unfocus();
    setState(() => tab = i);
  }

  Future<void> _add([String? category]) => openAddSheet(context, category: category);

  Widget _item(int i, IconData icon, String label) {
    final on = tab == i;
    return Expanded(
      child: Squish(
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => go(i),
          child: SizedBox(
            height: 56,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              AnimatedScale(scale: on ? 1.18 : 1, duration: const Duration(milliseconds: 320), curve: Curves.easeOutBack, child: Icon(icon, color: on ? pal.accent : pal.dim, size: 23)),
              const SizedBox(height: 2),
              Text(label, style: inter(11, color: on ? pal.accent : pal.dim, w: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final streak = store.streak(store.dayStats()).current;
        final Widget body = switch (tab) {
          1 => const HistoryTab(),
          2 => const InsightsTab(),
          3 => const ProfileTab(),
          _ => LogTab(onAdd: _add),
        };
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (tab != 0) return go(0);
            final now = DateTime.now();
            if (_backAt != null && now.difference(_backAt!).inSeconds < 2) {
              SystemNavigator.pop();
            } else {
              _backAt = now;
              toast('Press back again to exit');
            }
          },
          child: Scaffold(
            body: SafeArea(
              bottom: false,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 16, 6),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Image.asset(pal.light ? 'assets/images/logo-mark-light.png' : 'assets/images/logo-mark.png', width: 46, height: 46, cacheWidth: 160, semanticLabel: 'SaviorFuel'),
                    Material(
                      color: pal.panel,
                      shape: StadiumBorder(side: BorderSide(color: pal.line)),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () => go(2),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Row(children: [
                            Icon(Icons.local_fire_department, size: 17, color: streak > 0 ? pal.protein : pal.faint),
                            const SizedBox(width: 6),
                            Text('$streak ${streak == 1 ? 'day' : 'days'}', style: inter(14, w: FontWeight.w600)),
                          ]),
                        ),
                      ),
                    ),
                  ]),
                ),
                Expanded(
                  // Pop: each tab grows in from a little smaller with a soft bounce.
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(tab),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutBack,
                    child: body,
                    builder: (context, v, child) => Opacity(
                      opacity: (v * 2).clamp(0.0, 1.0).toDouble(),
                      child: Transform.scale(scale: 0.9 + 0.1 * v, child: child),
                    ),
                  ),
                ),
              ]),
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(color: pal.panel, borderRadius: BorderRadius.circular(34), border: Border.all(color: pal.line)),
                  child: Row(children: [
                    _item(0, Icons.restaurant, 'Log'),
                    _item(1, Icons.history, 'History'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Squish(
                        scale: 0.88,
                        child: IconButton(
                          tooltip: 'Add food',
                          style: IconButton.styleFrom(backgroundColor: pal.accent, foregroundColor: pal.onAccent, fixedSize: const Size(56, 56)),
                          onPressed: () => _add(),
                          icon: const Icon(Icons.add, size: 30),
                        ),
                      ),
                    ),
                    _item(2, Icons.bar_chart, 'Insights'),
                    _item(3, Icons.person_outline, 'Profile'),
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
