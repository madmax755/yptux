import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/state/controllers.dart';
import 'package:yptux/state/groups_controller.dart';
import 'package:yptux/state/planner_controller.dart';
import 'package:yptux/state/stats_controller.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

void main() {
  group('stats', () {
    StatsControllerImpl stats(Harness h) {
      h.boot();
      return StatsControllerImpl(
        auth: h.auth,
        api: h.api,
        timer: h.timer,
        settings: h.settings,
        now: h.now,
      );
    }

    fakeTest('today matches the timer, sent or not', (h) {
      final s = stats(h);
      s.load();
      h.flush();
      h.api.offline = true;
      h.timer.start(maths);
      h.elapse(minutes(47));
      h.timer.stop();
      h.flush();

      expect(s.history.last.total, minutes(47));
      expect(s.streak, 1);
      expect(s.day!.total, h.timer.todayTotal);
      expect(s.day!.subjects.single.duration, minutes(47));
      expect(s.day!.sessions.single.color, maths.color);
      s.dispose();
    });

    fakeTest('builds a continuous history and streak', (h) {
      h.api
        ..addSession(maths, DateTime(2026, 3, 9, 10), minutes(5))
        ..addSession(maths, DateTime(2026, 3, 8, 10), minutes(5))
        ..addSession(maths, DateTime(2026, 3, 6, 10), minutes(5));
      final s = stats(h);
      s.load();
      h.flush();

      expect(s.history, hasLength(182));
      expect(s.history.last.date, '2026-03-10');
      expect(s.history[180].total, minutes(5));
      expect(s.history[178].total, Duration.zero);
      expect(s.streak, 2);
      expect(s.categoryRank, 12);
      expect(s.ranking, hasLength(1));
      expect(s.loading, false);

      s.selectRankPeriod(RankPeriod.week);
      h.flush();
      expect(s.ranking.single.name, 'week');
      s.dispose();
    });

    fakeTest('shows only the latest day picked', (h) {
      final s = stats(h);
      final gate = h.api.gates['dayLog'] = Completer<void>();
      s.selectDay(DateTime(2026, 3, 1, 15));
      h.api.gates.clear();
      s.selectDay(DateTime(2026, 3, 2));
      h.flush();
      gate.complete();
      h.flush();

      expect(s.selectedDay, DateTime(2026, 3, 2));
      expect(s.day!.date, '2026-03-02');
      s.dispose();
    });
  });

  group('groups', () {
    GroupsControllerImpl groups(Harness h) {
      h.boot();
      return GroupsControllerImpl(
        auth: h.auth,
        api: h.api,
        store: h.settingsStore,
      );
    }

    fakeTest('sorts, remembers the selection and polls when visible', (h) {
      h.api.members = {
        2: [
          GroupMember(userId: 1, name: 'idle', studied: minutes(90)),
          GroupMember(
            userId: 2,
            name: 'busy',
            studied: minutes(1),
            isStudying: true,
          ),
          GroupMember(userId: 3, name: 'less', studied: minutes(2)),
        ],
      };
      var g = groups(h);
      g.load();
      h.flush();
      g.select(g.groups[1]);
      h.flush();
      expect(g.members.map((m) => m.name), ['busy', 'idle', 'less']);
      g.dispose();

      g = groups(h);
      g.load();
      h.flush();
      expect(g.selected!.id, 2);

      h.api.calls.clear();
      h.elapse(minutes(2));
      expect(h.api.named('groupMembers'), isEmpty);
      g.setVisible(true);
      h.elapse(seconds(60));
      expect(h.api.named('groupMembers'), hasLength(3));
      g.setVisible(false);
      h.elapse(minutes(2));
      expect(h.api.named('groupMembers'), hasLength(3));

      h.api.offline = true;
      g.setVisible(true);
      h.flush();
      expect(g.members, hasLength(3));
      expect(g.error, 'offline');
      h.api.offline = false;
      g.showRanking(RankPeriod.month);
      h.flush();
      expect(g.ranking.single.name, 'month');
      expect(g.error, isNull);
      g.dispose();
    });

    fakeTest('ignores a stale answer', (h) {
      h.api.members = {
        2: [GroupMember(userId: 1, name: 'two', studied: Duration.zero)],
      };
      final g = groups(h);
      final gate = h.api.gates['groupMembers'] = Completer<void>();
      g.load();
      h.flush();
      h.api.gates.clear();
      g.select(g.groups[1]);
      h.flush();
      h.api.members[1] = [
        GroupMember(userId: 2, name: 'one', studied: Duration.zero),
      ];
      gate.complete();
      h.flush();
      expect(g.members.single.name, 'two');
      g.dispose();
    });
  });

  group('planner', () {
    PlannerControllerImpl planner(Harness h) {
      h.api.todoList = [
        const Todo(id: 1, title: 'read', date: '2026-03-10', raw: {'x': 1}),
      ];
      h.boot();
      final p = PlannerControllerImpl(
        auth: h.auth,
        api: h.api,
        settings: h.settings,
        now: h.now,
      )..load();
      h.flush();
      return p;
    }

    fakeTest('toggles at once and rolls back on failure', (h) {
      final p = planner(h);
      h.api.failures['setTodoDone'] = [offlineError];
      p.toggleTodo(p.todos.single);
      expect(p.todos.single.done, true);
      expect(p.todos.single.raw, {'x': 1});
      h.flush();
      expect(p.todos.single.done, false);
      expect(p.error, 'offline');
      p.dispose();
    });

    fakeTest('an older failure does not undo a newer toggle', (h) {
      final p = planner(h);
      h.api.failures['setTodoDone'] = [offlineError];
      p.toggleTodo(p.todos.single);
      p.toggleTodo(p.todos.single);
      p.toggleTodo(p.todos.single);
      h.flush();
      expect(p.todos.single.done, true);
      p.dispose();
    });

    fakeTest('adds and removes', (h) {
      final p = planner(h);
      p.addTodo('write');
      p.addDDay('exam', DateTime(2026, 4), 1);
      h.flush();
      expect(p.todos, hasLength(2));
      expect(p.dDays, hasLength(1));
      p.removeTodo(p.todos.first);
      p.removeDDay(p.dDays.single);
      expect(p.todos, hasLength(1));
      expect(p.dDays, isEmpty);
      p.selectDay(DateTime(2026, 3, 11));
      h.flush();
      expect(p.todos, isEmpty);
      p.dispose();
    });
  });

  fakeTest('settings persist and reject bad values', (h) {
    h.settingsStore.text = '{"theme":"dark","focusMinutes":0,"dayResetHour":99,"dailyGoalMinutes":60}';
    h.boot();
    final value = h.settings.value;
    expect(value.theme, ThemeChoice.dark);
    expect(value.focusMinutes, 25);
    expect(value.dayResetHour, 5);
    expect(value.dailyGoal, minutes(60));
    h.update((s) => s.copyWith(pauseOnLock: true));
    h.boot();
    expect(h.settings.value.pauseOnLock, true);
  });
}
