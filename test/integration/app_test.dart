/// Every controller together, over real HTTP against the fake YPT and real
/// files, with the wall clock moved by hand.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:yptux/data/http_ypt_api.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/state/auth_controller.dart';
import 'package:yptux/state/controllers.dart';
import 'package:yptux/state/groups_controller.dart';
import 'package:yptux/state/planner_controller.dart';
import 'package:yptux/state/settings_controller.dart';
import 'package:yptux/state/stats_controller.dart';
import 'package:yptux/state/sync_controller.dart';
import 'package:yptux/state/timer_controller.dart';
import 'package:yptux/storage/json_store.dart';

import '../../tool/fake_server.dart';
import '../state/support/harness.dart' show MemorySecrets;

/// One launch of the app.
class _App {
  _App(Directory dir, Uri server, this.secrets, DateTime Function() now) {
    FileJsonStore store(String name) =>
        FileJsonStore(File(p.join(dir.path, name)));
    api = HttpYptApi(baseUri: server, clock: now);
    auth = AuthControllerImpl(
      api: api,
      secrets: secrets,
      accountCache: store('account.json'),
      googleConfig: store('google.json'),
      environment: const {},
    );
    settings = SettingsControllerImpl(store: store('settings.json'));
    sync = SyncControllerImpl(
      auth: auth,
      api: api,
      store: store('queue.json'),
      settings: settings,
      now: now,
    );
    timer = TimerControllerImpl(
      auth: auth,
      sync: sync,
      api: api,
      sessionStore: store('session.json'),
      settings: settings,
      now: now,
    );
    stats = StatsControllerImpl(
      auth: auth,
      api: api,
      timer: timer,
      settings: settings,
      now: now,
    );
    groups = GroupsControllerImpl(
      auth: auth,
      api: api,
      store: store('groups.json'),
    );
    planner = PlannerControllerImpl(
      auth: auth,
      api: api,
      settings: settings,
      now: now,
    );
  }

  final MemorySecrets secrets;
  late final HttpYptApi api;
  late final AuthControllerImpl auth;
  late final SettingsControllerImpl settings;
  late final SyncControllerImpl sync;
  late final TimerControllerImpl timer;
  late final StatsControllerImpl stats;
  late final GroupsControllerImpl groups;
  late final PlannerControllerImpl planner;

  /// Lets requests, disk writes and their follow-ups finish.
  Future<void> settle() async {
    var quiet = 0;
    while (quiet < 5) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      quiet = sync.syncing || timer.loading ? 0 : quiet + 1;
    }
  }

  Subject subject(String title) =>
      timer.subjects.firstWhere((s) => s.title == title);

  void dispose() {
    timer.dispose();
    stats.dispose();
    groups.dispose();
    planner.dispose();
    sync.dispose();
    auth.dispose();
    api.close();
  }
}

void main() {
  late Directory dir;
  late FakeYptServer server;
  late Uri uri;
  late MemorySecrets secrets;
  late DateTime clock;
  _App? app;

  DateTime now() => clock;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('yptux_it');
    clock = DateTime(2026, 3, 10, 12);
    server = FakeYptServer(empty: false, clock: now);
    uri = await server.start();
    secrets = MemorySecrets();
  });

  tearDown(() async {
    app?.dispose();
    app = null;
    await server.stop();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await dir.delete(recursive: true);
  });

  Future<void> control(String name, [Object body = const {}]) =>
      http.post(uri.resolve('/__fake/$name'), body: jsonEncode(body));

  Future<_App> launch() async {
    app?.dispose();
    final next = app = _App(dir, uri, secrets, now);
    await next.settings.load();
    await next.auth.restore();
    await next.settle();
    return next;
  }

  Future<_App> signedIn() async {
    final a = await launch();
    await a.auth.signIn('demo@example.com', 'demo');
    await a.settle();
    return a;
  }

  void pass(Duration d) => clock = clock.add(d);

  /// Server time recorded since the test began, per subject.
  Future<Map<String, int>> recorded(_App a) async {
    final log = await a.api.dayLog('2026-03-10');
    final result = <String, int>{};
    for (final s in log.sessions) {
      if (s.start.isBefore(DateTime(2026, 3, 10, 12))) continue;
      result[s.subject] = (result[s.subject] ?? 0) + s.duration.inMinutes;
    }
    return result;
  }

  Future<void> expectTotal(_App a, Duration base, int minutes) async {
    await a.timer.refresh();
    await a.settle();
    expect((a.timer.todayTotal - base).inMinutes, minutes);
  }

  test('start, switch, pause, resume, stop', () async {
    final a = await signedIn();
    final base = a.timer.todayTotal;

    await a.timer.start(a.subject('Physics'));
    pass(const Duration(minutes: 10));
    await a.timer.start(a.subject('English'));
    pass(const Duration(minutes: 5));
    await a.timer.pause();
    pass(const Duration(minutes: 3));
    await a.timer.resume();
    pass(const Duration(minutes: 2));
    await a.timer.stop();
    await a.settle();

    // The stop's reply carries no colours of its own.
    expect(a.timer.todaySessions.map((s) => s.color), everyElement(isNotNull));
    expect(await recorded(a), {'Physics': 10, 'English': 7});
    await expectTotal(a, base, 17);
    expect(a.sync.pending, 0);
  });

  test('a network drop and recovery', () async {
    final a = await signedIn();
    final base = a.timer.todayTotal;

    await control('fail', {'mode': 'drop'});
    await a.timer.start(a.subject('Physics'));
    pass(const Duration(minutes: 10));
    await a.timer.start(a.subject('English'));
    pass(const Duration(minutes: 5));
    await a.timer.stop();
    await a.settle();
    expect(a.sync.pending, 2);
    expect((a.timer.todayTotal - base).inMinutes, 15);
    expect(a.auth.phase, AuthPhase.signedIn);

    await control('fail', {'mode': 'none'});
    pass(const Duration(minutes: 2));
    await a.sync.syncNow();
    await a.settle();
    expect(await recorded(a), {'Physics': 10, 'English': 5});
    await expectTotal(a, base, 15);
  });

  test('auth expiry with unsent time, then signing in again', () async {
    final a = await signedIn();
    final base = a.timer.todayTotal;

    await a.timer.start(a.subject('Physics'));
    pass(const Duration(minutes: 10));
    await control('fail', {'mode': 'auth'});
    await a.timer.stop();
    await a.settle();
    expect(a.auth.phase, AuthPhase.signedOut);
    expect(a.timer.phase, TimerPhase.idle);

    await control('fail', {'mode': 'none'});
    pass(const Duration(minutes: 30));
    await a.auth.signIn('demo@example.com', 'demo');
    await a.settle();
    expect(await recorded(a), {'Physics': 10});
    await expectTotal(a, base, 10);
    expect(a.timer.phase, TimerPhase.idle);
  });

  test('remote start and stop', () async {
    final a = await signedIn();
    final base = a.timer.todayTotal;

    await control('remote-start', {'subject': 'Physics'});
    pass(const Duration(minutes: 5));
    await a.timer.refresh();
    await a.settle();
    expect(a.timer.phase, TimerPhase.running);
    expect(a.timer.startedElsewhere, true);

    pass(const Duration(minutes: 5));
    await control('remote-stop');
    await a.timer.refresh();
    await a.settle();
    expect(a.timer.phase, TimerPhase.idle);
    await expectTotal(a, base, 10);

    await a.timer.start(a.subject('English'));
    pass(const Duration(minutes: 4));
    await a.timer.refresh();
    await a.settle();
    await control('remote-stop');
    await a.timer.refresh();
    await a.settle();
    expect(a.timer.phase, TimerPhase.idle);
    await expectTotal(a, base, 14);
  });

  test('a remote start stopped here is recorded once', () async {
    final a = await signedIn();
    final base = a.timer.todayTotal;
    await control('remote-start', {'subject': 'Physics'});
    pass(const Duration(minutes: 8));
    await a.timer.refresh();
    await a.settle();
    await a.timer.stop();
    await a.settle();
    await expectTotal(a, base, 8);
    expect((await recorded(a)).values, [8]);
  });

  test('relaunch while running, online and offline', () async {
    var a = await signedIn();
    final base = a.timer.todayTotal;
    await a.timer.start(a.subject('Physics'));
    pass(const Duration(minutes: 10));

    a = await launch();
    expect(a.timer.phase, TimerPhase.running);
    pass(const Duration(minutes: 5));
    await a.timer.stop();
    await a.settle();
    expect(await recorded(a), {'Physics': 15});
    await expectTotal(a, base, 15);

    await control('fail', {'mode': '500'});
    a = await launch();
    expect(a.auth.phase, AuthPhase.signedIn);
    // Offline, the cached day plus what this machine knows it sent.
    expect((a.timer.todayTotal - base).inMinutes, 15);
  });

  test('a crash found hours later ends where the app was last seen', () async {
    var a = await signedIn();
    final base = a.timer.todayTotal;
    await a.timer.start(a.subject('Physics'));
    pass(const Duration(hours: 3));
    a = await launch();
    expect(a.timer.phase, TimerPhase.paused);
    expect(a.sync.pending, 0);
    await expectTotal(a, base, 0);
  });

  test('a subject renamed while running is recorded once', () async {
    final a = await signedIn();
    final physics = a.subject('Physics');
    await a.timer.start(physics);
    pass(const Duration(minutes: 10));
    await a.timer.updateSubject(physics.copyWith(title: 'Mechanics'));
    expect(a.timer.active!.title, 'Mechanics');
    await a.timer.stop();
    await a.settle();
    // The fake's sessions keep the name they were made with.
    expect(await recorded(a), {'Physics': 10});
    expect(a.sync.pending, 0);
  });

  test('the day rolls over at 05:00', () async {
    // The night after the seeded history, so the day is otherwise empty.
    clock = DateTime(2026, 3, 11, 4, 50);
    final a = await signedIn();
    final base = a.timer.todayTotal;
    await a.timer.start(a.subject('Physics'));
    pass(const Duration(minutes: 5));
    await a.timer.stop();
    await a.settle();
    expect((a.timer.todayTotal - base).inMinutes, 5);

    pass(const Duration(minutes: 10));
    await expectTotal(a, Duration.zero, 0);
    await a.timer.start(a.subject('English'));
    pass(const Duration(minutes: 3));
    await a.timer.stop();
    await a.settle();
    await expectTotal(a, Duration.zero, 3);
  });

  test('pomodoro pauses into the break and resumes', () async {
    final a = await signedIn();
    final base = a.timer.todayTotal;
    a.timer.pomodoroEnabled = true;
    await a.timer.start(a.subject('Physics'));
    pass(const Duration(minutes: 26));
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await a.settle();
    expect(a.timer.phase, TimerPhase.paused);
    expect(a.timer.pomodoroPhase, PomodoroPhase.shortBreak);
    await expectTotal(a, base, 25);

    await a.timer.skipPomodoroPhase();
    expect(a.timer.phase, TimerPhase.running);
    pass(const Duration(minutes: 5));
    await a.timer.stop();
    await a.settle();
    await expectTotal(a, base, 30);
  });

  test('stats, groups and the planner load', () async {
    final a = await signedIn();

    await a.stats.load();
    expect(a.stats.error, isNull);
    expect(a.stats.history, hasLength(182));
    expect(a.stats.streak, greaterThan(0));
    expect(a.stats.day, isNotNull);
    expect(a.stats.ranking, isNotEmpty);
    for (final period in RankPeriod.values) {
      await a.stats.selectRankPeriod(period);
      expect(a.stats.ranking, isNotEmpty);
    }

    await a.groups.load();
    expect(a.groups.error, isNull);
    expect(a.groups.members, isNotEmpty);
    await a.groups.select(a.groups.groups.last);
    await a.groups.showRanking(RankPeriod.week);
    expect(a.groups.ranking, isNotEmpty);

    await a.planner.load();
    expect(a.planner.error, isNull);
    expect(a.planner.dDays, hasLength(2));
    expect(a.planner.todos, hasLength(3));
    await a.planner.addTodo('More');
    expect(a.planner.todos, hasLength(4));
    await a.planner.toggleTodo(a.planner.todos.last);
    await a.planner.removeTodo(a.planner.todos.last);
    await a.planner.addDDay('Trip', DateTime(2026, 4, 1), 0xFF112233);
    expect(a.planner.dDays, hasLength(3));
    expect(a.planner.dDays.last.color, 0xFF112233);
    expect(a.planner.error, isNull);
  });
}
