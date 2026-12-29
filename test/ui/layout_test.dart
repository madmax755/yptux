import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yptux/state/controllers.dart';

import 'support/demo.dart';
import 'support/harness.dart';

void main() {
  const sizes = [Size(720, 520), Size(1080, 720), Size(1920, 1080)];
  const pages = ['timer', 'stats', 'groups', 'plan', 'settings'];

  for (final size in sizes) {
    for (final theme in [ThemeChoice.light, ThemeChoice.dark]) {
      final label =
          '${size.width.toInt()}x${size.height.toInt()} ${theme.name}';

      for (final (i, page) in pages.indexed) {
        testWidgets('$page does not overflow at $label', (tester) async {
          final h = Harness(subjects: longSubjects);
          await h.settings.update(h.settings.value.copyWith(theme: theme));
          h.timer.startedElsewhere = true;
          h.sync
            ..online = false
            ..pending = 3
            ..stuck = 2;
          await h.pump(tester, size: size, textScale: 1.3);
          await pressControl(
            tester,
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
          );
          expect(tester.takeException(), isNull);

          // Scroll through, so content below the fold is laid out too.
          final scrollables = find.byType(Scrollable);
          if (scrollables.evaluate().isNotEmpty) {
            await tester.drag(scrollables.first, const Offset(0, -2000));
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('login does not overflow at $label', (tester) async {
        final h = Harness();
        await h.settings.update(h.settings.value.copyWith(theme: theme));
        h.auth
          ..phase = AuthPhase.signedOut
          ..error = 'Could not reach YPT. Check your connection and try again.';
        await h.pump(tester, size: size, textScale: 1.3);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('mini player fits its window', (tester) async {
    final h = Harness(subjects: longSubjects);
    h.window.mini = true;
    await h.pump(tester, size: const Size(340, 132), textScale: 1.3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dialogs fit the smallest window', (tester) async {
    final h = Harness();
    h.auth.phase = AuthPhase.signedOut;
    await h.pump(tester, size: const Size(720, 520), textScale: 1.3);
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
