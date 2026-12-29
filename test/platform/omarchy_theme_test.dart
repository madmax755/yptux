import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/platform/omarchy_theme.dart';

const _night = '''
mode = "dark"
accent = "#7aa2f7"  # blue
background = "#1a1b26"
foreground = '#a9b1d6'
red = "#f7768e"
''';
const _latte =
    'accent = "#1e66f5"\nbackground = "#eff1f5"\n'
    'foreground = "#4c4f69"\n';

void main() {
  test('reads a palette', () {
    final theme = parseOmarchyTheme(_night)!;
    expect(theme.light, isFalse);
    expect(theme.accent, 0xFF7AA2F7);
    expect(theme.foreground, 0xFFA9B1D6);
    expect(theme.danger, 0xFFF7768E);
  });

  test('works out light themes without a mode', () {
    expect(parseOmarchyTheme(_latte)!.light, isTrue);
    expect(parseOmarchyTheme('mode = "dark"\n$_latte')!.light, isFalse);
  });

  test('ignores a file without the essentials', () {
    expect(parseOmarchyTheme('accent = "#ffffff"'), isNull);
    expect(parseOmarchyTheme('not toml at all'), isNull);
  });

  test('follows a theme change, replaced as a whole', () async {
    final root = await Directory.systemTemp.createTemp('omarchy');
    addTearDown(() => root.delete(recursive: true));
    Future<void> install(String colours) async {
      final next = await Directory('${root.path}/next').create();
      await File('${next.path}/colors.toml').writeAsString(colours);
      final theme = Directory('${root.path}/theme');
      if (await theme.exists()) await theme.delete(recursive: true);
      await next.rename(theme.path);
    }

    await install(_night);
    final theme = OmarchyTheme(
      directory: root,
      run: (_, _) async => ProcessResult(0, 0, '{"int": 8}', ''),
    );
    addTearDown(theme.dispose);
    await theme.start();
    expect(theme.value!.light, isFalse);
    expect(theme.value!.cornerRadius, 8);

    await install(_latte);
    for (var i = 0; i < 40 && !theme.value!.light; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(theme.value!.light, isTrue);
  });

  test('stays out of the way on other desktops', () async {
    final theme = OmarchyTheme(directory: Directory('/nonexistent/omarchy'));
    addTearDown(theme.dispose);
    await theme.start();
    expect(theme.value, isNull);
  });
}
