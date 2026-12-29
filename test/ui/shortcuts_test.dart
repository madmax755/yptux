import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yptux/state/controllers.dart';

import 'support/harness.dart';

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Space toggles, S stops, digits start', (tester) async {
    final h = Harness();
    await h.pump(tester);

    await _press(tester, LogicalKeyboardKey.space);
    await _press(tester, LogicalKeyboardKey.space);
    await _press(tester, LogicalKeyboardKey.digit3);
    await _press(tester, LogicalKeyboardKey.keyS);
    await _press(tester, LogicalKeyboardKey.keyS);
    await _press(tester, LogicalKeyboardKey.digit9);

    expect(h.timer.calls, ['pause', 'resume', 'start 3', 'stop']);
  });

  testWidgets('control keys change page, mini, refresh and quit', (
    tester,
  ) async {
    final h = Harness();
    await h.pump(tester);

    await pressControl(tester, LogicalKeyboardKey.digit2);
    expect(find.text('Last 26 weeks'), findsOneWidget);
    await pressControl(tester, LogicalKeyboardKey.digit3);
    expect(h.groups.calls, containsAll(['visible true', 'load']));
    await pressControl(tester, LogicalKeyboardKey.digit4);
    expect(h.groups.calls.last, 'visible false');
    expect(find.text('D-days'), findsOneWidget);
    await pressControl(tester, LogicalKeyboardKey.comma);
    expect(find.text('Behaviour'), findsOneWidget);
    await pressControl(tester, LogicalKeyboardKey.digit1);
    expect(find.text('Subjects'), findsOneWidget);

    h.timer.calls.clear();
    await pressControl(tester, LogicalKeyboardKey.keyR);
    expect(h.timer.calls, ['refresh']);

    await pressControl(tester, LogicalKeyboardKey.keyM);
    expect(h.window.mini, isTrue);
    await pressControl(tester, LogicalKeyboardKey.keyM);
    expect(h.window.mini, isFalse);

    await pressControl(tester, LogicalKeyboardKey.keyQ);
    expect(h.quits, 1);
  });

  testWidgets('typing in a text field does not drive the timer', (
    tester,
  ) async {
    final h = Harness();
    await h.pump(tester);
    await tester.tap(find.byTooltip('Add subject'));
    await tester.pumpAndSettle();

    await _press(tester, LogicalKeyboardKey.space);
    await _press(tester, LogicalKeyboardKey.keyS);
    await _press(tester, LogicalKeyboardKey.digit2);
    await pressControl(tester, LogicalKeyboardKey.digit2);

    expect(h.timer.calls, isEmpty);
    expect(find.text('Subjects'), findsOneWidget);
  });

  testWidgets('Space on a focused button presses that button only', (
    tester,
  ) async {
    final h = Harness();
    await h.pump(tester);
    // Tab to the first control, the Timer rail item, and on to Stats.
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.space);

    expect(find.text('Last 26 weeks'), findsOneWidget);
    expect(h.timer.calls, isEmpty);
  });

  testWidgets('F1 lists shortcuts, and the dialog keeps its keys', (
    tester,
  ) async {
    final h = Harness();
    await h.pump(tester);
    await _press(tester, LogicalKeyboardKey.f1);
    expect(find.byType(AlertDialog), findsOneWidget);

    await _press(tester, LogicalKeyboardKey.keyS);
    expect(h.timer.calls, isEmpty);
  });

  testWidgets('timer keys are ignored while signed out', (tester) async {
    final h = Harness();
    h.auth.phase = AuthPhase.signedOut;
    await h.pump(tester);
    await _press(tester, LogicalKeyboardKey.keyS);
    expect(h.timer.calls, isEmpty);
    await pressControl(tester, LogicalKeyboardKey.keyQ);
    expect(h.quits, 1);
  });

  testWidgets('mini player pauses, stops and expands', (tester) async {
    final h = Harness();
    h.window.mini = true;
    await h.pump(tester, size: const Size(340, 132));

    expect(find.text('1:24:07'), findsOneWidget);
    await tester.tap(find.byTooltip('Pause (Space)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Resume (Space)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Stop (S)'));
    await tester.pumpAndSettle();
    expect(h.timer.calls, ['pause', 'resume', 'stop']);

    await tester.tap(find.byTooltip('Expand (Ctrl+M)'));
    await tester.pumpAndSettle();
    expect(h.window.mini, isFalse);
  });
}
