// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'foods.dart';
import 'history.dart';
import 'insights.dart';
import 'log.dart';
import 'meal_sheet.dart';
import 'profile.dart';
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
                .copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: p.panel, systemNavigationBarIconBrightness: p.light ? Brightness.dark : Brightness.light),
            child: child!,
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
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  void go(int i) {
    FocusScope.of(context).unfocus();
    setState(() => tab = i);
    if (i != 2 && i != 0) AddTarget.category = null;
  }

  Widget _item(int i, IconData icon, String label) {
    final on = tab == i;
    return Expanded(
      child: InkWell(
        onTap: () => go(i),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: on ? pal.accent : pal.faint, size: 23),
            const SizedBox(height: 2),
            Text(label, style: inter(10.5, color: on ? pal.accent : pal.faint, w: on ? FontWeight.w700 : FontWeight.w500)),
          ]),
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
          2 => ScanTab(onLogged: () => go(0)),
          3 => const InsightsTab(),
          4 => const ProfileTab(),
          _ => LogTab(onAdd: () => go(2)),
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
                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
                  child: Row(children: [
                    Image.asset(pal.light ? 'assets/images/logo-mark-light.png' : 'assets/images/logo-mark.png', width: 34, height: 34, cacheWidth: 120),
                    const SizedBox(width: 8),
                    Text('SaviorFuel', style: osw(19)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => go(3),
                      icon: const Text('🔥', style: TextStyle(fontSize: 16)),
                      label: Text('$streak', style: osw(17, color: streak > 0 ? pal.accent : pal.dim)),
                    ),
                  ]),
                ),
                Expanded(child: body),
              ]),
            ),
            bottomNavigationBar: Container(
              decoration: BoxDecoration(color: pal.panel, border: Border(top: BorderSide(color: pal.line))),
              child: SafeArea(
                top: false,
                child: Row(children: [
                  _item(0, Icons.restaurant, 'Log'),
                  _item(1, Icons.history, 'History'),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => go(2),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          width: 54,
                          height: 46,
                          margin: const EdgeInsets.only(top: 4),
                          decoration: BoxDecoration(
                            color: pal.accent,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [BoxShadow(color: pal.accent.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 3))],
                          ),
                          child: Icon(Icons.center_focus_strong, color: pal.onAccent, size: 26),
                        ),
                        Text('Scan', style: inter(10.5, color: tab == 2 ? pal.accent : pal.faint, w: FontWeight.w700)),
                        const SizedBox(height: 3),
                      ]),
                    ),
                  ),
                  _item(3, Icons.bar_chart, 'Insights'),
                  _item(4, Icons.person_outline, 'Profile'),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
