import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/state/controllers.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

void main() {
  group('transitions', () {
    fakeTest('update and notify before the network answers', (h) {
      h.boot();
      final gate = h.api.gates['startStudy'] = Completer<void>();
      var notified = 0;
      h.timer.addListener(() => notified++);

      h.timer.start(maths);

      expect(h.timer.phase, TimerPhase.running);
      expect(h.timer.active!.title, 'Maths');
      expect(notified, greaterThan(0));
      h.elapse(seconds(5));
      expect(h.timer.elapsed, seconds(5));
      gate.complete();
      h.flush();
    });

    fakeTest('pause ends the slice, resume starts a new one', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      h.timer.pause();
      h.elapse(minutes(5));
      expect(h.timer.elapsed, minutes(10));
      expect(h.timer.pausedFor, minutes(5));
      expect(h.timer.todayTotal, minutes(10));

      h.timer.resume();
      h.elapse(minutes(2));
      expect(h.timer.elapsed, minutes(12));
      h.timer.stop();
      h.flush();

      expect(h.api.writes, [
        'startStudy Maths',
        'stopStudy Maths',
        'startStudy Maths',
        'stopStudy Maths',
      ]);
      expect(h.serverTotal, minutes(12));
      expect(h.timer.phase, TimerPhase.idle);
      expect(h.sync.pending, 0);
    });

    fakeTest('rapid clicks reach the server in order', (h) {
      h.boot();
      final gate = h.api.gates['startStudy'] = Completer<void>();
      h.timer.start(maths);
      h.elapse(seconds(3));
      h.timer.start(art);
      h.elapse(seconds(3));
      h.timer.stop();
      h.flush();
      expect(h.api.writes, ['startStudy Maths']);

      gate.complete();
      h.api.gates.clear();
      h.flush();

      expect(h.api.writes, [
        'startStudy Maths',
        'stopStudy Maths',
        'startStudy Art',
        'stopStudy Art',
      ]);
      expect(h.api.active, isNull);
      expect(h.timer.phase, TimerPhase.idle);
    });

    fakeTest('a late failure of an older start changes nothing', (h) {
      h.boot();
      final gate = h.api.gates['startStudy'] = Completer<void>();
      h.api.failures['startStudy'] = [rejectedError];
      h.timer.start(maths);
      h.elapse(seconds(3));
      h.timer.start(art);
      h.api.gates.clear();
      gate.complete();
      h.flush();

      expect(h.timer.phase, TimerPhase.running);
      expect(h.timer.active!.title, 'Art');
      expect(h.api.active!.subject, 'Art');
    });

    fakeTest('a slice under a second is dropped but still stopped', (h) {
      h.boot();
      h.timer.start(maths);
      h.flush();
      h.timer.stop();
      h.flush();

      expect(h.api.writes, ['startStudy Maths', 'stopStudy Maths']);
      expect(h.sync.pending, 0);
      expect(h.timer.todaySessions, isEmpty);
    });

    fakeTest('a slice under a second the server never saw is forgotten', (h) {
      h.boot();
      h.api.offline = true;
      h.timer.start(maths);
      h.flush();
      h.timer.stop();
      h.flush();
      h.api.offline = false;
      h.elapse(minutes(2));

      expect(h.api.named('recordSession'), isEmpty);
      expect(h.api.named('stopStudy'), isEmpty);
    });

    fakeTest('toggle starts the last used subject, pauses and resumes', (h) {
      h.boot();
      h.timer.toggle();
      h.flush();
      expect(h.timer.phase, TimerPhase.idle);

      h.timer.start(art);
      h.elapse(minutes(1));
      h.timer.stop();
      h.flush();
      h.timer.toggle();
      h.flush();
      expect(h.timer.active!.title, 'Art');
      h.timer.toggle();
      expect(h.timer.phase, TimerPhase.paused);
      h.timer.toggle();
      expect(h.timer.phase, TimerPhase.running);
      h.flush();
    });

    fakeTest('elapsed never goes negative when the clock jumps back', (h) {
      h.boot();
      h.timer.start(maths);
      h.flush();
      h.skew = -const Duration(hours: 1);
      expect(h.timer.elapsed, Duration.zero);
      h.timer.pause();
      expect(h.timer.elapsed, Duration.zero);
      expect(h.timer.pausedFor, Duration.zero);
      h.flush();
    });

    fakeTest('ticks only when a shown minute changes', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(seconds(1));
      // A poll answering would be heard too.
      h.api.gates['dayLog'] = h.neverCompletes();
      var ticks = 0;
      h.timer.addListener(() => ticks++);
      h.elapse(seconds(58));
      expect(ticks, 0);
      h.elapse(seconds(1));
      expect(ticks, 1);
      h.timer.stop();
      h.flush();
      ticks = 0;
      h.elapse(seconds(10));
      expect(ticks, 0);
    });
  });

  group('start failures', () {
    fakeTest('a network error keeps timing and records the slice later', (h) {
      h.boot();
      h.api.offline = true;
      h.timer.start(maths);
      h.elapse(minutes(20));
      expect(h.timer.elapsed, minutes(20));
      expect(h.timer.notice, isNull);
      h.timer.stop();
      h.flush();
      expect(h.sync.pending, 1);
      expect(h.sync.online, false);
      expect(h.timer.todayTotal, minutes(20));

      h.api.offline = false;
      h.elapse(minutes(1));

      expect(h.api.named('recordSession'), ['recordSession Maths']);
      expect(h.api.named('stopStudy'), isEmpty);
      expect(h.serverTotal, minutes(20));
      expect(h.sync.pending, 0);
    });

    fakeTest('a rejection is reported and time is still kept', (h) {
      h.boot();
      h.api.failures['startStudy'] = [rejectedError];
      h.timer.start(maths);
      h.flush();
      expect(h.timer.notice, contains('refused'));
      expect(h.timer.phase, TimerPhase.running);
      h.timer.clearNotice();
      expect(h.timer.notice, isNull);
      h.elapse(minutes(1));
      h.timer.stop();
      h.flush();
      expect(h.api.named('recordSession'), ['recordSession Maths']);
    });

    fakeTest('an auth rejection signs out and keeps the slice', (h) {
      h.boot();
      h.api.failures['startStudy'] = [authError];
      h.timer.start(maths);
      h.flush();

      expect(h.auth.phase, AuthPhase.signedOut);
      expect(h.secrets.values, isEmpty);
      expect(h.timer.phase, TimerPhase.idle);
      expect(h.queueStore.json!['slices'], hasLength(1));
    });

    fakeTest('a start whose answer was lost is closed with a stop', (h) {
      h.boot();
      h.api.loseResponse.add('startStudy');
      h.timer.start(maths);
      h.elapse(seconds(10));
      h.timer.stop();
      h.elapse(minutes(2));

      expect(h.api.active, isNull);
      expect(h.api.sessions, hasLength(1));
    });
  });

  group('relaunch', () {
    fakeTest('resumes a running session from its original start', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      h.timer.pause();
      h.elapse(minutes(1));
      h.timer.resume();
      h.elapse(minutes(5));
      h.shutdown();
      h.elapse(minutes(30));

      h.boot();

      expect(h.timer.phase, TimerPhase.running);
      expect(h.timer.elapsed, minutes(45));
      expect(h.timer.startedElsewhere, false);
      h.timer.stop();
      h.flush();
      expect(h.serverTotal, minutes(45));
      expect(h.api.sessions, hasLength(2));
    });

    fakeTest('run leaves a restored session running', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      h.shutdown();
      h.elapse(minutes(1));

      h.boot(settle: false);
      // As soon as the login is back, which is before the session is.
      h.auth.addListener(() {
        if (h.auth.phase == AuthPhase.signedIn) h.timer.run();
      });
      h.flush();

      expect(h.timer.phase, TimerPhase.running);
      h.timer.pause();
      h.timer.run();
      expect(h.timer.phase, TimerPhase.running);
      h.flush();
    });

    fakeTest('ends a session abandoned long ago when last seen', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      h.shutdown();
      h.elapse(const Duration(hours: 9));

      h.boot();
      h.flush();

      expect(h.timer.phase, TimerPhase.paused);
      expect(h.timer.elapsed, minutes(10));
      expect(h.timer.notice, contains('closed while the timer was running'));
      expect(h.serverTotal, minutes(10));
      h.elapse(minutes(5));
      expect(
        h.timer.phase,
        TimerPhase.paused,
        reason: 'must not be re-adopted',
      );
      expect(h.api.sessions, hasLength(1));
    });

    fakeTest('restores a paused session and its pause', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      h.timer.pause();
      h.flush();
      h.shutdown();
      h.elapse(minutes(3));

      h.boot();

      expect(h.timer.phase, TimerPhase.paused);
      expect(h.timer.elapsed, minutes(10));
      expect(h.timer.pausedFor, minutes(3));
      expect(h.timer.todayTotal, minutes(10));
    });

    fakeTest('works offline', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      h.shutdown();
      h.api.offline = true;

      h.boot();

      expect(h.auth.phase, AuthPhase.signedIn);
      expect(h.timer.elapsed, minutes(10));
      expect(h.timer.subjects, hasLength(2));
      h.timer.stop();
      h.flush();
      expect(h.sync.pending, 1);
    });

    fakeTest('does not double a slice queued just before a crash', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      final running = h.sessionStore.text;
      h.api.offline = true;
      h.timer.stop();
      h.flush();
      // As if the session file had not been rewritten yet.
      h.shutdown();
      h.sessionStore.text = running;
      h.api.offline = false;

      h.boot();
      h.flush();

      expect(h.timer.phase, TimerPhase.paused);
      expect(h.timer.elapsed, minutes(10));
      expect(h.api.sessions, hasLength(1));
      expect(h.serverTotal, minutes(10));
    });

    fakeTest('drops a session that was stopped on the phone meanwhile', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      h.shutdown();
      h.api
        ..addSession(maths, h.api.active!.since, minutes(12))
        ..active = null
        ..lastStopped = h.now().add(minutes(2));
      h.elapse(minutes(30));

      h.boot();

      expect(h.timer.phase, TimerPhase.idle);
      expect(h.api.named('stopStudy'), isEmpty);
      expect(h.timer.todayTotal, minutes(12));
    });
  });

  group('sleep and lock', () {
    fakeTest('sleep pauses with the slice on disk within 3 s', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(10));
      h.api.gates['stopStudy'] = Completer<void>();
      var done = false;

      h.timer.handleSleep().then((_) => done = true);
      h.flush();
      expect(h.queueStore.json!['slices'], hasLength(1));
      expect((h.sessionStore.json!['session'] as Map)['live'], isNull);
      h.elapse(seconds(3));
      expect(done, true);

      h.skew += const Duration(hours: 2);
      h.api.gates.remove('stopStudy')!.complete();
      h.timer.handleWake();
      h.flush();
      expect(h.timer.notice, 'Paused while your computer was asleep');
      expect(h.timer.phase, TimerPhase.paused);
      expect(h.timer.elapsed, minutes(10));
      expect(h.serverTotal, minutes(10));
    });

    fakeTest('sleep does nothing when pauseOnSleep is off', (h) {
      h.boot();
      h.update((s) => s.copyWith(pauseOnSleep: false));
      h.timer.start(maths);
      h.timer.handleSleep();
      h.timer.handleWake();
      h.flush();
      expect(h.timer.phase, TimerPhase.running);
      expect(h.timer.notice, isNull);
    });

    fakeTest('lock pauses only when asked to', (h) {
      h.boot();
      h.timer.start(maths);
      h.timer.handleLock();
      expect(h.timer.phase, TimerPhase.running);
      h.update((s) => s.copyWith(pauseOnLock: true));
      h.timer.handleLock();
      expect(h.timer.phase, TimerPhase.paused);
      h.flush();
    });
  });

  group('disk', () {
    fakeTest('a full disk is reported and the slice still sent', (h) {
      h.boot();
      h.timer.start(maths);
      h.elapse(minutes(1));
      h.queueStore.full = true;
      h.sessionStore.full = true;
      h.timer.stop();
      h.flush();

      expect(h.timer.notice, contains('disk'));
      expect(h.serverTotal, minutes(1));
    });
  });

  group('subjects', () {
    fakeTest('edits are optimistic and rolled back on failure', (h) {
      h.boot();
      h.api.failures['archiveSubject'] = [rejectedError];
      h.timer.setArchived(maths, archived: true);
      expect(h.timer.archivedSubjects, hasLength(1));
      h.flush();
      expect(h.timer.archivedSubjects, isEmpty);
      expect(h.timer.notice, 'no');

      h.timer.reorder([art, maths]);
      h.flush();
      expect(h.timer.subjects.map((s) => s.title), ['Art', 'Maths']);

      h.timer.createSubject('History', 1);
      h.flush();
      expect(h.timer.subjects, hasLength(3));
      h.timer.updateSubject(maths.copyWith(title: 'Algebra'));
      h.flush();
      expect(h.timer.subjects.map((s) => s.title), contains('Algebra'));
    });
  });
}
