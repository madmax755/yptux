/// One test per way study time was once lost, doubled or invented.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/state/controllers.dart';
import 'package:yptux/state/slice.dart';
import 'package:yptux/storage/codecs.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

/// Like YPT, a stop only ends what is running, under that session's subject.
class _StrictApi extends FakeApi {
  _StrictApi(super.now);

  @override
  void finish(Subject subject, DateTime start, Duration studied) {
    final running = active;
    if (running == null) return;
    super.finish(
      subjects.firstWhere((s) => s.title == running.subject),
      start,
      studied,
    );
  }
}

/// A YPT that reports a running session without saying what it is.
class _NamelessApi extends _StrictApi {
  _NamelessApi(super.now);

  @override
  DayLog log(String date) {
    final d = super.log(date);
    return DayLog(
      date: d.date,
      total: d.total,
      subjects: d.subjects,
      sessions: d.sessions,
      isStudying: d.isStudying,
      activeSince: d.activeSince,
      lastStoppedAt: d.lastStoppedAt,
    );
  }
}

void main() {
  fakeTest('a lost start and an instant pause do not restart the timer', (h) {
    h.boot();
    h.api.staleLog = (date) => DayLog(date: date);
    h.api.loseResponse.add('startStudy');
    h.timer.start(maths);
    h.elapse(const Duration(milliseconds: 300));
    h.timer.pause();
    h.flush();
    h.elapse(seconds(20));
    // The log catches up.
    h.api.staleLog = null;
    h.elapse(minutes(5));

    expect(h.timer.phase, TimerPhase.paused);
    expect(h.api.active, isNull);
    expect(h.sync.pending, 0);
  });

  fakeTest('a stop the log does not show yet is not recorded again', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(5));
    h.api
      ..staleLog = ((date) => DayLog(date: date))
      ..loseResponse.add('stopStudy');
    h.timer.stop();
    h.flush();
    h.elapse(seconds(45));
    h.api.staleLog = null;
    h.elapse(minutes(2));

    expect(h.api.sessions, hasLength(1));
    expect(h.sync.pending, 0);
  });

  fakeTest('the second of two offline slices does not stop as the first', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(2));
    h.api.offline = true;
    h.timer.pause();
    h.timer.resume();
    h.elapse(seconds(1));
    // Back just in time for the second one, while the first is still queued.
    h.api.offline = false;
    h.timer.stop();
    h.flush();
    h.elapse(minutes(20));

    expect(h.serverTotal, minutes(2) + seconds(1));
    expect(h.sync.pending, 0);
  }, server: _StrictApi.new);

  fakeTest('a short session nearby does not pass for a long slice', (h) {
    h.boot();
    // On the phone, just before sitting down.
    h.api.addSession(maths, h.now(), seconds(20));
    h.elapse(minutes(1));
    h.api.offline = true;
    h.timer.start(maths);
    h.elapse(minutes(90));
    h.timer.stop();
    h.flush();
    h.api.offline = false;
    h.sync.syncNow();
    h.flush();

    expect(h.serverTotal, minutes(90) + seconds(20));
  });

  fakeTest('a session of unknown subject is not counted twice', (h) {
    h.boot();
    h.api.active = (subject: 'Maths', since: h.now());
    h.elapse(minutes(5));
    h.timer.refresh();
    h.flush();
    h.timer.stop();
    h.flush();
    h.timer.refresh();
    h.flush();

    expect(h.api.sessions, hasLength(1));
    expect(h.timer.todayTotal, h.serverTotal);
  }, server: _NamelessApi.new);

  fakeTest('a session stopped on the phone is not recorded again', (h) {
    h.boot();
    final since = h.now();
    h.api.active = (subject: 'Maths', since: since);
    h.elapse(minutes(5));
    h.timer.refresh();
    h.flush();
    h.api
      ..addSession(maths, since, minutes(5))
      ..active = null;
    h.timer.stop();
    h.flush();

    expect(h.api.sessions, hasLength(1));
    expect(h.api.writes, isEmpty);
  });

  fakeTest('a restored slice is checked against YPT before sending', (h) {
    h.boot();
    final since = h.now();
    h.timer.start(maths);
    h.elapse(minutes(10));
    h.shutdown();
    // Stopped on the phone while the app was closed.
    h.api
      ..addSession(maths, since, minutes(10))
      ..active = null
      ..gates['dayLog'] = h.neverCompletes();
    h.boot();
    h.api.gates.clear();
    h.timer.stop();
    h.flush();

    expect(h.api.sessions, hasLength(1));
  });

  fakeTest('the previous stop does not pass for one from another device', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(5));
    h.timer.start(art);
    h.flush();
    // The server's clock is ahead, and its log still shows the gap.
    h.api.staleLog = (date) =>
        DayLog(date: date, lastStoppedAt: h.now().add(seconds(10)));
    h.timer.refresh();
    h.flush();

    expect(h.timer.phase, TimerPhase.running);
    expect(h.timer.active!.title, 'Art');
  });

  fakeTest('today survives an offline relaunch', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(30));
    h.timer.stop();
    h.flush();
    // Seen in a day log, which is not what gets cached.
    h.timer.refresh();
    h.flush();
    h.api.offline = true;
    h.boot();

    expect(h.timer.todayTotal, minutes(30));
  });

  fakeTest('a log older than the stop does not take time off today', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(30));
    h.timer.stop();
    h.flush();
    h.timer.refresh();
    h.flush();
    h.api.staleLog = (date) => DayLog(date: date);
    h.timer.refresh();
    h.flush();

    expect(h.timer.todayTotal, minutes(30));
  });

  fakeTest('a rename is one subject, on screen and in the log', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(10));
    final renamed = maths.copyWith(title: 'Mathematics');
    h.timer.updateSubject(renamed);
    h.flush();
    expect(h.timer.active!.title, 'Mathematics');
    h.timer.stop();
    h.flush();

    expect(h.timer.todayBySubject.single.duration, minutes(10));
    expect(h.timer.todayFor(renamed), minutes(10));
  });

  for (final (name, text) in [
    ('a number for a session', '{"session": 5}'),
    ('no subject', '{"session": {"userId": 7, "accumulated": 0}}'),
    ('text for an id', '{"lastSubjectId": "x"}'),
  ]) {
    fakeTest('a session file with $name leaves the app usable', (h) {
      h.sessionStore.text = text;
      h.boot();

      expect(h.timer.loading, false);
      expect(h.timer.notice, contains('could not be read'));
      h.timer.start(maths);
      h.flush();
      expect(h.timer.phase, TimerPhase.running);
    });
  }

  fakeTest('a queue of the wrong shape is kept, and new time queued', (h) {
    h.queueStore.text = '{"slices": {"oops": 1}}';
    h.boot();
    h.api.offline = true;
    h.timer.start(maths);
    h.elapse(minutes(1));
    h.timer.stop();
    h.flush();

    final slices = h.queueStore.json!['slices'] as List;
    expect(slices, hasLength(2));
    expect(slices.last, {'oops': 1});
  });

  test('a negative duration on disk is read as none', () {
    final json = Slice(
      userId: 7,
      subject: maths,
      start: DateTime(2026),
    ).toJson()..['studied'] = -5000;
    expect(json['subject'], encodeSubject(maths));
    expect(Slice.fromJson(json).studied, Duration.zero);
  });
}
