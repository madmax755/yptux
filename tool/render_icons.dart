// Renders packaging/icons from the drawing the tray uses, which follows
// assets/icon.svg: dart run tool/render_icons.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:yptux/platform/tray_icon.dart';

void main() {
  for (final size in [16, 24, 32, 48, 64, 128, 256, 512]) {
    final file = File(
      'packaging/icons/hicolor/${size}x$size/apps/io.github.yptux.png',
    );
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(_png(size, trayPixmap(size, TrayLook.running)));
  }
}

List<int> _png(int size, Uint8List argb) {
  // Each scanline: filter byte 0, then RGBA.
  final rows = BytesBuilder();
  for (var y = 0; y < size; y++) {
    rows.addByte(0);
    for (var x = 0; x < size; x++) {
      final at = (y * size + x) * 4;
      rows
        ..add(Uint8List.sublistView(argb, at + 1, at + 4))
        ..addByte(argb[at]);
    }
  }
  final header = ByteData(13)
    ..setUint32(0, size)
    ..setUint32(4, size)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 6); // RGBA
  return [
    ...[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
    ..._chunk('IHDR', header.buffer.asUint8List()),
    ..._chunk('IDAT', zlib.encode(rows.takeBytes())),
    ..._chunk('IEND', const []),
  ];
}

List<int> _chunk(String type, List<int> data) {
  final body = [...type.codeUnits, ...data];
  var crc = 0xFFFFFFFF;
  for (final byte in body) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc >> 1) ^ (0xEDB88320 & -(crc & 1));
    }
  }
  Uint8List word(int value) =>
      (ByteData(4)..setUint32(0, value)).buffer.asUint8List();
  return [...word(data.length), ...body, ...word(crc ^ 0xFFFFFFFF)];
}
