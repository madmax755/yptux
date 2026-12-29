import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'palette.dart';

const fontFamily = 'Inter';
const displayFamily = 'InterDisplay';
const tabular = [FontFeature.tabularFigures()];

ThemeData buildTheme(Brightness brightness, [Palette? palette]) {
  final p =
      palette ??
      (brightness == Brightness.light ? Palette.light : Palette.dark);
  final radius = p.radius;
  final shape = RoundedRectangleBorder(borderRadius: radius);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: p.accent,
        brightness: brightness,
      ).copyWith(
        primary: p.accentText,
        onPrimary: p.raised,
        secondaryContainer: p.faint,
        onSecondaryContainer: p.ink,
        surface: p.canvas,
        onSurface: p.ink,
        onSurfaceVariant: p.muted,
        surfaceContainerLowest: p.canvas,
        surfaceContainerLow: p.surface,
        surfaceContainer: p.raised,
        surfaceContainerHigh: p.raised,
        surfaceContainerHighest: p.faint,
        outline: p.muted,
        outlineVariant: p.hairline,
        error: p.danger,
        surfaceTint: Colors.transparent,
      );

  TextStyle style(double size, FontWeight weight, {double height = 1.4}) =>
      TextStyle(
        fontFamily: fontFamily,
        fontSize: size,
        fontWeight: weight,
        height: height,
        color: p.ink,
        letterSpacing: size >= 18 ? -0.2 : 0,
      );

  final textTheme = TextTheme(
    displayLarge: style(
      96,
      FontWeight.w500,
      height: 1,
    ).copyWith(fontFamily: displayFamily, letterSpacing: -2),
    displaySmall: style(
      30,
      FontWeight.w500,
      height: 1.15,
    ).copyWith(fontFamily: displayFamily),
    headlineSmall: style(20, FontWeight.w600),
    titleLarge: style(18, FontWeight.w600),
    titleMedium: style(15, FontWeight.w600),
    titleSmall: style(13, FontWeight.w600),
    bodyLarge: style(14, FontWeight.w400),
    bodyMedium: style(13, FontWeight.w400),
    bodySmall: style(12, FontWeight.w400).copyWith(color: p.muted),
    labelLarge: style(13, FontWeight.w500),
    labelMedium: style(12, FontWeight.w500).copyWith(color: p.muted),
    labelSmall: style(11, FontWeight.w500).copyWith(color: p.muted),
  );

  WidgetStateProperty<BorderSide?> focusSide([Color? rest]) =>
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return BorderSide(color: p.ink, width: 2);
        }
        return rest == null ? null : BorderSide(color: rest);
      });

  ButtonStyle button({Color? background, Color? foreground, Color? border}) =>
      ButtonStyle(
        backgroundColor: background == null
            ? null
            : WidgetStateProperty.resolveWith(
                (s) => s.contains(WidgetState.disabled) ? p.faint : background,
              ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? p.muted : foreground,
        ),
        side: focusSide(border),
        shape: WidgetStatePropertyAll(shape),
        minimumSize: const WidgetStatePropertyAll(Size(64, 36)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 16),
        ),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
      );

  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    extensions: [p],
    fontFamily: fontFamily,
    textTheme: textTheme,
    scaffoldBackgroundColor: p.canvas,
    visualDensity: VisualDensity.standard,
    splashFactory: NoSplash.splashFactory,
    hoverColor: p.ink.withValues(alpha: 0.05),
    highlightColor: p.ink.withValues(alpha: 0.07),
    focusColor: p.ink.withValues(alpha: 0.10),
    dividerTheme: DividerThemeData(color: p.hairline, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: p.muted, size: 18),
    filledButtonTheme: FilledButtonThemeData(
      style: button(background: p.accent, foreground: p.onAccent),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button(foreground: p.ink, border: p.hairline),
    ),
    textButtonTheme: TextButtonThemeData(style: button(foreground: p.ink)),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? p.hairline : p.muted,
        ),
        side: focusSide(),
        shape: WidgetStatePropertyAll(shape),
        minimumSize: const WidgetStatePropertyAll(Size(32, 32)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
        iconSize: const WidgetStatePropertyAll(18),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.faint : null,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.ink : p.muted,
        ),
        side: focusSide(p.hairline),
        shape: WidgetStatePropertyAll(shape),
        textStyle: WidgetStatePropertyAll(textTheme.labelMedium),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12),
        ),
        visualDensity: VisualDensity.compact,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.onAccent : p.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accent : p.faint,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) {
        if (s.contains(WidgetState.focused)) return p.ink;
        return s.contains(WidgetState.selected) ? p.accent : p.muted;
      }),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accent : null,
      ),
      checkColor: WidgetStatePropertyAll(p.onAccent),
      side: BorderSide(color: p.muted, width: 1.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(min(4, p.cornerRadius)),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      isDense: true,
      filled: true,
      fillColor: p.raised,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      hintStyle: textTheme.bodyMedium!.copyWith(color: p.muted),
      labelStyle: textTheme.bodyMedium!.copyWith(color: p.muted),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.hairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.ink, width: 1.5),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.raised,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(p.cornerRadius * 5 / 3),
        side: BorderSide(color: p.hairline),
      ),
      titleTextStyle: textTheme.titleLarge,
      contentTextStyle: textTheme.bodyMedium,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.raised,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: p.hairline),
      ),
      textStyle: textTheme.bodyMedium,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(color: p.ink, borderRadius: radius),
      textStyle: textTheme.labelMedium!.copyWith(color: p.canvas),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.ink,
      contentTextStyle: textTheme.bodyMedium!.copyWith(color: p.canvas),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: shape,
      width: 420,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.accent,
      linearTrackColor: p.faint,
    ),
  );
}
