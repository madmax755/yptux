import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Size;

typedef RunProcess = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

/// Hyprland tiles every window and ignores a client's own requests for size and
/// staying on top, so the mini player has to be floated and pinned through
/// `hyprctl`. Failures leave the window tiled, which is still usable.
class Hyprland {
  Hyprland({this._run = Process.run, int? windowPid}) : _pid = windowPid ?? pid;

  /// Null on any other desktop.
  static Hyprland? detect([Map<String, String>? environment]) =>
      (environment ?? Platform.environment).containsKey(
        'HYPRLAND_INSTANCE_SIGNATURE',
      )
      ? Hyprland()
      : null;

  static const _margin = 16;

  final RunProcess _run;
  final int _pid;

  /// How the window was before [popOut].
  Map<String, dynamic>? _before;

  /// Floats the window at [size] in the top right corner, on every workspace.
  Future<void> popOut(Size size) async {
    final window = await _window();
    if (window == null) return;
    _before = window;
    final (width, height) = (size.width.round(), size.height.round());
    if (window['floating'] != true) await _float(window, on: true);
    await _resize(window, width, height);
    final corner = await _topRight(window['monitor'], width);
    if (corner != null) await _move(window, corner.x, corner.y);
    if (window['pinned'] != true) await _togglePin(window);
  }

  /// Puts the window back the way it was.
  Future<void> popIn() async {
    final before = _before;
    final window = await _window();
    _before = null;
    if (window == null || before == null) return;
    if (window['pinned'] == true && before['pinned'] != true) {
      await _togglePin(window);
    }
    if (before['floating'] != true) {
      await _float(window, on: false);
    } else if (before case {
      'size': [final int width, final int height],
      'at': [final int x, final int y],
    }) {
      await _resize(window, width, height);
      await _move(window, x, y);
    }
  }

  Future<Map<String, dynamic>?> _window() async =>
      (await _list('clients'))
          .where((c) => c['pid'] == _pid && c['address'] is String)
          .firstOrNull;

  Future<Point<int>?> _topRight(Object? monitorId, int width) async {
    final monitor = (await _list('monitors'))
        .where((m) => m['id'] == monitorId)
        .firstOrNull;
    if (monitor case {
      'x': final int x,
      'y': final int y,
      'width': final int pixelWidth,
      'height': final int pixelHeight,
    }) {
      final rotated = (monitor['transform'] as int? ?? 0).isOdd;
      final scale = (monitor['scale'] as num? ?? 1).toDouble();
      final (top, right) = switch (monitor['reserved']) {
        [_, final int top, final int right, _] => (top, right),
        _ => (0, 0),
      };
      final span = (rotated ? pixelHeight : pixelWidth) ~/ scale;
      return Point(x + span - right - width - _margin, y + top + _margin);
    }
    return null;
  }

  Future<void> _float(Map<String, dynamic> window, {required bool on}) =>
      _dispatch(
        window,
        'float',
        'action = "${on ? 'on' : 'off'}"',
        (w) => ['togglefloating', w],
      );

  Future<void> _togglePin(Map<String, dynamic> window) =>
      _dispatch(window, 'pin', '', (w) => ['pin', w]);

  Future<void> _resize(Map<String, dynamic> window, int width, int height) =>
      _dispatch(
        window,
        'resize',
        'x = $width, y = $height',
        (w) => ['resizewindowpixel', 'exact $width $height,$w'],
      );

  Future<void> _move(Map<String, dynamic> window, int x, int y) => _dispatch(
    window,
    'move',
    'x = $x, y = $y',
    (w) => ['movewindowpixel', 'exact $x $y,$w'],
  );

  /// Current versions take Lua; older ones reject it and get [legacy].
  Future<void> _dispatch(
    Map<String, dynamic> window,
    String action,
    String options,
    List<String> Function(String window) legacy,
  ) async {
    final target = 'address:${window['address']}';
    final arguments = [
      'window = "$target"',
      if (options.isNotEmpty) options,
    ].join(', ');
    final reply = await _hyprctl([
      'dispatch',
      'hl.dsp.window.$action({ $arguments })',
    ]);
    if (reply?.trim() != 'ok') await _hyprctl(['dispatch', ...legacy(target)]);
  }

  Future<List<Map<String, dynamic>>> _list(String what) async {
    final reply = await _hyprctl([what, '-j']);
    if (reply == null) return const [];
    try {
      final json = jsonDecode(reply);
      return json is List
          ? json.whereType<Map<String, dynamic>>().toList()
          : [];
    } on FormatException {
      return const [];
    }
  }

  Future<String?> _hyprctl(List<String> arguments) async {
    try {
      final result = await _run('hyprctl', arguments);
      return result.exitCode == 0 ? '${result.stdout}' : null;
    } on ProcessException {
      return null;
    }
  }
}
