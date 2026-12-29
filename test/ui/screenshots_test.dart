import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:yptux/platform/omarchy_theme.dart';
import 'package:yptux/state/controllers.dart';

import 'support/demo.dart';
import 'support/harness.dart';

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final path in paths) {
      final bytes = File(path).readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await load('Inter', [
    for (final w in ['Regular', 'Medium', 'SemiBold'])
      'assets/fonts/Inter-$w.otf',
  ]);
  await load('InterDisplay', ['assets/fonts/InterDisplay-Medium.otf']);
  final flutter = Platform.environment['FLUTTER_ROOT']!;
  await load('MaterialIcons', [
    '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
}

Future<void> _save(WidgetTester tester, String name) async {
  final view = tester.binding.renderViews.first;
  await tester.runAsync(() async {
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(view.paintBounds);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/shots/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  final enabled = Platform.environment['YPTUX_SHOTS'] == '1';

  setUpAll(() async {
    if (enabled) await _loadFonts();
  });

  // YPTUX_THEMES: a directory of Omarchy themes to photograph as well.
  final themes = Platform.environment['YPTUX_THEMES'];
  if (enabled && themes != null) {
    for (final directory in Directory(themes).listSync()) {
      final name = directory.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      final colours = File('${directory.path}/colors.toml');
      if (!colours.existsSync()) continue;
      testWidgets('timer in $name', (tester) async {
        debugDisableShadows = false;
        final h = Harness()
          ..desktopTheme.value = parseOmarchyTheme(colours.readAsStringSync());
        await h.settings.update(
          h.settings.value.copyWith(theme: ThemeChoice.system),
        );
        await h.pump(tester, size: const Size(1080, 720));
        await _save(tester, 'omarchy-$name');
        debugDisableShadows = true;
      });
    }
  }

  for (final theme in [ThemeChoice.light, ThemeChoice.dark]) {
    final mode = theme.name;

    Future<Harness> open(
      WidgetTester tester, {
      Size size = const Size(1080, 720),
      void Function(Harness h)? setup,
    }) async {
      // Real shadows would otherwise be drawn as black blocks.
      debugDisableShadows = false;
      final h = Harness();
      await h.settings.update(h.settings.value.copyWith(theme: theme));
      setup?.call(h);
      await h.pump(tester, size: size);
      return h;
    }

    void shot(String name, Future<void> Function(WidgetTester) body) {
      testWidgets('$name $mode', skip: !enabled, (tester) async {
        await body(tester);
        await _save(tester, '$name-$mode');
        debugDisableShadows = true;
      });
    }

    for (final (i, name) in [
      'timer',
      'stats',
      'groups',
      'plan',
      'settings',
    ].indexed) {
      shot(name, (tester) async {
        await open(tester);
        if (i > 0) {
          await pressControl(
            tester,
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
          );
        }
      });
    }

    shot('mini', (tester) async {
      await open(
        tester,
        size: const Size(340, 132),
        setup: (h) => h.window.mini = true,
      );
    });
    shot('timer-narrow', (tester) async {
      await open(tester, size: const Size(720, 900));
    });
    shot('timer-wide', (tester) async {
      await open(tester, size: const Size(1920, 1080));
    });
    shot('timer-idle-offline', (tester) async {
      await open(
        tester,
        setup: (h) {
          h.timer
            ..phase = TimerPhase.idle
            ..active = null
            ..elapsed = Duration.zero
            ..pomodoroEnabled = false;
          h.sync
            ..online = false
            ..pending = 2;
        },
      );
    });
    for (final (i, name) in ['timer', 'stats', 'groups', 'plan'].indexed) {
      shot('small-$name', (tester) async {
        final h = Harness(subjects: longSubjects);
        await h.settings.update(h.settings.value.copyWith(theme: theme));
        h.sync.stuck = 1;
        await h.pump(tester, size: const Size(720, 520), textScale: 1.3);
        if (i > 0) {
          await pressControl(
            tester,
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
          );
        }
      });
    }
    shot('editor', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Add subject'));
      await tester.pumpAndSettle();
    });
    shot('dialog', (tester) async {
      await open(tester, setup: (h) => h.auth.phase = AuthPhase.signedOut);
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();
    });
    shot('login', (tester) async {
      await open(tester, setup: (h) => h.auth.phase = AuthPhase.signedOut);
    });
  }
}
