import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../state/controllers.dart';

/// Colour tokens that Material's [ColorScheme] has no good slot for.
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.canvas,
    required this.surface,
    required this.raised,
    required this.hairline,
    required this.ink,
    required this.muted,
    required this.faint,
    required this.accent,
    required this.accentText,
    required this.onAccent,
    required this.danger,
    this.cornerRadius = 6,
  });

  /// Derives every token from the few colours a desktop theme defines, keeping
  /// text readable whatever the theme.
  factory Palette.fromDesktop(DesktopTheme theme) {
    final canvas = Color(theme.background);
    final accent = Color(theme.accent);
    final ink = _readable(Color(theme.foreground), canvas, 7);
    Color toward(double amount) => Color.lerp(canvas, ink, amount)!;
    final raised = toward(0.07);
    // Text also sits on the raised surfaces, the harder case.
    return Palette(
      canvas: canvas,
      surface: toward(0.035),
      raised: raised,
      hairline: toward(0.16),
      ink: ink,
      muted: _readable(toward(0.6), raised, 4.5),
      faint: toward(0.11),
      accent: accent,
      accentText: _readable(accent, raised, 4.5),
      onAccent: accent.computeLuminance() > 0.179 ? Colors.black : Colors.white,
      danger: _readable(
        Color(theme.danger ?? (theme.light ? light : dark).danger.toARGB32()),
        raised,
        4.5,
      ),
      cornerRadius: theme.cornerRadius,
    );
  }

  /// [color], moved toward black or white until it has [ratio] on [background].
  static Color _readable(Color color, Color background, double ratio) {
    final back = background.computeLuminance();
    final end = back > 0.179 ? Colors.black : Colors.white;
    for (var step = 0; step <= 20; step++) {
      final candidate = Color.lerp(color, end, step / 20)!;
      final front = candidate.computeLuminance();
      if ((max(front, back) + 0.05) / (min(front, back) + 0.05) >= ratio) {
        return candidate;
      }
    }
    return end;
  }

  static const coral = Color(0xFFF0563A);

  static const light = Palette(
    canvas: Color(0xFFFBFAF9),
    surface: Color(0xFFF3F1EF),
    raised: Color(0xFFFFFFFF),
    hairline: Color(0xFFE2DEDA),
    ink: Color(0xFF1C1A19),
    muted: Color(0xFF605B57),
    faint: Color(0xFFE9E6E3),
    accent: coral,
    accentText: Color(0xFFB4361C),
    onAccent: Color(0xFF200A05),
    danger: Color(0xFFB3261E),
  );

  static const dark = Palette(
    canvas: Color(0xFF141312),
    surface: Color(0xFF1A1918),
    raised: Color(0xFF21201E),
    hairline: Color(0xFF32302D),
    ink: Color(0xFFF1EEEB),
    muted: Color(0xFFA8A29C),
    faint: Color(0xFF282624),
    accent: coral,
    accentText: Color(0xFFFF7D64),
    onAccent: Color(0xFF200A05),
    danger: Color(0xFFFF897D),
  );

  /// Window background.
  final Color canvas;

  /// Side panes: rail and subject list.
  final Color surface;

  /// Dialogs, menus, inputs.
  final Color raised;
  final Color hairline;
  final Color ink;
  final Color muted;

  /// Empty tracks and empty heatmap cells.
  final Color faint;
  final Color accent;

  /// The accent darkened or lightened until it passes AA as text.
  final Color accentText;
  final Color onAccent;
  final Color danger;

  /// Of panels, buttons and dialogs.
  final double cornerRadius;

  BorderRadius get radius => BorderRadius.circular(cornerRadius);

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

extension PaletteContext on BuildContext {
  Palette get palette => Theme.of(this).extension<Palette>()!;
  TextTheme get text => Theme.of(this).textTheme;
}
