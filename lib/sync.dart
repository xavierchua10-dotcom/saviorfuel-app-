// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Sign-in and cloud sync. Uses the same Firestore layout as the web app:
// users/{uid} for goals and settings, users/{uid}/meals/{id} for meals.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path_provider/path_provider.dart';

import 'firebase_config.dart';
import 'store.dart';

dynamic _canon(dynamic v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: _canon(v[k])};
  }
  if (v is List) return v.map(_canon).toList();
  if (v is num) return v.isFinite ? tidyNum(v) : 0;
  return v;
}

/// Short fingerprint of a record (FNV-1a), independent of key order.
String _hash(dynamic v) {
  var h = 0x811c9dc5;
  for (final c in jsonEncode(_canon(v)).codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}

String _mealHash(Meal m) => _hash(m.toJson(withPhoto: false));

const _deviceOnly = ['aiScanConsent', 'aiLeft', 'pro'];

Map<String, dynamic> _settingsOut() => {
      'goals': store.goals,
      'profile': store.profile,
      'appSettings': Map<String, dynamic>.from(store.appSettings)..removeWhere((k, _) => _deviceOnly.contains(k)),
      'myFoods': store.myFoods,
      'water': store.water,
      'lastPlanTdee': store.lastPlanTdee,
      if (store.weights.isNotEmpty) 'weights': store.weights,
      if (store.goalsWeightKg != null) 'goalsWeightKg': store.goalsWeightKg,
    };

void _applyRemoteSettings(Map<String, dynamic> rs, bool keepLocal) {
  final local = store.toJson();
  final device = {for (final k in _deviceOnly) if (store.appSettings[k] != null) k: store.appSettings[k]};
  final water = <String, dynamic>{if (rs['water'] is Map) ...Map<String, dynamic>.from(rs['water'] as Map)};
  if (keepLocal) {
    store.water.forEach((k, v) {
      final r = water[k] is num ? water[k] as num : 0;
      water[k] = v > r ? v : r;
    });
  }
  final weights = <String, dynamic>{if (keepLocal) ...store.weights, ...Store.cleanWeights(rs['weights'])};
  store.apply({
    ...local,
    'goals': rs['goals'],
    'profile': rs['profile'],
    'appSettings': {if (rs['appSettings'] is Map) ...Map<String, dynamic>.from(rs['appSettings'] as Map), ...device},
    'myFoods': rs['myFoods'],
    'water': water,
    'weights': weights,
    'lastPlanTdee': rs['lastPlanTdee'] ?? local['lastPlanTdee'],
    'goalsWeightKg': rs['goalsWeightKg'] ?? (keepLocal ? local['goalsWeightKg'] : null),
  });
}

class _Meta {
  String? owner;
  Map<String, String> map = {};
  String settingsHash = '';
  int settingsAt = 0, lastAt = 0;

  Map<String, dynamic> toJson() => {'owner': owner, 'map': map, 'settingsHash': settingsHash, 'settingsAt': settingsAt, 'lastAt': lastAt};

  static _Meta fromJson(Map j) => _Meta()
    ..owner = j['owner'] as String?
    ..map = (j['map'] as Map? ?? {}).map((k, v) => MapEntry('$k', '$v'))
    ..settingsHash = '${j['settingsHash'] ?? ''}'
    ..settingsAt = (j['settingsAt'] as num? ?? 0).toInt()
    ..lastAt = (j['lastAt'] as num? ?? 0).toInt();
}

class Cloud extends ChangeNotifier {
  bool ready = false;
  User? user;
  String status = 'off';
  _Meta _meta = _Meta();
  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _pushTimer;
  bool _pushing = false, _again = false, _applying = false, _googleReady = false;

  bool get signedIn => user != null;
  bool get googleAvailable => googleServerClientId.isNotEmpty;

  Future<File> _metaFile() async => File('${(await getApplicationDocumentsDirectory()).path}/sync_meta.json');

  Future<void> _saveMeta() async {
    try {
      await (await _metaFile()).writeAsString(jsonEncode(_meta.toJson()));
    } catch (e) {
      debugPrint('SaviorFuel: sync meta $e');
    }
  }

  Future<void> init() async {
    try {
      final f = await _metaFile();
      if (await f.exists()) _meta = _Meta.fromJson(jsonDecode(await f.readAsString()) as Map);
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: firebaseApiKey,
          appId: firebaseAppId,
          messagingSenderId: firebaseSenderId,
          projectId: firebaseProjectId,
          storageBucket: firebaseBucket,
        ),
      );
      ready = true;
      store.onSaved = schedule;
      store.touch();
      FirebaseAuth.instance.authStateChanges().listen((u) {
        final changed = u?.uid != user?.uid;
        user = u;
        if (!changed) return;
        if (u != null) {
          _start(u);
        } else {
          _stop();
          _set('off');
        }
        store.touch();
      });
    } catch (e) {
      debugPrint('SaviorFuel: sign-in unavailable $e');
    }
  }

  void _set(String s) {
    status = s;
    notifyListeners();
  }

  String get statusText {
    if (status == 'syncing') return 'Syncing…';
    if (status == 'offline') return 'Offline — will sync when you’re back online';
    if (status == 'error') return 'Couldn’t sync — tap to retry';
    if (_meta.lastAt == 0) return 'Signed in';
    final mins = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(_meta.lastAt)).inMinutes;
    return 'Synced ${mins < 1 ? 'just now' : mins < 60 ? '$mins min ago' : formatTime(_meta.lastAt)}';
  }

  void _stop() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _pushTimer?.cancel();
  }

  DocumentReference<Map<String, dynamic>> _userRef(String uid) => FirebaseFirestore.instance.collection('users').doc(uid);

  Meal? _remoteMeal(String id, Map<String, dynamic>? data) => data == null ? null : Meal.fromJson({...data, 'id': id});

  Future<void> _start(User u) async {
    _stop();
    _set('syncing');
    try {
      final doc = await _userRef(u.uid).get().timeout(const Duration(seconds: 20));
      final snap = await _userRef(u.uid).collection('meals').get().timeout(const Duration(seconds: 20));
      if (user?.uid != u.uid) return;
      final remote = <String, Meal>{};
      for (final d in snap.docs) {
        final m = _remoteMeal(d.id, d.data());
        if (m != null) remote[m.id] = m;
      }
      await _merge(u.uid, doc.data(), remote);
      await flush();
      _listen(u.uid);
    } catch (e) {
      debugPrint('SaviorFuel sync start failed $e');
      _set((e is TimeoutException || (e is FirebaseException && e.code == 'unavailable')) ? 'offline' : 'error');
    }
  }

  /// First sync after sign-in: three-way merge of this phone's log and the
  /// cloud's, using what was last confirmed as the base.
  Future<void> _merge(String uid, Map<String, dynamic>? doc, Map<String, Meal> remote) async {
    final foreign = _meta.owner != null && _meta.owner != uid;
    final base = foreign ? <String, String>{} : _meta.map;
    final local = <String, Meal>{if (!foreign) for (final m in store.meals) m.id: m};
    final out = <Meal>[];
    final newMap = <String, String>{};
    for (final id in {...local.keys, ...remote.keys}) {
      final l = local[id], r = remote[id], b = base[id];
      final hl = l == null ? null : _mealHash(l), hr = r == null ? null : _mealHash(r);
      if (l != null && r != null) {
        if (hl != hr && hl == b) {
          r.photoId = l.photoId;
          out.add(r);
        } else {
          out.add(l);
        }
        newMap[id] = hr!;
      } else if (l != null) {
        if (!(b != null && hl == b)) out.add(l); // else deleted elsewhere
      } else if (r != null) {
        if (!(b != null && hr == b)) out.add(r); // else deleted here: the push removes it
        newMap[id] = hr!;
      }
    }
    out.sort((a, b) => a.loggedAt - b.loggedAt);
    store.meals = out;

    final localHash = _hash(_settingsOut());
    if (doc == null) {
      if (foreign) {
        store.goals = Map.of(defaultGoals);
        store.profile = Map.of(defaultProfile);
        store.myFoods = [];
        store.water = {};
        store.weights = {};
        store.goalsWeightKg = null;
      }
      _meta.settingsHash = '';
      _meta.settingsAt = 0;
    } else if (foreign || _meta.owner == null) {
      _applyRemoteSettings(doc, !foreign);
      _meta.settingsHash = _hash(_settingsOut());
      _meta.settingsAt = (doc['updatedAt'] as num? ?? 0).toInt();
    } else if (localHash == _meta.settingsHash && (doc['updatedAt'] as num? ?? 0) > _meta.settingsAt) {
      _applyRemoteSettings(doc, false);
      _meta.settingsHash = _hash(_settingsOut());
      _meta.settingsAt = (doc['updatedAt'] as num? ?? 0).toInt();
    }
    _meta.owner = uid;
    _meta.map = newMap;
    await _saveMeta();
    _saveApplied();
  }

  void _saveApplied() {
    _applying = true;
    try {
      store.save();
    } finally {
      _applying = false;
    }
  }

  void _listen(String uid) {
    _subs.add(_userRef(uid).collection('meals').snapshots().listen((snap) {
      var changed = false;
      for (final ch in snap.docChanges) {
        if (ch.doc.metadata.hasPendingWrites) continue; // our own write coming back
        final id = ch.doc.id;
        final i = store.meals.indexWhere((m) => m.id == id);
        if (ch.type == DocumentChangeType.removed) {
          if (i >= 0) {
            store.meals.removeAt(i);
            changed = true;
          }
          _meta.map.remove(id);
          continue;
        }
        final m = _remoteMeal(id, ch.doc.data());
        if (m == null) continue;
        final h = _mealHash(m);
        if (i < 0) {
          store.meals.add(m);
          changed = true;
          _meta.map[id] = h;
        } else if (_mealHash(store.meals[i]) == h) {
          _meta.map[id] = h;
        } else if (_meta.map[id] == null || _mealHash(store.meals[i]) == _meta.map[id]) {
          m.photoId = store.meals[i].photoId;
          store.meals[i] = m;
          changed = true;
          _meta.map[id] = h;
        }
      }
      if (changed) {
        _saveMeta();
        _saveApplied();
      }
    }, onError: (Object e) => debugPrint('SaviorFuel meals listener $e')));

    _subs.add(_userRef(uid).snapshots().listen((d) {
      final rs = d.data();
      if (d.metadata.hasPendingWrites || rs == null) return;
      final at = (rs['updatedAt'] as num? ?? 0).toInt();
      if (at <= _meta.settingsAt) return;
      if (_hash(_settingsOut()) != _meta.settingsHash) return; // unsent local edits win
      _applyRemoteSettings(rs, true);
      _meta.settingsHash = _hash(_settingsOut());
      _meta.settingsAt = at;
      _saveMeta();
      _saveApplied();
    }, onError: (Object e) => debugPrint('SaviorFuel settings listener $e')));
  }

  void schedule() {
    if (user == null || _applying) return;
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(milliseconds: 1500), flush);
  }

  /// Push whatever differs from what the cloud last confirmed.
  Future<void> flush() async {
    final u = user;
    if (u == null) return;
    if (_pushing) {
      _again = true;
      return;
    }
    final cur = {for (final m in store.meals) m.id: _mealHash(m)};
    final upserts = store.meals.where((m) => _meta.map[m.id] != cur[m.id]).toList();
    final removed = _meta.map.keys.where((id) => !cur.containsKey(id)).toList();
    final sOut = jsonDecode(jsonEncode(_settingsOut())) as Map<String, dynamic>;
    final sHash = _hash(sOut);
    final sChanged = sHash != _meta.settingsHash;
    if (upserts.isEmpty && removed.isEmpty && !sChanged) {
      _set('synced');
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final ref = _userRef(u.uid);
    final ops = <void Function(WriteBatch)>[
      if (sChanged) (b) => b.set(ref, {...sOut, 'updatedAt': now}),
      for (final m in upserts) (b) => b.set(ref.collection('meals').doc(m.id), m.toJson(withPhoto: false)),
      for (final id in removed) (b) => b.delete(ref.collection('meals').doc(id)),
    ];
    _pushing = true;
    _set('syncing');
    try {
      for (var i = 0; i < ops.length; i += 400) {
        final batch = FirebaseFirestore.instance.batch();
        for (final op in ops.skip(i).take(400)) {
          op(batch);
        }
        await batch.commit().timeout(const Duration(seconds: 20));
      }
      for (final m in upserts) {
        _meta.map[m.id] = cur[m.id]!;
      }
      for (final id in removed) {
        _meta.map.remove(id);
      }
      if (sChanged) {
        _meta.settingsHash = sHash;
        _meta.settingsAt = now;
      }
      _meta.lastAt = DateTime.now().millisecondsSinceEpoch;
      await _saveMeta();
      _set('synced');
    } catch (e) {
      debugPrint('SaviorFuel sync push failed $e');
      _set((e is TimeoutException || (e is FirebaseException && e.code == 'unavailable')) ? 'offline' : 'error');
    } finally {
      _pushing = false;
      if (_again) {
        _again = false;
        schedule();
      }
    }
  }

  Future<void> syncNow() async {
    final u = user;
    if (u == null) return;
    await flush();
    await _start(u);
  }

  // ---- sign in / out ----
  static String message(Object e) {
    if (e is GoogleSignInException) {
      final why = (e.description ?? '').trim();
      final tail = why.isEmpty ? '' : ' $why';
      return e.code == GoogleSignInExceptionCode.canceled
          ? 'Google sign-in didn’t finish (cancelled).$tail Try again.'
          : 'Google sign-in failed (${e.code.name}).$tail Try again.';
    }
    final code = e is FirebaseException ? e.code : '';
    switch (code) {
      case 'email-already-in-use':
        return 'That email already has an account. Try signing in.';
      case 'invalid-email':
        return 'Enter a valid email address.';
      case 'weak-password':
        return 'Password must be at least 6 characters.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email or password.';
      case 'too-many-requests':
        return 'Too many tries. Wait a bit and try again.';
      case 'network-request-failed':
        return 'No connection. Check your internet and try again.';
      case 'operation-not-allowed':
        return 'This sign-in method isn’t switched on in Firebase yet.';
      default:
        return 'Something went wrong (${code.isEmpty ? 'unknown' : code}). Try again.';
    }
  }

  void _needReady() {
    if (!ready) throw FirebaseException(plugin: 'auth', code: 'not-available');
  }

  Future<AuthCredential> _googleCredential() async {
    final g = GoogleSignIn.instance;
    if (!_googleReady) {
      await g.initialize(serverClientId: googleServerClientId);
      _googleReady = true;
    }
    final account = await g.authenticate();
    return GoogleAuthProvider.credential(idToken: account.authentication.idToken);
  }

  Future<void> signInGoogle() async {
    _needReady();
    await FirebaseAuth.instance.signInWithCredential(await _googleCredential());
  }

  Future<void> signInEmail(String email, String password, {required bool create}) async {
    _needReady();
    final a = FirebaseAuth.instance;
    if (create) {
      await a.createUserWithEmailAndPassword(email: email, password: password);
    } else {
      await a.signInWithEmailAndPassword(email: email, password: password);
    }
  }

  Future<void> resetPassword(String email) async {
    _needReady();
    await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
  }

  Future<void> signOut() async {
    await FirebaseAuth.instance.signOut();
    if (_googleReady) await GoogleSignIn.instance.signOut();
    _stop();
    user = null;
    _set('off');
    store.touch();
  }

  bool get usesGoogle => user?.providerData.any((p) => p.providerId == 'google.com') ?? false;

  /// Deletes the cloud copy and the account. The log on this phone stays.
  Future<void> deleteAccount({String? password}) async {
    final u = user!;
    final cred = usesGoogle ? await _googleCredential() : EmailAuthProvider.credential(email: u.email!, password: password ?? '');
    await u.reauthenticateWithCredential(cred);
    _stop();
    final ref = _userRef(u.uid);
    final docs = (await ref.collection('meals').get()).docs;
    for (var i = 0; i < docs.length; i += 400) {
      final batch = FirebaseFirestore.instance.batch();
      for (final d in docs.skip(i).take(400)) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }
    await ref.delete();
    await u.delete();
    _meta = _Meta();
    await _saveMeta();
    user = null;
    _set('off');
    store.touch();
  }
}

final cloud = Cloud();
