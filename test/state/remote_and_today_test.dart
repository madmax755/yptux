import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/state/controllers.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

void main() {
  group('remote sessions', () {
    fakeTest('adopts one started on the phone', (h) {
      h.boot();
      h.api.active = (subject: ' maths ', since: h.now());
      h.elapse(seconds(60));

      expect(h.timer.phase, TimerPhase.running);
      expect(h.timer.startedElsewhere, true);
      expect(h.timer.active!.id, maths.id);
      expect(h.timer.elapsed, seconds(60));
      expect(h.api.writes, isEmpty);

      h.timer.stop();
      h.flush();
      expect(h.api.writes, ['stopStudy Maths']);
      expect(h.serverTotal, seconds(60));
    });

    fakeTest('adopts while paused', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(5));
      h.timer.pause();
      h.elapse(minutes(2));
      h.api.active = (subject: 'Art', since: h.now());
      h.elapse(minutes(1));

      expect(h.timer.phase, TimerPhase.running);
      expect(h.timer.active!.title, 'Art');
      expect(h.timer.startedElsewhere, true);
    });

    fakeTest('stops without sending when stopped on the phone', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(3));
      h.api
        ..addSession(maths, h.api.active!.since, minutes(3))
        ..active = null
        ..lastStopped = h.now();
      h.elapse(minutes(1));

      expect(h.timer.phase, TimerPhase.idle);
      expect(h.api.writes, ['startStudy Maths']);
      expect(h.timer.todayTotal, minutes(3));
    });

    fakeTest('a log lagging behind the start does not stop the timer', (h) {
      h.boot();
      h.api.staleLog = (date) => DayLog(date: date);
      h.timer.start(maths);
      h.elapse(minutes(5));
      expect(h.timer.phase, TimerPhase.running);
      expect(h.timer.todayTotal, minutes(5));
    });

    fakeTest('an earlier stop time does not stop the timer', (h) {
      h.boot();
      final before = h.now();
      h.elapse(minutes(1));
      h.api.staleLog = (date) => DayLog(date: date, lastStoppedAt: before);
      h.timer.start(maths);
      h.elapse(minutes(5));
      expect(h.timer.phase, TimerPhase.running);
    });

    fakeTest('a session YPT never saw is not stopped remotely', (h) {
      h.boot();
      h.api.failures['startStudy'] = [offlineError];
      h.timer.start(maths);
      h.api.lastStopped = h.now().add(minutes(1));
      h.elapse(minutes(5));
      expect(h.timer.phase, TimerPhase.running);
    });

    fakeTest('a log lagging behind a stop does not revive the session', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(5));
      final stale = h.api.log('2026-03-10');
      h.api.staleLog = (_) => stale;
      h.timer.stop();
      h.elapse(minutes(3));

      expect(h.timer.phase, TimerPhase.idle);
      expect(h.timer.todayTotal, minutes(5));
    });

    fakeTest('follows a switch made on the phone', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(2));
      h.api
        ..addSession(maths, h.api.active!.since, minutes(2))
        ..lastStopped = h.now()
        ..active = (subject: 'Art', since: h.now());
      h.elapse(minutes(1));

      expect(h.timer.active!.title, 'Art');
      expect(h.timer.startedElsewhere, true);
      expect(h.api.writes, ['startStudy Maths']);
    });

    fakeTest('after the rollover, silence does not stop the timer', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(12));
      h.api.staleLog = (date) => DayLog(date: date);
      h.elapse(minutes(20));
      expect(h.timer.phase, TimerPhase.running);
    }, at: DateTime(2026, 3, 10, 4, 50));
  });

  group("today's numbers", () {
    /// Records every total the UI could have painted.
    List<Duration> watchTotals(Harness h) {
      final seen = <Duration>[];
      h.timer.addListener(() => seen.add(h.timer.todayTotal));
      return seen;
    }

    fakeTest('add server, queued and live time once', (h) {
      h.api.addSession(maths, DateTime(2026, 3, 10, 8), minutes(30));
      h.boot();
      expect(h.timer.todayTotal, minutes(30));
      h.api.offline = true;
      h.timer.start(art);
      h.elapse(minutes(10));
      h.timer.pause();
      h.elapse(minutes(1));
      h.timer.resume();
      h.elapse(minutes(5));

      expect(h.timer.todayTotal, minutes(45));
      expect(h.timer.todayFor(art), minutes(15));
      expect(h.timer.todayBySubject.map((s) => s.title), ['Maths', 'Art']);
      expect(h.timer.todaySessions, hasLength(3));
    });

    fakeTest('do not dip or jump across a stop and the refresh', (h) {
      h.api.addSession(maths, DateTime(2026, 3, 10, 8), minutes(30));
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      final totals = watchTotals(h);
      h.timer.stop();
      h.flush();
      h.timer.refresh();
      h.flush();

      expect(totals, everyElement(minutes(40)));
      expect(h.timer.todaySessions, hasLength(2));
    });

    fakeTest('stay right while the log lags after a stop', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      h.timer.pause();
      h.flush();
      final empty = h.api.log('1999-01-01');
      h.api.staleLog = (_) =>
          DayLog(date: '2026-03-10', sessions: empty.sessions);
      h.timer.refresh();
      h.flush();
      expect(h.timer.todayTotal, minutes(10));

      h.api.staleLog = null;
      h.timer.refresh();
      h.flush();
      expect(h.timer.todayTotal, minutes(10));
    });

    fakeTest('accept totals that arrive without sessions', (h) {
      h.boot();
      h.api.staleLog = (date) => DayLog(date: date);
      h.timer.refresh();
      h.flush();
      h.timer.start(maths);
      h.elapse(minutes(10));
      h.timer.pause();
      h.elapse(minutes(1));
      h.timer.resume();
      h.elapse(minutes(5));
      h.timer.stop();
      h.api.staleLog = (date) => DayLog(
        date: date,
        total: minutes(15),
        subjects: [SubjectTotal(title: 'Maths', duration: minutes(15))],
      );
      h.timer.refresh();
      h.flush();

      expect(h.timer.todayTotal, minutes(15));
    });

    fakeTest('do not count a running entry twice', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      final since = h.api.active!.since;
      h.api.addSession(maths, since, minutes(10));
      h.timer.refresh();
      h.flush();
      expect(h.timer.todayTotal, minutes(10));
      expect(h.timer.todaySessions, hasLength(1));

      final stale = h.api.log('2026-03-10');
      h.api.staleLog = (_) => stale;
      h.timer.stop();
      h.flush();
      expect(h.timer.todayTotal, minutes(10));
    });

    fakeTest('reset and refetch at the rollover', (h) {
      h.api.addSession(maths, DateTime(2026, 3, 10, 2), minutes(30));
      h.boot();
      h.api.addSession(art, DateTime(2026, 3, 10, 5), minutes(1));
      expect(h.timer.todayTotal, minutes(30));
      h.elapse(minutes(3));
      expect(h.timer.todayTotal, minutes(1));
      expect(h.api.named('dayLog').last, 'dayLog 2026-03-10');
    }, at: DateTime(2026, 3, 10, 4, 58));
  });
}
