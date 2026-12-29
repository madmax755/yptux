import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Offset, Rect, Size;
import 'package:window_manager/window_manager.dart';

import '../state/controllers.dart';
import 'hyprland.dart';
import '../storage/json_store.dart';

/// Wayland compositors ignore some requests (position, always on top); every
/// call here is still safe to make.
class WindowControllerImpl extends WindowController with WindowListener {
  WindowControllerImpl({required this.stateFile, this._trayAvailable}) {
    _trayAvailable?.addListener(notifyListeners);
  }

  static const defaultSize = Size(1080, 720);
  static const minimumSize = Size(720, 520);
  static const miniSize = Size(340, 132);
  static const _unlimited = Size(-1, -1);

  /// Where the window size is remembered.
  final File stateFile;
  final ValueListenable<bool>? _trayAvailable;

  /// Called when the user closes the window; decide between [hide] and [quit].
  /// Closing quits while this is null.
  VoidCallback? onCloseRequested;

  bool _mini = false;
  bool _quitting = false;
  Rect? _restore;
  final _hyprland = Hyprland.detect();
  Timer? _saveTimer;
  Future<void>? _saving;

  @override
  bool get mini => _mini;

  @override
  bool get trayAvailable => _trayAvailable?.value ?? false;

  /// Call after `WidgetsFlutterBinding.ensureInitialized`. The runner shows the
  /// window on the first frame.
  Future<void> init() async {
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
      WindowOptions(
        size: await loadWindowSize(stateFile) ?? defaultSize,
        minimumSize: minimumSize,
        title: 'yptux',
      ),
    );
    // A tiling desktop has no use for a title bar.
    if (_hyprland != null) await windowManager.setAsFrameless();
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);
  }

  @override
  Future<void> setMini(bool mini) async {
    if (mini == _mini) return;
    if (mini) {
      if (await windowManager.isMaximized()) await windowManager.unmaximize();
      _restore = await windowManager.getBounds();
      _saveTimer?.cancel();
      _mini = true;
      // Equal limits instead of setResizable(false), with which GTK shrinks the
      // window to the view's natural size.
      await windowManager.setMinimumSize(miniSize);
      await windowManager.setMaximumSize(miniSize);
      await windowManager.setSize(miniSize);
      await windowManager.setAsFrameless();
      await windowManager.setAlwaysOnTop(true);
      await _hyprland?.popOut(miniSize);
    } else {
      await windowManager.setAlwaysOnTop(false);
      if (_hyprland == null) {
        await windowManager.setTitleBarStyle(TitleBarStyle.normal);
      }
      await windowManager.setMaximumSize(_unlimited);
      await windowManager.setMinimumSize(minimumSize);
      final Offset? position = _restore?.topLeft;
      await windowManager.setSize(_restore?.size ?? defaultSize);
      if (position != null) await windowManager.setPosition(position);
      await _hyprland?.popIn();
      _mini = false;
    }
    notifyListeners();
  }

  Future<void> show() async {
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> hide() => windowManager.hide();

  /// Saves the window size and ends the process; callers finish their own
  /// writes first.
  ///
  /// Not windowManager.destroy(): disposing the view while a frame is being
  /// drawn aborts inside Flutter's GTK embedder ("g_mutex_clear() called on
  /// uninitialised or locked mutex"), which happens on any quit that changes
  /// what is on screen, such as quitting with the timer running.
  Future<void> quit() async {
    if (_quitting) return;
    _quitting = true;
    windowManager.removeListener(this);
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      _saving = _save();
    }
    // Also one already under way, or it leaves half a file behind.
    await _saving;
    exit(0);
  }

  @override
  void onWindowClose() {
    final handler = onCloseRequested;
    handler == null ? unawaited(quit()) : handler();
  }

  @override
  void onWindowResize() {
    if (_mini) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(
      const Duration(milliseconds: 500),
      () => _saving = _save(),
    );
  }

  Future<void> _save() async {
    if (_mini || await windowManager.isMaximized()) return;
    await saveWindowSize(stateFile, await windowManager.getSize());
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _trayAvailable?.removeListener(notifyListeners);
    windowManager.removeListener(this);
    super.dispose();
  }
}

/// The remembered size, never below the minimum; null if there is none.
Future<Size?> loadWindowSize(File file) async {
  try {
    final json = jsonDecode(await file.readAsString());
    if (json case {'width': final num width, 'height': final num height}) {
      const min = WindowControllerImpl.minimumSize;
      return Size(
        width < min.width ? min.width : width.toDouble(),
        height < min.height ? min.height : height.toDouble(),
      );
    }
  } on Exception {
    // Missing or damaged: use the default.
  }
  return null;
}

Future<void> saveWindowSize(File file, Size size) async {
  try {
    await file.parent.create(recursive: true);
    await FileJsonStore(file)
        .write({'width': size.width, 'height': size.height});
  } on FileSystemException {
    // Not worth bothering the user about.
  }
}
