import 'package:material_ui/material_ui.dart';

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
  });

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
