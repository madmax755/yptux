import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../state/controllers.dart';
import 'hyprland.dart' show RunProcess;

/// Follows Omarchy's desktop theme live. Null on every other desktop.
class OmarchyTheme extends ValueNotifier<DesktopTheme?> {
  OmarchyTheme({required this.directory, this._run = Process.run})
    : super(null);

  factory OmarchyTheme.fromEnvironment() {
    final env = Platform.environment;
    final state = env['XDG_STATE_HOME'] ?? '${env['HOME']}/.local/state';
    return OmarchyTheme(
      directory: Directory(p.join(state, 'omarchy', 'current')),
    );
  }

  /// Holds `theme`, which is replaced as a whole on every theme change. That is
  /// why the parent is watched and not the file.
  final Directory directory;
  final RunProcess _run;
  StreamSubscription<FileSystemEvent>? _watch;
  Timer? _settle;

  Future<void> start() async {
    if (!await directory.exists()) return;
    _watch = directory.watch().listen((_) {
      // A change arrives as several events, the first before it is complete.
      _settle?.cancel();
      _settle = Timer(const Duration(milliseconds: 150), _reload);
    }, onError: (_) {});
    await _reload();
  }

  Future<void> _reload() async {
    final theme = Directory(p.join(directory.path, 'theme'));
    try {
      final text = await File(p.join(theme.path, 'colors.toml')).readAsString();
      value = parseOmarchyTheme(
        text,
        lightFile: await File(p.join(theme.path, 'light.mode')).exists(),
        cornerRadius: await _rounding(),
      );
    } on FileSystemException {
      // Between two themes, or none set: keep the current look.
    }
  }

  /// Windows are square on Omarchy unless the theme or the user rounds them.
  Future<double> _rounding() async {
    try {
      final result = await _run('hyprctl', [
        '-j',
        'getoption',
        'decoration:rounding',
      ]);
      if (jsonDecode('${result.stdout}') case {'int': final int rounding}) {
        return rounding.clamp(0, 12).toDouble();
      }
    } on ProcessException {
      // Not running under Hyprland.
    } on FormatException {
      // An error message instead of JSON.
    }
    return 0;
  }

  @override
  void dispose() {
    _settle?.cancel();
    _watch?.cancel();
    super.dispose();
  }
}

final _entry = RegExp(
  r'''^\s*([a-z0-9_]+)\s*=\s*(["']?)(#[0-9a-fA-F]{6}|light|dark)\2\s*(#.*)?$''',
);

/// Null when the essential colours are missing.
@visibleForTesting
DesktopTheme? parseOmarchyTheme(
  String toml, {
  bool lightFile = false,
  double cornerRadius = 0,
}) {
  final values = <String, String>{
    for (final line in const LineSplitter().convert(toml))
      if (_entry.firstMatch(line) case final match?) match[1]!: match[3]!,
  };
  int? color(String key) => switch (values[key]) {
    final value? when value.startsWith('#') =>
      0xFF000000 | int.parse(value.substring(1), radix: 16),
    _ => null,
  };

  final background = color('background');
  final foreground = color('foreground');
  final accent = color('accent');
  if (background == null || foreground == null || accent == null) return null;
  final brightness =
      (background >> 16 & 0xFF) +
      (background >> 8 & 0xFF) +
      (background & 0xFF);
  return DesktopTheme(
    light: switch (values['mode'] ?? values['theme_type']) {
      'light' => true,
      'dark' => false,
      _ => lightFile || brightness > 382,
    },
    background: background,
    foreground: foreground,
    accent: accent,
    danger: color('red'),
    cornerRadius: cornerRadius,
  );
}
