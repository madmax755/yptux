import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/platform/notifier.dart';

import 'test_bus.dart';

class _Server extends DBusObject {
  _Server() : super(DBusObjectPath('/org/freedesktop/Notifications'));

  final calls = <DBusMethodCall>[];

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.name == 'GetCapabilities') {
      return DBusMethodSuccessResponse([
        DBusArray.string(const ['body-markup']),
      ]);
    }
    calls.add(call);
    return DBusMethodSuccessResponse([
      if (call.name == 'Notify') const DBusUint32(7),
    ]);
  }
}

void main() {
  test('replaces its previous notification', () async {
    await withBus(markTestSkipped, (bus) async {
      final server = bus.client();
      final object = _Server();
      await server.registerObject(object);
      await server.requestName('org.freedesktop.Notifications');

      final notifier = DesktopNotifier(bus: bus.client());
      final first = notifier.show('Break', 'R&D done');
      final second = notifier.show('Focus', 'again');
      await Future.wait([first, second]);
      await notifier.close();

      expect(object.calls.map((c) => c.name), [
        'Notify',
        'Notify',
        'CloseNotification',
      ]);
      expect(object.calls[0].values[1].asUint32(), 0);
      expect(object.calls[0].values[4].asString(), 'R&amp;D done');
      expect(object.calls[1].values[1].asUint32(), 7);
      expect(
        object.calls[1].values[6].asStringVariantDict()['desktop-entry'],
        const DBusString('io.github.yptux'),
      );
    });
  });

  test('a missing daemon is not an error', () async {
    await withBus(markTestSkipped, (bus) async {
      final notifier = DesktopNotifier(bus: bus.client());
      await notifier.show('Break', 'now');
      await notifier.close();
    });
  });
}
