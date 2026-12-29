// Runs the Linux integrations around a placeholder timer, for checking them on
// a real desktop: flutter run -t tool/platform_smoke.dart
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:yptux/platform/control_service.dart';
import 'package:yptux/platform/notifier.dart';
import 'package:yptux/platform/platform_services.dart';
import 'package:yptux/platform/secret_store.dart';
import 'package:yptux/platform/session_monitor.dart';
import 'package:yptux/platform/tray.dart';
import 'package:yptux/platform/window_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final data = Directory('${Platform.environment['HOME']}/.local/share/yptux');

  var state = const TrayState(title: 'yptux', running: false, paused: false);
  final ready = Completer<void>();
  final tray = StatusNotifierTray();
  final window = WindowControllerImpl(
    stateFile: File('${data.path}/window.json'),
    trayAvailable: tray.available,
  );
  final notifier = DesktopNotifier();

  Future<void> show(TrayState next) async {
    state = next;
    print('timer: ${next.title}');
    await tray.update(next);
    await notifier.show('yptux', next.title);
  }

  Future<void> toggle() => show(
    state.running
        ? const TrayState(title: 'Paused', running: false, paused: true)
        : const TrayState(title: 'Running', running: true, paused: false),
  );
  Future<void> stop() =>
      show(const TrayState(title: 'Idle', running: false, paused: false));

  final control = DbusControlService();
  final first = await control.start(
    onCommand: (command) async {
      await ready.future;
      print('command: ${command.name}');
      switch (command) {
        case RemoteCommand.toggle:
          await toggle();
        case RemoteCommand.stop:
          await stop();
        case RemoteCommand.show:
          await window.show();
        case RemoteCommand.mini:
          await window.setMini(!window.mini);
      }
    },
    status: () => {'state': state.title.toLowerCase(), 'subject': state.title},
  );
  if (!first) {
    print('already running');
    exit(0);
  }

  await window.init();
  window.onCloseRequested = () {
    print('close requested, tray: ${window.trayAvailable}');
    window.trayAvailable ? window.hide() : window.quit();
  };
  final secrets = await openSecretStore(data);
  print('secrets: ${secrets.backend.name}');
  final hasTray = await tray.start(
    (command) => switch (command) {
      TrayCommand.showWindow => window.show(),
      TrayCommand.toggle => toggle(),
      TrayCommand.stop => stop(),
      TrayCommand.mini => window.setMini(!window.mini),
      TrayCommand.quit => window.quit(),
    },
  );
  print('tray: $hasTray');
  await DbusSessionMonitor().start(
    onSleep: () async => print('sleep'),
    onWake: () => print('wake'),
    onLock: () => print('lock'),
  );
  ready.complete();

  runApp(
    const ColoredBox(
      color: Color(0xFF141414),
      child: Center(
        child: Text(
          'yptux platform smoke test',
          textDirection: TextDirection.ltr,
          style: TextStyle(color: Color(0xFFF0563A), fontSize: 20),
        ),
      ),
    ),
  );
}
