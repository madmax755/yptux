import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/state/controllers.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

void main() {
  void studyOffline(
    Harness h, {
    Duration length = const Duration(minutes: 10),
  }) {
    h.api.offline = true;
    h.timer.start(maths);
    h.elapse(length);
    h.timer.stop();
    h.flush();
  }

  fakeTest('the slice is on disk before the stop is attempted', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(1));
    h.api.gates['stopStudy'] = h.neverCompletes();
    h.timer.stop();
    h.flush();

    expect(h.api.named('stopStudy'), hasLength(1));
    expect(h.queueStore.json!['slices'], hasLength(1));
    expect(h.sync.pending, 1);
    expect(h.sync.syncing, true);
  });

  fakeTest('a crash mid-request replays it', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(1));
    h.api.gates['stopStudy'] = h.neverCompletes();
    h.timer.stop();
    h.flush();
    h.shutdown();
    h.api.gates.clear();

    h.boot();

    expect(h.api.sessions, hasLength(1));
    expect(h.api.active, isNull);
    expect(h.sync.pending, 0);
  });

  fakeTest('a delivery whose answer was lost is not sent twice', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(1));
    h.api.loseResponse.add('stopStudy');
    h.timer.stop();
    h.flush();
    expect(h.sync.pending, 1);
    h.elapse(seconds(15));

    expect(h.api.named('stopStudy'), hasLength(1));
    expect(h.api.named('recordSession'), isEmpty);
    expect(h.sync.pending, 0);
  });

  fakeTest('two offline slices minutes apart are both delivered', (h) {
    h.boot();
    h.api.offline = true;
    h.timer.start(maths);
    h.elapse(seconds(60));
    h.timer.pause();
    h.elapse(seconds(20));
    h.timer.resume();
    h.elapse(seconds(60));
    h.timer.stop();
    h.flush();
    expect(h.sync.pending, 2);

    h.api.offline = false;
    h.sync.syncNow();
    h.flush();

    expect(h.api.sessions, hasLength(2));
    expect(h.serverTotal, minutes(2));
  });

  fakeTest('a session of another subject does not count as delivery', (h) {
    h.boot();
    h.api.addSession(art, h.now(), minutes(1));
    studyOffline(h);
    h.api.offline = false;
    h.sync.syncNow();
    h.flush();
    expect(h.api.sessions, hasLength(2));
  });

  fakeTest('backs off from 15 s to 5 min', (h) {
    h.boot();
    studyOffline(h);
    final attempts = <int>[];
    var seen = h.api.calls.length;
    var last = 0;
    // The idle poll also calls dayLog, so watch the replay's own traffic.
    h.timer.dispose();
    for (var second = 1; second <= 1200; second++) {
      h.elapse(seconds(1));
      if (h.api.calls.length > seen) {
        attempts.add(second - last);
        last = second;
        seen = h.api.calls.length;
      }
    }
    expect(attempts.take(7), [15, 30, 60, 120, 240, 300, 300]);
    h.sync.dispose();
    h.auth.dispose();
    h.forget();
  });

  fakeTest('coming back online drains at once', (h) {
    h.boot();
    studyOffline(h);
    h.elapse(minutes(10));
    h.api.offline = false;
    // The next idle poll succeeds.
    h.elapse(seconds(61));
    expect(h.sync.pending, 0);
    expect(h.sync.online, true);
  });

  fakeTest('five rejections make an item stuck without blocking others', (h) {
    h.boot();
    studyOffline(h);
    h.api.offline = false;
    h.api.failures['recordSession'] = List.filled(
      5,
      rejectedError,
      growable: true,
    );
    for (var i = 0; i < 4; i++) {
      h.sync.syncNow();
      h.flush();
    }
    expect(h.sync.stuck, 0);

    // The start sends what is queued first: the fifth attempt.
    h.timer.start(art);
    h.elapse(minutes(1));
    h.timer.stop();
    h.flush();

    expect(h.sync.stuck, 1);
    expect(h.sync.pending, 1);
    expect(h.api.sessions.single.subject, 'Art');
    final attempts = h.api.named('recordSession').length;
    h.elapse(minutes(30));
    expect(h.api.named('recordSession'), hasLength(attempts));

    h.sync.syncNow();
    h.flush();
    expect(h.sync.stuck, 0);
    expect(h.sync.pending, 0);
    expect(h.api.sessions, hasLength(2));
  });

  fakeTest('protocol errors count and discardStuck forgets', (h) {
    h.boot();
    studyOffline(h);
    h.api.offline = false;
    h.api.failures['recordSession'] = List.filled(
      5,
      protocolError,
      growable: true,
    );
    for (var i = 0; i < 5; i++) {
      h.sync.syncNow();
      h.flush();
    }
    expect(h.sync.stuck, 1);
    h.sync.discardStuck();
    h.flush();
    expect(h.sync.pending, 0);
    expect(h.queueStore.json!['slices'], isEmpty);
  });

  fakeTest('a lost stop is sent again before the next start', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(1));
    h.api.failures['stopStudy'] = [offlineError];
    h.timer.stop();
    h.flush();
    h.elapse(seconds(5));
    h.timer.start(art);
    h.flush();

    expect(h.api.writes, [
      'startStudy Maths',
      'stopStudy Maths',
      'stopStudy Maths',
      'startStudy Art',
    ]);
    expect(h.serverTotal, minutes(1));
    expect(h.sync.pending, 0);
  });

  fakeTest('no start overtakes a stop that cannot be sent', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(1));
    h.api.failures['stopStudy'] = [offlineError, offlineError];
    h.timer.stop();
    h.flush();
    h.timer.start(art);
    h.flush();

    expect(h.api.named('startStudy'), ['startStudy Maths']);
    expect(h.timer.phase, TimerPhase.running);
  });

  fakeTest('a replay never stops a session started on the phone', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(1));
    h.api.offline = true;
    h.timer.stop();
    h.flush();
    h.elapse(minutes(10));
    h.api
      ..offline = false
      ..active = (subject: 'Art', since: h.now());
    h.sync.syncNow();
    h.flush();

    expect(h.api.named('recordSession'), ['recordSession Maths']);
    expect(h.api.active!.subject, 'Art');
  });

  fakeTest('a replay closes its own session still running on the server', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(1));
    h.api.offline = true;
    h.timer.stop();
    h.flush();
    h.elapse(minutes(10));
    h.api.offline = false;
    h.elapse(minutes(2));

    expect(h.api.named('stopStudy'), hasLength(2));
    expect(h.api.active, isNull);
    expect(h.timer.phase, TimerPhase.idle);
    expect(h.timer.todayTotal, minutes(1));
  });

  fakeTest('a slice over the day rollover stays whole', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(20));
    h.timer.stop();
    h.flush();

    expect(h.api.sessions.single.duration, minutes(20));
    expect(h.api.sessions.single.start, DateTime(2026, 3, 10, 4, 50));
    expect(h.timer.todayTotal, Duration.zero);
  }, at: DateTime(2026, 3, 10, 4, 50));

  fakeTest('another account never replays the queue', (h) {
    h.boot();
    studyOffline(h);
    h.api.offline = false;
    h.auth.signOut();
    h.flush();

    h.api
      ..userId = 8
      ..calls.clear();
    h.auth.signIn('b@example.com', 'x');
    h.flush();
    h.sync.syncNow();
    h.elapse(minutes(10));
    expect(h.api.writes, isEmpty);
    expect(h.sync.pending, 0);
    expect(h.timer.todayTotal, Duration.zero);

    h.auth.signOut();
    h.flush();
    h.api.userId = 7;
    h.auth.signIn('a@example.com', 'x');
    h.flush();

    expect(h.api.named('recordSession'), ['recordSession Maths']);
    expect(h.sync.pending, 0);
  });

  fakeTest('sign out stops the running timer first', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(5));
    h.auth.signOut();
    h.flush();

    expect(h.api.writes, ['startStudy Maths', 'stopStudy Maths']);
    expect(h.auth.phase, AuthPhase.signedOut);
    expect(h.secrets.values, isEmpty);
    expect(h.accountStore.text, isNull);
    expect(h.timer.phase, TimerPhase.idle);
    expect(h.timer.subjects, isEmpty);
  });

  fakeTest('an unreadable queue file is not overwritten', (h) {
    h.boot();
    studyOffline(h);
    final queued = h.queueStore.text;
    h.shutdown();
    h.queueStore.unreadable = true;
    h.api.offline = false;

    h.boot();
    h.timer.start(art);
    h.elapse(minutes(1));
    h.timer.stop();
    h.flush();
    expect(h.queueStore.text, queued);
    expect(h.timer.notice, isNotNull);

    h.queueStore.unreadable = false;
    h.sync.syncNow();
    h.flush();
    expect(h.api.sessions, hasLength(2));
  });

  fakeTest('an entry that cannot be read is kept', (h) {
    h.queueStore.text = '{"slices":[{"from":"the future"}]}';
    h.boot();
    studyOffline(h);
    expect(h.queueStore.json!['slices'], hasLength(2));
    expect(h.sync.pending, 1);
  });

  fakeTest("another account's running session is queued for it", (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(5));
    h.shutdown();
    h.accountStore.text = null;
    h.api
      ..userId = 8
      // The other account's server has nothing running.
      ..active = null
      ..calls.clear();

    h.boot();

    expect(h.timer.phase, TimerPhase.idle);
    expect(h.api.writes, isEmpty);
    final queued = h.queueStore.json!['slices'] as List;
    expect((queued.single as Map)['userId'], 7);
    expect(h.sessionStore.json!.containsKey('session'), false);
  });
}
