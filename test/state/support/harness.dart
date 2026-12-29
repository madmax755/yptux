import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/platform/platform_services.dart';
import 'package:yptux/state/auth_controller.dart';
import 'package:yptux/state/controllers.dart';
import 'package:yptux/state/settings_controller.dart';
import 'package:yptux/state/sync_controller.dart';
import 'package:yptux/state/timer_controller.dart';
import 'package:yptux/storage/json_store.dart';

import 'fake_api.dart';

class MemoryStore implements JsonStore {
  String? text;
  bool full = false;
  bool unreadable = false;

  Map<String, dynamic>? get json =>
      text == null ? null : jsonDecode(text!) as Map<String, dynamic>;

  @override
  Future<Map<String, dynamic>?> read() async =>
      unreadable ? throw StateError('I/O error') : json;

  @override
  Future<void> write(Map<String, dynamic> json) async {
    if (full) throw StateError('disk full');
    text = jsonEncode(json);
  }

  @override
  Future<void> delete() async => text = null;
}

class MemorySecrets implements SecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// The app's controllers over fakes. Stores and server outlive [boot], so
/// booting again is a relaunch.
class Harness {
  Harness(
    this.async, {
    DateTime? at,
    FakeApi Function(DateTime Function())? server,
  }) : _origin = at ?? DateTime(2026, 3, 10, 12) {
    api = (server ?? FakeApi.new)(now);
    secrets.values['token'] = 'token';
  }

  final FakeAsync async;
  final DateTime _origin;

  /// Added to the wall clock to simulate jumps and suspends.
  Duration skew = Duration.zero;

  late final FakeApi api;
  final secrets = MemorySecrets();
  final accountStore = MemoryStore();
  final googleStore = MemoryStore();
  final sessionStore = MemoryStore();
  final queueStore = MemoryStore();
  final settingsStore = MemoryStore();

  late AuthControllerImpl auth;
  late SettingsControllerImpl settings;
  late SyncControllerImpl sync;
  late TimerControllerImpl timer;
  final phases = <PomodoroPhase>[];
  bool _booted = false;

  DateTime now() => _origin.add(async.elapsed).add(skew);

  void boot({bool settle = true}) {
    shutdown();
    auth = AuthControllerImpl(
      api: api,
      secrets: secrets,
      accountCache: accountStore,
      googleConfig: googleStore,
      environment: const {},
    );
    settings = SettingsControllerImpl(store: settingsStore)..load();
    async.flushMicrotasks();
    sync = SyncControllerImpl(
      auth: auth,
      api: api,
      store: queueStore,
      settings: settings,
      now: now,
    );
    timer = TimerControllerImpl(
      auth: auth,
      sync: sync,
      api: api,
      sessionStore: sessionStore,
      settings: settings,
      now: now,
      onPomodoroPhase: phases.add,
    );
    _booted = true;
    auth.restore();
    if (settle) async.flushMicrotasks();
  }

  /// Drops the process: nothing is flushed or stopped.
  void shutdown() {
    if (!_booted) return;
    _booted = false;
    timer.dispose();
    sync.dispose();
    auth.dispose();
  }

  /// For a gate that is never opened.
  Completer<void> neverCompletes() => Completer<void>();

  /// The test disposed the controllers itself.
  void forget() => _booted = false;

  void elapse(Duration duration) => async.elapse(duration);
  void flush() => async.flushMicrotasks();

  void update(Settings Function(Settings) change) {
    settings.update(change(settings.value));
    flush();
  }

  Duration get serverTotal =>
      api.sessions.fold(Duration.zero, (sum, s) => sum + s.duration);
}

/// A test under a fake clock that fails if controllers leave timers behind.
void fakeTest(
  String name,
  void Function(Harness h) body, {
  DateTime? at,
  FakeApi Function(DateTime Function())? server,
}) {
  test(name, () {
    fakeAsync((async) {
      final h = Harness(async, at: at, server: server);
      body(h);
      h.shutdown();
      async.flushMicrotasks();
      expect(async.pendingTimers, isEmpty, reason: 'timers leaked');
    });
  });
}

Duration seconds(int n) => Duration(seconds: n);
Duration minutes(int n) => Duration(minutes: n);
