import 'dart:math';
import 'dart:typed_data';

/// The tray mark, drawn in code with the geometry of `assets/icon.svg`.
enum TrayLook {
  idle(0x6B7280),
  running(0xF0563A),
  paused(0xD98E04);

  const TrayLook(this.background);
  final int background;
}

/// A [size]² ARGB32 image in network byte order, as StatusNotifierItem wants.
Uint8List trayPixmap(int size, TrayLook look) {
  const samples = 4;
  final data = Uint8List(size * size * 4);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      var covered = 0;
      var white = 0;
      for (var sy = 0; sy < samples; sy++) {
        for (var sx = 0; sx < samples; sx++) {
          final u = (x + (sx + 0.5) / samples) * 512 / size;
          final v = (y + (sy + 0.5) / samples) * 512 / size;
          if (!_inBackground(u, v)) continue;
          covered++;
          if (_inMark(u, v, paused: look == TrayLook.paused)) white++;
        }
      }
      if (covered == 0) continue;
      final at = (y * size + x) * 4;
      data[at] = (255 * covered / (samples * samples)).round();
      for (var channel = 0; channel < 3; channel++) {
        final base = (look.background >> (16 - 8 * channel)) & 0xFF;
        data[at + 1 + channel] = (base + (255 - base) * white / covered)
            .round();
      }
    }
  }
  return data;
}

// Coordinates are in the SVG's 512 unit square.

bool _inBackground(double x, double y) =>
    _distanceToBox(x, y, 128, 128, 384, 384) <= 112;

bool _inMark(double x, double y, {required bool paused}) {
  final ring = (sqrt(pow(x - 256, 2) + pow(y - 278, 2)) - 138).abs() <= 24;
  final crown = _distanceToBox(x, y, 244, 82, 268, 122) <= 12;
  final centre = paused
      ? _distanceToBox(x, y, 220, 238, 220, 318) <= 18 ||
            _distanceToBox(x, y, 292, 238, 292, 318) <= 18
      : _distanceToLine(x, y, 256, 278, 318, 216) <= 22;
  return ring || crown || centre;
}

double _distanceToBox(
  double x,
  double y,
  double left,
  double top,
  double right,
  double bottom,
) {
  final dx = max(max(left - x, x - right), 0);
  final dy = max(max(top - y, y - bottom), 0);
  return sqrt(dx * dx + dy * dy);
}

double _distanceToLine(
  double x,
  double y,
  double x1,
  double y1,
  double x2,
  double y2,
) {
  final dx = x2 - x1, dy = y2 - y1;
  final t = (((x - x1) * dx + (y - y1) * dy) / (dx * dx + dy * dy)).clamp(0, 1);
  return sqrt(pow(x - x1 - t * dx, 2) + pow(y - y1 - t * dy, 2));
}
