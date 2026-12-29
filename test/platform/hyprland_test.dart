import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/platform/hyprland.dart';

/// Answers like hyprctl; [lua] is false for versions before the Lua syntax.
class _Hyprctl {
  _Hyprctl({this.lua = true, bool floating = false})
    : window = {
        'address': '0xabc',
        'pid': 42,
        'monitor': 1,
        'floating': floating,
        'pinned': false,
        'at': [100, 200],
        'size': [900, 700],
      };

  final bool lua;
  final Map<String, dynamic> window;
  final dispatched = <String>[];

  Future<ProcessResult> call(String executable, List<String> args) async {
    expect(executable, 'hyprctl');
    ProcessResult reply(Object? out) => ProcessResult(0, 0, out, '');
    switch (args) {
      case ['clients', '-j']:
        return reply(
          jsonEncode([
            {'address': '0x1', 'pid': 7},
            window,
          ]),
        );
      case ['monitors', '-j']:
        return reply(
          jsonEncode([
            {
              'id': 1,
              'x': 1920,
              'y': 0,
              'width': 2560,
              'height': 1600,
              'scale': 1.6,
              'reserved': [0, 26, 0, 0],
            },
          ]),
        );
    }
    final command = args.skip(1).join(' ');
    if (command.startsWith('hl.') != lua) return reply('Invalid dispatcher');
    dispatched.add(command);
    if (command.contains('pin')) window['pinned'] = !window['pinned'];
    return reply('ok\n');
  }
}

void main() {
  const size = Size(340, 132);

  test(
    'floats, sizes, places and pins a tiled window, then undoes it',
    () async {
      final ctl = _Hyprctl();
      final hyprland = Hyprland(run: ctl.call, windowPid: 42);

      await hyprland.popOut(size);
      expect(ctl.dispatched, [
        'hl.dsp.window.float({ window = "address:0xabc", action = "on" })',
        'hl.dsp.window.resize({ window = "address:0xabc", x = 340, y = 132 })',
        // 1920 + 2560/1.6 - 340 - 16, and below the 26 px bar.
        'hl.dsp.window.move({ window = "address:0xabc", x = 3164, y = 42 })',
        'hl.dsp.window.pin({ window = "address:0xabc" })',
      ]);

      ctl.dispatched.clear();
      await hyprland.popIn();
      expect(ctl.dispatched, [
        'hl.dsp.window.pin({ window = "address:0xabc" })',
        'hl.dsp.window.float({ window = "address:0xabc", action = "off" })',
      ]);
    },
  );

  test('returns a floating window to its place', () async {
    final ctl = _Hyprctl(floating: true);
    final hyprland = Hyprland(run: ctl.call, windowPid: 42);
    await hyprland.popOut(size);
    ctl.dispatched.clear();
    await hyprland.popIn();
    expect(ctl.dispatched.skip(1), [
      'hl.dsp.window.resize({ window = "address:0xabc", x = 900, y = 700 })',
      'hl.dsp.window.move({ window = "address:0xabc", x = 100, y = 200 })',
    ]);
  });

  test('falls back to the syntax of older versions', () async {
    final ctl = _Hyprctl(lua: false);
    await Hyprland(run: ctl.call, windowPid: 42).popOut(size);
    expect(ctl.dispatched, [
      'togglefloating address:0xabc',
      'resizewindowpixel exact 340 132,address:0xabc',
      'movewindowpixel exact 3164 42,address:0xabc',
      'pin address:0xabc',
    ]);
  });

  test(
    'does nothing when hyprctl is missing or the window is hidden',
    () async {
      final missing = Hyprland(
        run: (_, _) async => throw const ProcessException('hyprctl', []),
      );
      await missing.popOut(size);
      await missing.popIn();
      final ctl = _Hyprctl();
      await Hyprland(run: ctl.call, windowPid: 1).popOut(size);
      expect(ctl.dispatched, isEmpty);
    },
  );

  test('is only used on Hyprland', () {
    expect(Hyprland.detect({}), isNull);
    expect(Hyprland.detect({'HYPRLAND_INSTANCE_SIGNATURE': 'x'}), isNotNull);
  });
}
