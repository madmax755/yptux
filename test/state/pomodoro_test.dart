import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/state/controllers.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

void main() {
  void startPomodoro(Harness h) {
    h.boot();
    h.timer.pomodoroEnabled = true;
    h.timer.start(maths);
    h.flush();
  }

  fakeTest('focus pauses, break resumes, long break after four', (h) {
    startPomodoro(h);
    h.elapse(minutes(25));
    expect(h.timer.phase, TimerPhase.paused);
    expect(h.timer.pomodoroPhase, PomodoroPhase.shortBreak);
    expect(h.timer.pomodoroRound, 1);
    expect(h.serverTotal, minutes(25));
    h.elapse(minutes(2));
    expect(h.timer.pomodoroRemaining, minutes(3));
    h.elapse(minutes(3));
    expect(h.timer.phase, TimerPhase.running);
    expect(h.timer.pomodoroPhase, PomodoroPhase.focus);

    h.elapse(minutes(3 * 30 - 5));
    expect(h.timer.pomodoroPhase, PomodoroPhase.longBreak);
    expect(h.phases, [
      PomodoroPhase.shortBreak,
      PomodoroPhase.focus,
      PomodoroPhase.shortBreak,
      PomodoroPhase.focus,
      PomodoroPhase.shortBreak,
      PomodoroPhase.focus,
      PomodoroPhase.longBreak,
    ]);
    expect(h.serverTotal, minutes(100));
  });

  fakeTest('a manual pause freezes the focus time', (h) {
    startPomodoro(h);
    h.elapse(minutes(10));
    h.timer.pause();
    h.elapse(minutes(60));
    expect(h.timer.pomodoroRemaining, minutes(15));
    h.timer.resume();
    h.elapse(minutes(15));
    expect(h.timer.pomodoroPhase, PomodoroPhase.shortBreak);
    h.flush();
  });

  fakeTest('turning it on mid-session starts a fresh block', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(40));
    h.timer.pomodoroEnabled = true;
    expect(h.timer.pomodoroRemaining, minutes(25));
    h.elapse(minutes(1));
    expect(h.timer.pomodoroRemaining, minutes(24));
    h.timer.pomodoroEnabled = false;
    h.elapse(minutes(30));
    expect(h.timer.phase, TimerPhase.running);
    expect(h.timer.pomodoroRemaining, Duration.zero);
  });

  fakeTest('uses the wall clock and ends focus at its deadline', (h) {
    startPomodoro(h);
    h.update((s) => s.copyWith(pauseOnSleep: false));
    h.skew += const Duration(hours: 2);
    h.elapse(seconds(1));
    expect(h.serverTotal, minutes(25));
    // The break is long over too: nobody is there to resume for.
    h.elapse(seconds(1));
    expect(h.timer.phase, TimerPhase.paused);
    expect(h.timer.pomodoroPhase, PomodoroPhase.focus);
  });

  fakeTest('sleeping during a break does not resume', (h) {
    startPomodoro(h);
    h.elapse(minutes(26));
    h.timer.handleSleep();
    h.timer.handleWake();
    h.elapse(minutes(30));
    expect(h.timer.phase, TimerPhase.paused);
  });

  fakeTest('phases can be skipped and stop ends the cycle', (h) {
    startPomodoro(h);
    h.timer.skipPomodoroPhase();
    h.flush();
    expect(h.timer.phase, TimerPhase.paused);
    expect(h.timer.pomodoroRound, 1);
    h.timer.skipPomodoroPhase();
    h.flush();
    expect(h.timer.phase, TimerPhase.running);
    h.timer.stop();
    h.flush();
    expect(h.timer.pomodoroRound, 0);
    expect(h.timer.pomodoroRemaining, minutes(25));
  });
}
