import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/platform/window_controller.dart';

void main() {
  test('window size survives a restart and is kept usable', () async {
    final dir = await Directory.systemTemp.createTemp('yptux-window');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/state/window.json');
    expect(await loadWindowSize(file), isNull);
    await saveWindowSize(file, const Size(900, 640));
    expect(await loadWindowSize(file), const Size(900, 640));
    await saveWindowSize(file, const Size(10, 10));
    expect(await loadWindowSize(file), WindowControllerImpl.minimumSize);
    await file.writeAsString('{');
    expect(await loadWindowSize(file), isNull);
  });
}
