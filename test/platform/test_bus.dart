import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';

/// A private bus without activatable services, so tests never reach the
/// desktop's keyring or notification daemon.
class TestBus {
  TestBus._(this._daemon, this._dir, this.address);

  final Process _daemon;
  final Directory _dir;
  final String address;
  final _clients = <DBusClient>[];

  /// Null when there is no `dbus-daemon`.
  static Future<TestBus?> start() async {
    final dir = await Directory.systemTemp.createTemp('yptux-bus');
    final config = File('${dir.path}/bus.conf');
    await config.writeAsString('''
<busconfig>
  <type>session</type>
  <listen>unix:tmpdir=${dir.path}</listen>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
''');
    try {
      final daemon = await Process.start('dbus-daemon', [
        '--config-file=${config.path}',
        '--nofork',
        '--print-address=1',
      ]);
      final address = await daemon.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first;
      return TestBus._(daemon, dir, address);
    } on ProcessException {
      await dir.delete(recursive: true);
      return null;
    }
  }

  DBusClient client() {
    final client = DBusClient(DBusAddress(address));
    _clients.add(client);
    return client;
  }

  Future<void> stop() async {
    for (final client in _clients) {
      await client.close();
    }
    _daemon.kill();
    await _daemon.exitCode;
    await _dir.delete(recursive: true);
  }
}

/// Runs [body] with a fresh bus, or marks the test skipped.
Future<void> withBus(
  void Function(String reason) skip,
  Future<void> Function(TestBus bus) body,
) async {
  final bus = await TestBus.start();
  if (bus == null) return skip('dbus-daemon is not installed');
  try {
    await body(bus);
  } finally {
    await bus.stop();
  }
}

Future<void> eventually(bool Function() condition) async {
  for (var i = 0; i < 200 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  if (!condition()) throw StateError('condition never became true');
}
