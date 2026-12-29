import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yptux/state/controllers.dart';
import 'package:yptux/ui/widgets/common.dart';

import 'support/harness.dart';

/// The subject's row in the list, whatever state it is in.
Finder _subject(String name) => find.byWidgetPredicate(
  (w) => w is Pressable && (w.label?.split(', ').first == name),
);

void main() {
  testWidgets('starts and switches subjects from the list', (tester) async {
    final h = Harness();
    await h.pump(tester);

    await tester.tap(_subject('Linear algebra'));
    await tester.pumpAndSettle();
    expect(h.timer.calls, ['start 2']);
    expect(find.text('0:00:00'), findsOneWidget);
  });

  testWidgets('clicking the running subject does nothing', (tester) async {
    final h = Harness();
    await h.pump(tester);
    await tester.tap(_subject('Organic chemistry'));
    expect(h.timer.calls, isEmpty);
  });

  testWidgets('pauses, resumes and stops', (tester) async {
    final h = Harness();
    await h.pump(tester);

    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(find.text('Paused for 4m'), findsOneWidget);

    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();

    expect(h.timer.calls, ['pause', 'resume', 'stop']);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('elapsed time follows the controller without notifications', (
    tester,
  ) async {
    final h = Harness();
    await h.pump(tester);
    h.timer.elapsed += const Duration(seconds: 1);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('1:24:08'), findsOneWidget);
  });

  testWidgets('shows the device badge, D-day, goal and Pomodoro', (
    tester,
  ) async {
    final h = Harness();
    h.timer.startedElsewhere = true;
    await h.pump(tester);
    expect(find.text('Running on another device'), findsOneWidget);
    expect(find.text('D-12'), findsOneWidget);
    expect(find.text('73%'), findsOneWidget);
    await tester.tap(find.byTooltip('Skip to the next phase'));
    expect(h.timer.calls, ['skip']);
  });

  testWidgets('adds a subject inline, and Escape cancels', (tester) async {
    final h = Harness();
    await h.pump(tester);

    await tester.tap(find.byTooltip('Add subject'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.byTooltip('Add subject'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Histology');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(h.timer.calls, ['create Histology']);
    expect(find.text('Histology'), findsOneWidget);
  });

  testWidgets('edits, moves and archives from the row menu', (tester) async {
    final h = Harness();
    await h.pump(tester);

    Future<void> choose(String subject, String action) async {
      await tester.tap(find.byTooltip('Options for $subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    await choose('Linear algebra', 'Move up');
    await choose('Reading', 'Archive');
    await choose('Thesis writing', 'Edit');
    await tester.enterText(find.byType(TextField), 'Dissertation');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(h.timer.calls, [
      'reorder 2,1,3,4,5,6',
      'archive 6 true',
      'update Dissertation',
    ]);
  });

  testWidgets('reorders by dragging a row', (tester) async {
    final h = Harness();
    await h.pump(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(_subject('Organic chemistry')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(h.timer.calls.single, startsWith('reorder 2,'));
  });

  testWidgets('restores an archived subject', (tester) async {
    final h = Harness();
    await h.pump(tester);
    await tester.tap(find.text('Archived (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore'));
    expect(h.timer.calls, ['archive 9 false']);
  });

  testWidgets('empty subject list offers to add one', (tester) async {
    final h = Harness(subjects: const []);
    await h.pump(tester);
    expect(find.text('No subjects yet'), findsOneWidget);
    expect(find.text('No subject selected'), findsOneWidget);
    final start = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(start.onPressed, isNull);
    await tester.tap(find.text('Add subject'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('loading subjects shows progress', (tester) async {
    final h = Harness(subjects: const []);
    h.timer.loading = true;
    await tester.pumpWidget(h.app);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('shows a notice once', (tester) async {
    final h = Harness();
    await h.pump(tester);
    h.timer
      ..notice = 'Stopped on your phone.'
      ..changed();
    await tester.pumpAndSettle();
    expect(find.text('Stopped on your phone.'), findsOneWidget);
    expect(h.timer.notice, isNull);
  });

  testWidgets('idle timer cannot be stopped', (tester) async {
    final h = Harness();
    h.timer
      ..phase = TimerPhase.idle
      ..active = null;
    await h.pump(tester);
    await tester.tap(find.text('Stop'));
    expect(h.timer.calls, isEmpty);
  });
}
