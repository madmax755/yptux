import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/platform/session_monitor.dart';

import 'test_bus.dart';

final _sessionPath = DBusObjectPath('/org/freedesktop/login1/session/_1');

/// logind: hands out inhibitor descriptors for [inhibited].
class _Logind extends DBusObject {
  _Logind(this.inhibited) : super(DBusObjectPath('/org/freedesktop/login1'));

  final File inhibited;
  final _sent = <RandomAccessFile>[];

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.name != 'Inhibit') {
      return DBusMethodSuccessResponse([_sessionPath]);
    }
    final file = await inhibited.open();
    _sent.add(file);
    return DBusMethodSuccessResponse([
      DBusUnixFd(ResourceHandle.fromFile(file)),
    ]);
  }

  /// Closes our copies, leaving only those the client holds.
  Future<void> closeSent() async {
    for (final file in _sent.toList()) {
      await file.close();
      _sent.remove(file);
    }
  }

  Future<void> sleep(bool sleeping) => emitSignal(
    'org.freedesktop.login1.Manager',
    'PrepareForSleep',
    [DBusBoolean(sleeping)],
  );
}

int _descriptorsOn(File file) =>
    Directory('/proc/self/fd')
        .listSync(followLinks: false)
        .whereType<Link>()
        .where((link) {
          try {
            return link.targetSync() == file.path;
          } on FileSystemException {
            return false;
          }
        })
        .length;

void main() {
  test('holds the sleep inhibitor until onSleep is done', () async {
    await withBus(markTestSkipped, (bus) async {
      final dir = await Directory.systemTemp.createTemp('yptux-logind');
      addTearDown(() => dir.delete(recursive: true));
      final inhibited = File('${dir.resolveSymbolicLinksSync()}/inhibit')
        ..createSync();
      final server = bus.client();
      final logind = _Logind(inhibited);
      final session = DBusObject(_sessionPath);
      await server.registerObject(logind);
      await server.registerObject(session);
      await server.requestName('org.freedesktop.login1');

      final saved = Completer<void>();
      var sleeps = 0, wakes = 0, locks = 0;
      final monitor = DbusSessionMonitor(
        system: bus.client(),
        session: bus.client(),
      );
      await monitor.start(
        onSleep: () {
          sleeps++;
          return saved.future;
        },
        onWake: () => wakes++,
        onLock: () => locks++,
      );
      await logind.closeSent();
      expect(_descriptorsOn(inhibited), 1);

      await logind.sleep(true);
      await eventually(() => sleeps == 1);
      expect(_descriptorsOn(inhibited), 1);
      saved.complete();
      await eventually(() => _descriptorsOn(inhibited) == 0);

      await logind.sleep(false);
      await eventually(() => wakes == 1 && _descriptorsOn(inhibited) == 2);
      await logind.closeSent();
      expect(_descriptorsOn(inhibited), 1);

      await session.emitSignal('org.freedesktop.login1.Session', 'Lock');
      await server.emitSignal(
        path: DBusObjectPath('/ScreenSaver'),
        interface: 'org.freedesktop.ScreenSaver',
        name: 'ActiveChanged',
        values: const [DBusBoolean(true)],
      );
      await eventually(() => locks > 0);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(locks, 1);

      await monitor.close();
      expect(_descriptorsOn(inhibited), 0);
    });
  });

  test('does nothing without a bus', () async {
    DBusClient missing() =>
        DBusClient(DBusAddress('unix:path=/nonexistent/bus'));
    final monitor = DbusSessionMonitor(system: missing(), session: missing());
    await monitor.start(onSleep: () async {}, onWake: () {}, onLock: () {});
    await monitor.close();
  });
}
