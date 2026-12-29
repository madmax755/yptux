import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yptux/state/controllers.dart';

import 'support/harness.dart';

Future<Harness> _open(
  WidgetTester tester,
  LogicalKeyboardKey page, {
  void Function(Harness h)? setup,
}) async {
  final h = Harness();
  setup?.call(h);
  await h.pump(tester, size: const Size(1280, 900));
  await pressControl(tester, page);
  return h;
}

const _stats = LogicalKeyboardKey.digit2;
const _groups = LogicalKeyboardKey.digit3;
const _plan = LogicalKeyboardKey.digit4;

void main() {
  group('stats', () {
    testWidgets('selects a day by click and arrow keys', (tester) async {
      final h = await _open(tester, _stats);
      await tester.tap(find.byKey(const ValueKey('heat-2026-03-16')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(h.stats.calls.skip(1), [
        'selectDay 2026-03-16',
        'selectDay 2026-03-17',
        'selectDay 2026-03-10',
      ]);
    });

    testWidgets('switches the ranking period', (tester) async {
      final h = await _open(tester, _stats);
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();
      expect(h.stats.calls.last, 'rank week');
      expect(find.text('Robin Vale (you)'), findsOneWidget);
    });

    testWidgets('empty state', (tester) async {
      await _open(tester, _stats, setup: (h) => h.stats.history = []);
      expect(find.text('No study time yet'), findsOneWidget);
    });

    testWidgets('error state retries', (tester) async {
      final h = await _open(
        tester,
        _stats,
        setup: (h) => h.stats
          ..history = []
          ..error = 'No connection.',
      );
      expect(find.text("Couldn't load stats"), findsOneWidget);
      await tester.tap(find.text('Retry'));
      expect(h.stats.calls, ['load', 'load']);
    });

    testWidgets('keeps data on screen beside an error', (tester) async {
      await _open(tester, _stats, setup: (h) => h.stats.error = 'No network.');
      expect(find.text('No network.'), findsOneWidget);
      expect(find.text('Last 26 weeks'), findsOneWidget);
    });
  });

  group('groups', () {
    testWidgets('lists live members and switches to rankings', (tester) async {
      final h = await _open(tester, _groups);
      expect(find.text('1:08:17'), findsOneWidget);
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Night owls library'));
      await tester.pumpAndSettle();
      expect(h.groups.calls, containsAll(['ranking month', 'select 3']));
      expect(find.text('1:08:17'), findsNothing);
    });

    testWidgets('empty and error states', (tester) async {
      final h = await _open(
        tester,
        _groups,
        setup: (h) => h.groups.groups = [],
      );
      expect(find.text("You're not in any group"), findsOneWidget);
      await tester.tap(find.text('Refresh'));
      expect(h.groups.calls, ['visible true', 'load', 'load']);
    });
  });

  group('plan', () {
    testWidgets('adds, ticks and pages through to-dos', (tester) async {
      final h = await _open(tester, _plan);
      await tester.enterText(find.byType(TextField), 'Email supervisor');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.tap(find.byType(Checkbox).at(1));
      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      expect(h.planner.calls.where((c) => c != 'load'), [
        'addTodo Email supervisor',
        'toggle 2',
        'selectDay 2026-03-19',
      ]);
      expect(find.text('Tomorrow'), findsOneWidget);
    });

    testWidgets('counts D-days both ways and confirms deletion', (
      tester,
    ) async {
      final h = await _open(tester, _plan);
      expect(find.text('D-12'), findsOneWidget);
      expect(find.text('D+3'), findsOneWidget);
      await tester.tap(find.byTooltip('Delete Lab report'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(h.planner.calls.last, 'removeDDay');
    });

    testWidgets('adds a D-day', (tester) async {
      final h = await _open(tester, _plan);
      await tester.tap(find.byTooltip('Add D-day'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Title'),
        'Oral exam',
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(h.planner.calls.last, 'addDDay Oral exam');
    });
  });

  group('settings', () {
    const settings = LogicalKeyboardKey.comma;

    testWidgets('changes are saved', (tester) async {
      final h = await _open(tester, settings);
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Increase daily goal'));
      await tester.tap(find.byTooltip('Decrease day start'));
      await tester.tap(find.text('Pause when the screen locks'));
      await tester.pumpAndSettle();

      final value = h.settings.value;
      expect(value.theme, ThemeChoice.dark);
      expect(value.dailyGoal, const Duration(hours: 8, minutes: 15));
      expect(value.dayResetHour, 4);
      expect(value.pauseOnLock, isTrue);
      expect(
        Theme.of(tester.element(find.text('Behaviour'))).brightness,
        Brightness.dark,
      );
    });

    testWidgets('close to tray is disabled without a tray', (tester) async {
      await _open(
        tester,
        settings,
        setup: (h) => h.window.trayAvailable = false,
      );
      expect(find.textContaining('No system tray'), findsOneWidget);
      final toggle = tester.widget<Switch>(find.byType(Switch).last);
      expect(toggle.onChanged, isNull);
      expect(toggle.value, isFalse);
    });

    testWidgets('discarding stuck sessions needs a confirmation', (
      tester,
    ) async {
      final h = await _open(
        tester,
        settings,
        setup: (h) {
          h.sync
            ..stuck = 2
            ..stuckTotal = const Duration(minutes: 84);
        },
      );

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Discard 2 sessions?'), findsOneWidget);
      expect(find.textContaining('1h 24m of study time'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(h.sync.calls, isEmpty);

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard').last);
      await tester.pumpAndSettle();
      expect(h.sync.calls, ['discardStuck']);
    });

    testWidgets('shows where the login is kept and signs out', (tester) async {
      final h = await _open(tester, settings);
      expect(find.text('Secret Service (GNOME Keyring)'), findsOneWidget);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out').last);
      await tester.pumpAndSettle();
      expect(h.auth.calls, ['signOut']);
    });
  });

  group('status strip', () {
    testWidgets('is absent when all is well', (tester) async {
      await Harness().pump(tester);
      expect(find.textContaining('sync'), findsNothing);
    });

    testWidgets('reports offline and pending work', (tester) async {
      final h = Harness()
        ..sync.online = false
        ..sync.pending = 1;
      await h.pump(tester);
      expect(find.text('Offline. 1 session waiting to sync.'), findsOneWidget);
      await tester.tap(find.text('Sync now'));
      expect(h.sync.calls, ['syncNow']);
    });

    testWidgets('stuck sessions lead to settings', (tester) async {
      final h = Harness()..sync.stuck = 1;
      await h.pump(tester);
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(find.text('1 session stuck'), findsOneWidget);
    });
  });
}
