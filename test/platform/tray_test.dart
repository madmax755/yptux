import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/platform/platform_services.dart';
import 'package:yptux/platform/tray.dart';
import 'package:yptux/platform/tray_icon.dart';
import 'package:yptux/platform/tray_menu.dart';

import 'test_bus.dart';

const _paused = TrayState(title: 'A_B 01:12', running: false, paused: true);

class _Watcher extends DBusObject {
  _Watcher() : super(DBusObjectPath('/StatusNotifierWatcher'));

  final items = <String>[];

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    items.add(call.values.single.asString());
    return DBusMethodSuccessResponse();
  }

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async =>
      DBusGetPropertyResponse(const DBusBoolean(true));
}

Map<int, Map<String, DBusValue>> _children(DBusValue layout) => {
  for (final child in layout.asStruct()[2].asVariantArray())
    child.asStruct()[0].asInt32(): child.asStruct()[1].asStringVariantDict(),
};

void main() {
  test('pixmaps are ARGB with transparent corners', () {
    final pixels = trayPixmap(32, TrayLook.running);
    expect(pixels, hasLength(32 * 32 * 4));
    expect(pixels.sublist(0, 4), [0, 0, 0, 0]);
    // Left of the ring: opaque background colour.
    const at = (16 * 32 + 3) * 4;
    expect(pixels.sublist(at, at + 4), [0xFF, 0xF0, 0x56, 0x3A]);
    final looks = TrayLook.values.map((l) => trayPixmap(22, l).toString());
    expect(looks.toSet(), hasLength(3));
  });

  test('menu follows the timer state', () {
    final layout = menuLayout(trayMenu(_paused));
    expect(layout.signature, DBusSignature('(ia{sv}av)'));
    final items = _children(layout);
    expect(items.keys, [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(items[1]!['label']!.asString(), 'A__B 01:12');
    expect(items[1]!['enabled']!.asBoolean(), isFalse);
    expect(items[2]!['type']!.asString(), 'separator');
    expect(items[3]!['label']!.asString(), 'Resume');
    expect(items[4]!['enabled']!.asBoolean(), isTrue);

    const idle = TrayState(title: 'yptux', running: false, paused: false);
    final idleItems = _children(menuLayout(trayMenu(idle)));
    expect(idleItems[3]!['label']!.asString(), 'Start');
    expect(idleItems[4]!['enabled']!.asBoolean(), isFalse);
    expect(_children(menuLayout(trayMenu(idle), depth: 0)), isEmpty);
  });

  test('registers when a watcher appears and dispatches clicks', () async {
    await withBus(markTestSkipped, (bus) async {
      final commands = <TrayCommand>[];
      final tray = StatusNotifierTray(bus: bus.client());
      expect(await tray.start(commands.add), isFalse);

      final server = bus.client();
      final watcher = _Watcher();
      await server.registerObject(watcher);
      await server.requestName('org.kde.StatusNotifierWatcher');
      await eventually(() => tray.available.value);
      final name = watcher.items.single;

      await tray.update(_paused);
      final item = DBusRemoteObject(
        server,
        name: name,
        path: DBusObjectPath('/StatusNotifierItem'),
      );
      final properties = await item.getAllProperties(
        'org.kde.StatusNotifierItem',
      );
      expect(properties['IconPixmap']!.signature, DBusSignature('a(iiay)'));
      expect(properties['ToolTip']!.signature, DBusSignature('(sa(iiay)ss)'));
      expect(properties['Menu'], DBusObjectPath('/MenuBar'));

      final menu = DBusRemoteObject(
        server,
        name: name,
        path: DBusObjectPath('/MenuBar'),
      );
      Future<void> click(int id) =>
          menu.callMethod('com.canonical.dbusmenu', 'Event', [
            DBusInt32(id),
            const DBusString('clicked'),
            const DBusVariant(DBusInt32(0)),
            const DBusUint32(0),
          ]);
      final layout = await menu.callMethod(
        'com.canonical.dbusmenu',
        'GetLayout',
        [const DBusInt32(0), const DBusInt32(-1), DBusArray.string(const [])],
        replySignature: DBusSignature('u(ia{sv}av)'),
      );
      expect(_children(layout.returnValues[1]), hasLength(8));
      await click(1); // the disabled header
      await click(3);
      await click(8);
      await item.callMethod('org.kde.StatusNotifierItem', 'Activate', const [
        DBusInt32(0),
        DBusInt32(0),
      ]);
      expect(commands, [
        TrayCommand.toggle,
        TrayCommand.quit,
        TrayCommand.showWindow,
      ]);

      await server.releaseName('org.kde.StatusNotifierWatcher');
      await eventually(() => !tray.available.value);
      await server.requestName('org.kde.StatusNotifierWatcher');
      await eventually(() => tray.available.value);
      expect(watcher.items, hasLength(2));
      await tray.close();
    });
  });
}
