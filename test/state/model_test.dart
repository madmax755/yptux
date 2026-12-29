/// Thousands of random user actions and network faults against a model of what
/// was really studied.
///
/// `YPTUX_SEEDS=500 flutter test test/state/model_test.dart` runs more seeds,
/// `YPTUX_FIRST_SEED` moves the window.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/core/study_day.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/state/controllers.dart';
import 'package:yptux/state/timer_controller.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

/// How the real YPT might differ from the fake.
enum Variant {
  /// Stop takes the client's figures; a start records what was running.
  plain,

  /// A start forgets what was running instead of recording it.
  replaceForgets,

  /// Day logs carry no running state, so a session YPT is still timing after
  /// an unanswered start cannot be told from none: only loss is checked.
  noStatus,

  /// Day logs trail the server by up to a minute.
  lagging,

  /// Stop ignores `startedAt` and `study_ms` in favour of its own clock.
  ownClock,

  /// Stopping when nothing runs is refused.
  refusesIdleStop,

  /// Day logs do not name the running subject.
  nameless,
}

typedef _State = ({
  List<StudySession> sessions,
  ({String subject, DateTime since})? active,
  DateTime? stopped,
});

class _Server extends FakeApi {
  _Server(super.now, this.variant);

  final Variant variant;
  final _past = <(DateTime, _State)>[];
  Duration lag = Duration.zero;

  Subject _named(String title) => subjects.firstWhere((s) => s.title == title);

  void _remember() => _past.add((
    now(),
    (sessions: [...sessions], active: active, stopped: lastStopped),
  ));

  @override
  void begin(Subject subject) {
    final running = active;
    if (running != null && variant != Variant.replaceForgets) {
      addSession(
        _named(running.subject),
        running.since,
        now().difference(running.since),
      );
      lastStopped = now();
    }
    super.begin(subject);
    _remember();
  }

  @override
  void finish(Subject subject, DateTime start, Duration studied) {
    final running = active;
    if (running == null) {
      if (variant == Variant.refusesIdleStop) throw rejectedError;
      return;
    }
    if (variant == Variant.ownClock) {
      super.finish(
        _named(running.subject),
        running.since,
        now().difference(running.since),
      );
    } else {
      super.finish(_named(running.subject), start, studied);
    }
    _remember();
  }

  @override
  void record(Subject subject, DateTime start, Duration studied) {
    super.record(subject, start, studied);
    _remember();
  }

  @override
  DayLog log(String date) {
    final current = super.log(date);
    if (variant == Variant.noStatus) {
      return DayLog(
        date: date,
        total: current.total,
        subjects: current.subjects,
        sessions: current.sessions,
      );
    }
    if (variant == Variant.nameless) {
      return DayLog(
        date: date,
        total: current.total,
        subjects: current.subjects,
        sessions: current.sessions,
        isStudying: current.isStudying,
        activeSince: current.activeSince,
        lastStoppedAt: current.lastStoppedAt,
      );
    }
    if (variant != Variant.lagging || lag == Duration.zero) return current;
    final then = now().subtract(lag);
    final old = _past.lastWhere(
      (p) => !p.$1.isAfter(then),
      orElse: () => (then, (sessions: [], active: null, stopped: null)),
    );
    final live = (sessions: [...sessions], a: active, stopped: lastStopped);
    _swap(old.$2.sessions, old.$2.active, old.$2.stopped);
    final result = super.log(date);
    _swap(live.sessions, live.a, live.stopped);
    return result;
  }

  void _swap(
    List<StudySession> s,
    ({String subject, DateTime since})? a,
    DateTime? stopped,
  ) {
    sessions
      ..clear()
      ..addAll(s);
    active = a;
    lastStopped = stopped;
  }
}

/// A stretch the user really studied; [end] is null while it lasts.
class _Stretch {
  _Stretch(this.subject, this.start);

  final Subject subject;
  final DateTime start;
  DateTime? end;
}

class _Run {
  _Run(this.seed, this.variant, FakeAsync async)
    : random = Random(seed),
      h = Harness(
        async,
        // Close enough to 05:00 for some runs to cross it.
        at: DateTime(2026, 3, 10, seed.isEven ? 12 : 3, 30),
        server: (now) => _Server(now, variant),
      );

  final int seed;
  final Variant variant;
  final Random random;
  final Harness h;
  final stretches = <_Stretch>[];
  final history = <String>[];

  /// What a paused timer would resume.
  Subject? paused;
  Duration _shown = Duration.zero;
  String _day = '';

  _Server get server => h.api as _Server;
  _Stretch? get open => stretches.isNotEmpty && stretches.last.end == null
      ? stretches.last
      : null;

  void boot() {
    h.boot();
    h.auth.addListener(_onAuth);
    _onAuth();
  }

  /// Expired or signed out: the timer stops there.
  void _onAuth() {
    if (h.auth.phase != AuthPhase.signedOut) return;
    _end();
    paused = null;
  }

  void _begin(Subject subject) {
    stretches.add(_Stretch(subject, h.now()));
    paused = null;
  }

  void _end() => open?.end = h.now();

  static const _methods = [
    'startStudy',
    'stopStudy',
    'recordSession',
    'dayLog',
  ];

  void disturb() {
    final method = _methods[random.nextInt(_methods.length)];
    switch (random.nextInt(14)) {
      case 0:
        server.offline = true;
        history.add('offline');
      case 1 || 2 || 3 || 4:
        server.offline = false;
      case 5:
        server.failures[method] = [offlineError];
        history.add('lose request $method');
      case 6:
        server.loseResponse.add(method);
        history.add('lose response $method');
      case 7:
        server.failures[method] = [rejectedError];
        history.add('reject $method');
      case 8:
        if (server.gates.containsKey(method)) break;
        final gate = server.gates[method] = Completer<void>();
        final delay = Duration(seconds: 1 + random.nextInt(12));
        Timer(delay, () {
          if (server.gates[method] == gate) server.gates.remove(method);
          gate.complete();
        });
        history.add('slow $method ${delay.inSeconds}s');
      case 9:
        server.lag = Duration(seconds: random.nextInt(60));
      case 10:
        if (random.nextInt(4) == 0) {
          server.failures[method] = [authError];
          history.add('expire on $method');
        }
      default:
    }
  }

  void act() {
    final timer = h.timer;
    final signedOut = h.auth.phase == AuthPhase.signedOut;
    final subject = random.nextBool() ? maths : art;
    final choice = random.nextInt(10);
    if (signedOut) {
      if (choice < 7) {
        history.add('sign in');
        server.offline = false;
        server.failures.remove('signIn');
        h.auth.signIn('a@b.c', 'x');
        paused = null;
      }
      return;
    }
    switch (choice) {
      case 0 || 1:
        history.add('start ${subject.title}');
        if (open?.subject.id != subject.id) {
          _end();
          _begin(subject);
        }
        timer.start(subject);
      case 2:
        history.add('pause');
        if (open case final running?) paused = running.subject;
        _end();
        timer.pause();
      case 3:
        history.add('resume');
        if (paused case final waiting?) _begin(waiting);
        timer.resume();
      case 4:
        history.add('stop');
        _end();
        paused = null;
        timer.stop();
      case 5:
        history.add('toggle');
        if (open case final running?) {
          paused = running.subject;
          _end();
        } else if (paused case final waiting?) {
          _begin(waiting);
        } else if (timer.lastUsed case final last?) {
          _begin(last);
        }
        timer.toggle();
      case 6:
        final gap = Duration(seconds: random.nextInt(600));
        history.add('relaunch after ${gap.inSeconds}s');
        h.shutdown();
        h.elapse(gap);
        boot();
      case 7:
        history.add('sleep');
        if (open case final running?) paused = running.subject;
        _end();
        timer.handleSleep();
        h.flush();
        h.elapse(Duration(minutes: random.nextInt(30)));
        h.timer.handleWake();
      case 8:
        if (random.nextInt(3) != 0) return;
        history.add('sign out');
        _end();
        paused = null;
        h.auth.signOut();
      default:
    }
  }

  void pass() {
    // Never two actions in one millisecond, which names a slice.
    h.elapse(const Duration(milliseconds: 1));
    final d = switch (random.nextInt(8)) {
      0 || 1 => Duration(milliseconds: random.nextInt(1500)),
      2 || 3 => Duration(seconds: random.nextInt(30)),
      4 || 5 || 6 => Duration(seconds: 30 + random.nextInt(400)),
      _ => Duration(minutes: random.nextInt(50)),
    };
    h.elapse(d);
    h.flush();
    history.add('+${d.inSeconds}s');
  }

  Duration get truthToday {
    final today = StudyDay.of(h.now());
    return stretches
        .where((s) => StudyDay.of(s.start) == today)
        .fold(
          Duration.zero,
          (sum, s) => sum + (s.end ?? h.now()).difference(s.start),
        );
  }

  /// The server may end up with more than was studied, beyond the client's
  /// power to correct.
  bool get serverMayAdd =>
      variant == Variant.ownClock || variant == Variant.noStatus;

  void checkScreen() {
    if (h.auth.phase != AuthPhase.signedIn) return;
    expect(
      h.timer.phase,
      open != null
          ? TimerPhase.running
          : paused != null
          ? TimerPhase.paused
          : TimerPhase.idle,
      reason: 'phase',
    );
    final day = StudyDay.of(h.now());
    // Totals catch up with the date on the next tick, or poll when idle.
    final justBefore = h.now().subtract(TimerControllerImpl.pollInterval);
    if (day != _day || day != StudyDay.of(justBefore)) {
      _day = day;
      _shown = Duration.zero;
      return;
    }
    if (h.timer.loading) return;
    final shown = h.timer.todayTotal;
    final slack = Duration(seconds: 90 + stretches.length * 2);
    if (variant == Variant.plain) {
      expect(
        (shown - truthToday).abs(),
        lessThan(slack),
        reason: 'today shows $shown, studied $truthToday',
      );
      expect(
        shown,
        greaterThanOrEqualTo(_shown - slack),
        reason: 'today dropped from $_shown to $shown',
      );
    }
    _shown = shown;
  }

  void settle() {
    server
      ..offline = false
      ..lag = Duration.zero
      ..failures.clear()
      ..loseResponse.clear();
    h.elapse(const Duration(seconds: 30));
    server.gates.clear();
    if (h.auth.phase == AuthPhase.signedOut) {
      h.auth.signIn('a@b.c', 'x');
      h.flush();
    }
    _end();
    paused = null;
    h.timer.stop();
    h.flush();
    for (var i = 0; i < 3; i++) {
      h.elapse(const Duration(minutes: 6));
      h.sync.syncNow();
      h.flush();
    }
    h.timer.refresh();
    h.flush();
  }

  void checkServer() {
    expect(h.sync.pending, 0, reason: 'unsent time left');
    final slack = Duration(seconds: 5 + stretches.length * 2);
    for (final subject in [maths, art]) {
      final studied = stretches
          .where((s) => s.subject.id == subject.id)
          .fold(Duration.zero, (sum, s) => sum + s.end!.difference(s.start));
      final recorded = server.sessions
          .where((s) => s.subject == subject.title)
          .fold(Duration.zero, (sum, s) => sum + s.duration);
      final reason = '${subject.title}: recorded $recorded, studied $studied';
      expect(recorded, greaterThan(studied - slack), reason: 'lost. $reason');
      if (!serverMayAdd) {
        expect(recorded, lessThan(studied + slack), reason: 'extra. $reason');
      }
    }
    if (serverMayAdd) return;
    final long = [
      for (final s in server.sessions)
        if (s.duration > const Duration(seconds: 5)) s,
    ];
    for (final a in long) {
      bool near(String subject, DateTime start) =>
          subject == a.subject &&
          start.difference(a.start).abs() < const Duration(seconds: 2);
      // Two real stretches can begin that close; more records than that not.
      // One alone may carry the server's own, later, start.
      expect(
        long.where((b) => near(b.subject, b.start)).length,
        lessThanOrEqualTo(
          max(1, stretches.where((s) => near(s.subject.title, s.start)).length),
        ),
        reason: 'recorded twice: ${a.subject} at ${a.start}',
      );
    }
  }
}

/// Seeds that once found a bug the first few do not.
const _foundBugs = {
  Variant.plain: [12, 15, 25, 29],
  Variant.lagging: [23, 38, 444, 636, 712, 953],
};

void main() {
  final env = Platform.environment;
  final seeds = int.parse(env['YPTUX_SEEDS'] ?? '10');
  final first = int.parse(env['YPTUX_FIRST_SEED'] ?? '0');

  for (final variant in Variant.values) {
    test('random sessions, ${variant.name}', () {
      for (final seed in {
        for (var i = 0; i < seeds; i++) first + i,
        ...?_foundBugs[variant],
      }) {
        fakeAsync((async) {
          final run = _Run(seed, variant, async);
          try {
            run.boot();
            for (var step = 0; step < 60; step++) {
              run.disturb();
              run.act();
              run.h.flush();
              run.checkScreen();
              run.pass();
              run.checkScreen();
            }
            run.settle();
            run.checkServer();
            run.h.shutdown();
            async.flushMicrotasks();
          } catch (_) {
            // ignore: avoid_print
            print(
              'seed $seed, ${variant.name}\n${run.history.join('\n')}\n'
              'server: ${[for (final s in run.server.sessions) '${s.subject} ${s.start} ${s.duration}']}\n'
              'truth: ${[for (final s in run.stretches) '${s.subject.title} ${s.start} ${s.end?.difference(s.start)}']}',
            );
            rethrow;
          }
        });
      }
    }, timeout: Timeout.none);
  }
}
