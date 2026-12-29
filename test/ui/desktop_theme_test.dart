import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yptux/state/controllers.dart';
import 'package:yptux/ui/theme/palette.dart';

import 'support/harness.dart';

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  test('text stays readable with any colours', () {
    final random = Random(1);
    int colour() => 0xFF000000 | random.nextInt(0x1000000);
    for (var i = 0; i < 500; i++) {
      final p = Palette.fromDesktop(
        DesktopTheme(
          light: random.nextBool(),
          background: colour(),
          foreground: colour(),
          accent: colour(),
          danger: colour(),
        ),
      );
      // Mid-tone backgrounds cannot reach 7 with any colour.
      expect(_contrast(p.ink, p.canvas), greaterThan(4.5));
      expect(_contrast(p.onAccent, p.accent), greaterThan(4.5));
    }
  });

  testWidgets('system follows the desktop, an explicit choice does not', (
    tester,
  ) async {
    const night = DesktopTheme(
      light: false,
      background: 0xFF1A1B26,
      foreground: 0xFFA9B1D6,
      accent: 0xFF7AA2F7,
    );
    final h = Harness();
    await h.settings.update(
      h.settings.value.copyWith(theme: ThemeChoice.system),
    );
    await h.pump(tester);
    Color canvas() =>
        tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor ??
        Theme.of(tester.element(find.byType(Scaffold).first))
            .scaffoldBackgroundColor;

    h.desktopTheme.value = night;
    await tester.pumpAndSettle();
    expect(canvas(), const Color(0xFF1A1B26));

    await h.settings.update(
      h.settings.value.copyWith(theme: ThemeChoice.light),
    );
    await tester.pumpAndSettle();
    expect(canvas(), Palette.light.canvas);
  });
}
