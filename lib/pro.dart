// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Pro: which plan you are on, the "N left" counters, the locked and used-up cards,
// the Pro page and Google Play billing. The server (the AI Worker) is the one that
// decides who is Pro and counts the daily limits; this file only shows it.
import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:url_launcher/url_launcher.dart';

import 'foods.dart';
import 'search.dart';
import 'signin.dart';
import 'store.dart';
import 'sync.dart';
import 'ui.dart';

const skuMonthly = 'pro_monthly';
const skuAnnual = 'pro_annual';
const priceMonthly = 3.99;
const priceAnnual = 24.99;
const playPackage = 'com.savior.saviorfuel';

String _utcDay() => DateTime.now().toUtc().toIso8601String().substring(0, 10);

/// Plan and daily counters, kept on this phone only. Everything here is a copy of what the server said.
class ProPlan extends ChangeNotifier {
  Map get _m => store.appSettings['pro'] is Map ? store.appSettings['pro'] as Map : const {};
  String? get _uid => cloud.user?.uid;
  bool get _mine => _m['uid'] == _uid;
  bool get _today => _mine && _m['day'] == _utcDay();

  bool get isPro => _mine && _m['pro'] == true;
  bool get isDev => isPro && _m['dev'] == true;
  int get until => _mine && _m['until'] is num ? (_m['until'] as num).toInt() : 0;
  int get scanLimit => _m['scanLimit'] is num ? (_m['scanLimit'] as num).toInt() : (isPro ? 30 : 3);
  int get chatLimit => _m['chatLimit'] is num ? (_m['chatLimit'] as num).toInt() : (isPro ? 60 : 0);
  int? get scanLeft => _today && _m['scanLeft'] is num ? (_m['scanLeft'] as num).toInt() : null;
  int? get chatLeft => _today && _m['chatLeft'] is num ? (_m['chatLeft'] as num).toInt() : null;
  bool get knownToday => _today && _m['loaded'] == true;

  Future<void>? _inflight;
  String? _watching;

  /// Call once at start: refreshes the plan whenever the signed-in account changes.
  void init() {
    cloud.addListener(() {
      final u = _uid ?? '';
      if (u == _watching) return;
      _watching = u;
      refresh();
    });
    refresh();
  }

  void _put(Map<String, dynamic> patch) {
    final next = <String, dynamic>{...(_mine ? Map<String, dynamic>.from(_m) : <String, dynamic>{}), ...patch, 'uid': _uid, 'day': _utcDay()};
    if (!_today && !patch.containsKey('scanLeft')) next.remove('scanLeft');
    if (!_today && !patch.containsKey('chatLeft')) next.remove('chatLeft');
    store.appSettings['pro'] = next;
    store.save(sync: false);
    notifyListeners();
  }

  Future<String?> idToken() async {
    try {
      final u = FirebaseAuth.instance.currentUser;
      if (!cloud.ready || u == null || u.isAnonymous) return null;
      return await u.getIdToken();
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, String>> headers() async {
    final h = {'Content-Type': 'application/json', 'Origin': workerOrigin};
    final t = await idToken();
    if (t != null) h['Authorization'] = 'Bearer $t';
    return h;
  }

  /// Asks the server for the plan and what is left today.
  Future<void> refresh() => _inflight ??= _refresh().whenComplete(() => _inflight = null);

  Future<void> _refresh() async {
    try {
      final asked = _uid;
      final res = await http.get(Uri.parse('$workerUrl/me'), headers: await headers()).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return;
      if (asked != _uid) return _refresh(); // the account changed while we waited: ask again
      final d = jsonDecode(utf8.decode(res.bodyBytes));
      if (d is! Map) return;
      int n(dynamic v, int dflt) => v is num ? v.toInt() : dflt;
      _put({
        'loaded': true,
        'pro': d['pro'] == true,
        'dev': d['dev'] == true,
        'until': n(d['until'], 0),
        'scanLimit': n(d['scanLimit'], 3),
        'chatLimit': n(d['chatLimit'], 0),
        'scanLeft': n(d['scanLeft'], 0),
        'chatLeft': n(d['chatLeft'], 0),
      });
    } catch (e) {
      debugPrint('SaviorFuel plan: $e');
    }
  }

  /// Makes sure we know today's plan before deciding what to show (waits for the server once a day).
  Future<void> ensureFresh() async {
    if (!knownToday) await refresh();
  }

  /// An AI answer came back: it says which counter it used and what is left.
  void apply(Map data) {
    final b = data['bucket'];
    final left = data['remainingToday'];
    if (left is! num || (b != 'scan' && b != 'chat')) return;
    _put({
      '${b}Left': left.toInt(),
      if (data['limit'] is num) '${b}Limit': (data['limit'] as num).toInt(),
      if (data['pro'] is bool) 'pro': data['pro'],
    });
  }

  /// The server refused: remember what that means for the screens.
  void onError(String code) {
    if (code == 'scan_limit' || code == 'ip_limit') _put({'scanLeft': 0});
    if (code == 'chat_limit') _put({'chatLeft': 0});
    if (code == 'chat_locked') {
      _put({'pro': false, 'dev': false});
      refresh();
    }
  }
}

final proPlan = ProPlan();

/// "N left" pill; amber when nearly used up.
class LeftPill extends StatelessWidget {
  final int n;
  final bool low;
  const LeftPill(this.n, {super.key, this.low = false});
  @override
  Widget build(BuildContext context) => Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: low ? const Color(0xFFFBEBC8) : pal.panel,
          border: Border.all(color: low ? const Color(0xFFE9C26A) : pal.line),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Text('$n left', style: inter(13, w: FontWeight.w700, color: low ? const Color(0xFF8A5F00) : pal.accent)),
      );
}

/// "You used all N ..." card with a way forward.
Future<void> showUsedUp(BuildContext context, {required bool chat}) async {
  final p = proPlan;
  final n = chat ? p.chatLimit : p.scanLimit;
  final what = chat ? 'chats' : 'scans';
  final pick = await showSheet<String>(context, builder: (ctx, _) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Icon(Icons.hourglass_bottom, size: 38, color: pal.accent),
      const SizedBox(height: 8),
      Text('You used all $n $what today', textAlign: TextAlign.center, style: osw(22)),
      const SizedBox(height: 6),
      Text(chat ? 'Savior is back tomorrow.' : 'Scans are back tomorrow. Search and barcode still work.', textAlign: TextAlign.center, style: inter(14, color: pal.dim, height: 1.4)),
      const SizedBox(height: 18),
      if (!p.isPro) PrimaryButton('GO PRO — 30 scans a day', onTap: () => Navigator.pop(ctx, 'pro')),
      if (!p.isPro) const SizedBox(height: 10),
      PrimaryButton(chat ? 'Back to my log' : 'Search food instead', color: pal.panel2, textColor: pal.text, onTap: () => Navigator.pop(ctx, chat ? 'close' : 'search')),
    ]);
  });
  if (!context.mounted) return;
  if (pick == 'pro') await openProPage(context);
  if (pick == 'search' && context.mounted) await openFoodSearch(context);
}

/// What free people see in place of Tell Savior.
Future<void> openLockedChat(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _LockedChat()));

class _LockedChat extends StatelessWidget {
  const _LockedChat();
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: pal.bg,
        appBar: AppBar(backgroundColor: pal.bg, foregroundColor: pal.text, surfaceTintColor: Colors.transparent, elevation: 0),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(color: pal.accentDim, shape: BoxShape.circle),
                  child: Icon(Icons.auto_awesome, size: 38, color: pal.accent),
                ),
              ),
              const SizedBox(height: 18),
              Text('Talk to Savior', textAlign: TextAlign.center, style: osw(28)),
              const SizedBox(height: 8),
              Text('Ask what to eat, fix a log, or get help with your macros. Savior AI chat is part of Pro.', textAlign: TextAlign.center, style: inter(14.5, color: pal.dim, height: 1.5)),
              const SizedBox(height: 24),
              PrimaryButton('SEE PRO', onTap: () async {
                await openProPage(context);
                if (context.mounted && proPlan.isPro) Navigator.pop(context);
              }),
              const SizedBox(height: 6),
              TextButton(onPressed: () => Navigator.pop(context), child: Text('Not now', style: inter(14, w: FontWeight.w600, color: pal.dim))),
            ]),
          ),
        ),
      );
}

/// Locked card that stands in for the monthly chart.
Widget lockedTrend(BuildContext context, {double height = 150}) => Container(
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: pal.panel2, borderRadius: BorderRadius.circular(18)),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.lock_outline, color: pal.dim, size: 24),
        const SizedBox(height: 4),
        Text('Monthly trends are part of Pro', style: inter(14, w: FontWeight.w700)),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: pal.accent, foregroundColor: pal.onAccent, minimumSize: const Size(0, 42), padding: const EdgeInsets.symmetric(horizontal: 22)),
          onPressed: () => openProPage(context),
          child: Text('Unlock with Pro', style: inter(14, w: FontWeight.w700, color: pal.onAccent)),
        ),
      ]),
    );

Future<void> openProPage(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _ProPage()));

class _ProPage extends StatefulWidget {
  const _ProPage();
  @override
  State<_ProPage> createState() => _ProPageState();
}

class _ProPageState extends State<_ProPage> {
  var plan = 'annual';
  var busy = false, billing = false;
  String? msg;
  final products = <String, ProductDetails>{};
  StreamSubscription<List<PurchaseDetails>>? sub;

  @override
  void initState() {
    super.initState();
    proPlan.refresh();
    _initBilling();
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  Future<void> _initBilling() async {
    try {
      final iap = InAppPurchase.instance;
      billing = await iap.isAvailable();
      if (!billing) {
        if (mounted) setState(() {});
        return;
      }
      sub = iap.purchaseStream.listen(_onPurchases, onError: (_) {});
      final r = await iap.queryProductDetails({skuMonthly, skuAnnual});
      for (final p in r.productDetails) {
        products[p.id] = p;
      }
      if (r.productDetails.isEmpty) msg = 'Subscriptions are not set up in Google Play yet.';
    } catch (_) {
      billing = false;
    }
    if (mounted) setState(() {});
  }

  /// Tells the server about the purchase; it checks with Google and turns Pro on.
  Future<String> _verify(PurchaseDetails p) async {
    try {
      final res = await http
          .post(Uri.parse('$workerUrl/pro/verify'), headers: await proPlan.headers(), body: jsonEncode({'sku': p.productID, 'purchaseToken': p.verificationData.serverVerificationData}))
          .timeout(const Duration(seconds: 25));
      if (res.statusCode == 200) return 'ok';
      try {
        return '${(jsonDecode(utf8.decode(res.bodyBytes)) as Map)['code'] ?? res.statusCode}';
      } catch (_) {
        return '${res.statusCode}';
      }
    } catch (_) {
      return 'network';
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      if (p.status == PurchaseStatus.purchased || p.status == PurchaseStatus.restored) {
        final code = await _verify(p);
        var done = false; // only tell Google "done" once our server has it (or knows it belongs to another account)
        if (code == 'ok') {
          done = true;
          await proPlan.refresh();
          toast('Welcome to Pro!');
        } else if (code == 'already_linked') {
          done = true;
          toast('This Google Play subscription is linked to another account.');
        } else if (code == 'billing_not_configured') {
          toast('Payments are not switched on yet. Try again soon.');
        } else if (code == 'sign_in') {
          toast('Sign in first, then try again.');
        } else {
          toast('Could not confirm the purchase. If you were charged, it will activate when you reopen this page.');
        }
        if (done && p.pendingCompletePurchase) await InAppPurchase.instance.completePurchase(p);
      } else if (p.status == PurchaseStatus.error) {
        toast('Play purchase failed. Try again.');
      }
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _buy() async {
    final p = products[plan == 'annual' ? skuAnnual : skuMonthly];
    if (p == null) {
      toast(billing ? 'This plan is not available in Google Play yet.' : 'Google Play billing is not available on this phone.');
      return;
    }
    setState(() => busy = true);
    try {
      await InAppPurchase.instance.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: p));
    } catch (_) {
      toast('Could not start the Play purchase.');
      if (mounted) setState(() => busy = false);
    }
    Timer(const Duration(seconds: 20), () {
      if (mounted && busy) setState(() => busy = false);
    });
  }

  Future<void> _restore() async {
    try {
      await InAppPurchase.instance.restorePurchases();
      toast('Checking Google Play…');
    } catch (_) {
      toast('Could not reach Google Play.');
    }
  }

  String _price(String sku, double fallback) => products[sku]?.price ?? '\$${fallback.toStringAsFixed(2)}';

  Widget _feat(String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(color: pal.accent, shape: BoxShape.circle),
            child: Icon(Icons.check, size: 15, color: pal.onAccent),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(t, style: inter(14.5, height: 1.3))),
        ]),
      );

  Widget _planCard(String key, String name, String price, String sub, {bool tag = false}) {
    final on = plan == key;
    return Expanded(
      child: Squish(
        child: Stack(clipBehavior: Clip.none, children: [
          Material(
            color: on ? pal.accentDim : pal.panel,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: on ? pal.accent : pal.line, width: 2)),
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () => setState(() => plan = key),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: inter(14, w: FontWeight.w600, color: pal.dim)),
                  const SizedBox(height: 2),
                  Text(price, style: osw(28)),
                  const SizedBox(height: 2),
                  Text(sub, style: inter(12, color: pal.dim)),
                ]),
              ),
            ),
          ),
          if (tag)
            Positioned(
              top: -11,
              right: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: pal.star, borderRadius: BorderRadius.circular(10)),
                child: Text('SAVE 48%', style: inter(10.5, w: FontWeight.w700, color: Colors.white)),
              ),
            ),
        ]),
      ),
    );
  }

  String _until(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.day}/${d.month}/${d.year}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([proPlan, cloud]),
        builder: (context, _) {
          final isPro = proPlan.isPro;
          final signedIn = cloud.signedIn;
          final sel = plan == 'annual' ? '${_price(skuAnnual, priceAnnual)}/yr' : '${_price(skuMonthly, priceMonthly)}/mo';
          return Scaffold(
            backgroundColor: pal.bg,
            body: SafeArea(
              child: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 28), children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    onPressed: () => Navigator.pop(context),
                    style: IconButton.styleFrom(backgroundColor: pal.panel, fixedSize: const Size(44, 44)),
                    icon: Icon(Icons.close, color: pal.text, size: 20),
                  ),
                ),
                const SizedBox(height: 6),
                Text('SaviorFuel Pro', style: osw(34, height: 1.1)),
                const SizedBox(height: 4),
                Text('More scans and your Savior AI coach.', style: inter(14.5, color: pal.dim)),
                const SizedBox(height: 16),
                SoftCard(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                  child: Column(children: [
                    _feat('30 AI photo scans a day (free: 3)'),
                    _feat('Savior AI chat, 60 a day'),
                    _feat('Trends over weeks and months'),
                    _feat('Export your food log as CSV'),
                  ]),
                ),
                const SizedBox(height: 6),
                if (isPro) ...[
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(color: pal.accentDim, borderRadius: BorderRadius.circular(22)),
                    child: Column(children: [
                      Icon(Icons.auto_awesome, color: pal.accent, size: 28),
                      const SizedBox(height: 4),
                      Text('You are Pro', style: osw(22)),
                      const SizedBox(height: 4),
                      Text(proPlan.isDev ? 'Developer account: Pro, free forever.' : (proPlan.until > 0 ? 'Active until ${_until(proPlan.until)}' : '30 scans and 60 chats a day.'),
                          textAlign: TextAlign.center, style: inter(13.5, color: pal.dim)),
                    ]),
                  ),
                  if (!proPlan.isDev) ...[
                    const SizedBox(height: 14),
                    PrimaryButton('Manage in Google Play',
                        color: pal.panel2,
                        textColor: pal.text,
                        onTap: () => launchUrl(Uri.parse('https://play.google.com/store/account/subscriptions?package=$playPackage'), mode: LaunchMode.externalApplication)),
                  ],
                ] else ...[
                  const SizedBox(height: 10),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _planCard('monthly', 'Monthly', _price(skuMonthly, priceMonthly), 'per month. Cancel anytime'),
                    const SizedBox(width: 10),
                    _planCard('annual', 'Annual', _price(skuAnnual, priceAnnual), products.containsKey(skuAnnual) ? 'per year' : '\$${(priceAnnual / 12).toStringAsFixed(2)} a month', tag: true),
                  ]),
                  const SizedBox(height: 18),
                  if (!signedIn) ...[
                    Text('Sign in first, so your Pro follows you to any phone.', textAlign: TextAlign.center, style: inter(13.5, color: pal.dim)),
                    const SizedBox(height: 10),
                    PrimaryButton('SIGN IN', onTap: () => openSignIn(context)),
                  ] else
                    PrimaryButton(busy ? 'One moment…' : 'SUBSCRIBE — $sel', onTap: busy ? null : _buy),
                  const SizedBox(height: 10),
                  if (msg != null) Text(msg!, textAlign: TextAlign.center, style: inter(12.5, color: pal.dim)),
                  const SizedBox(height: 4),
                  Text('Billed through Google Play. Cancel anytime in the Play Store.', textAlign: TextAlign.center, style: inter(12, color: pal.faint, height: 1.5)),
                  if (signedIn) TextButton(onPressed: _restore, child: Text('Restore purchase', style: inter(13, w: FontWeight.w600, color: pal.dim))),
                ],
              ]),
            ),
          );
        },
      );
}
