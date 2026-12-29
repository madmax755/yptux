import 'package:dbus/dbus.dart';

import 'platform_services.dart';

/// One entry of the tray menu; the id is stable across updates.
class TrayMenuItem {
  const TrayMenuItem(this.id, this.label, {this.command, this.enabled = true});

  const TrayMenuItem.separator(this.id)
    : label = null,
      command = null,
      enabled = true;

  final int id;
  final String? label;
  final TrayCommand? command;
  final bool enabled;

  Map<String, DBusValue> get properties => label == null
      ? const {'type': DBusString('separator')}
      : {
          // A single underscore would mark a mnemonic.
          'label': DBusString(label!.replaceAll('_', '__')),
          'enabled': DBusBoolean(enabled),
        };
}

List<TrayMenuItem> trayMenu(TrayState state) {
  final active = state.running || state.paused;
  return [
    TrayMenuItem(1, state.title, enabled: false),
    const TrayMenuItem.separator(2),
    TrayMenuItem(
      3,
      state.paused
          ? 'Resume'
          : state.running
          ? 'Pause'
          : 'Start',
      command: TrayCommand.toggle,
    ),
    TrayMenuItem(4, 'Stop', command: TrayCommand.stop, enabled: active),
    const TrayMenuItem(5, 'Mini player', command: TrayCommand.mini),
    const TrayMenuItem(6, 'Show', command: TrayCommand.showWindow),
    const TrayMenuItem.separator(7),
    const TrayMenuItem(8, 'Quit', command: TrayCommand.quit),
  ];
}

/// The `(ia{sv}av)` tree of `com.canonical.dbusmenu.GetLayout`, rooted at
/// [parent] (0 is the menu itself).
DBusStruct menuLayout(
  List<TrayMenuItem> items, {
  int parent = 0,
  int depth = -1,
}) {
  DBusStruct node(
    int id,
    Map<String, DBusValue> properties,
    Iterable<DBusValue> children,
  ) => DBusStruct([
    DBusInt32(id),
    DBusDict.stringVariant(properties),
    DBusArray.variant(children),
  ]);

  if (parent != 0) {
    final item = items.where((item) => item.id == parent).firstOrNull;
    return node(parent, item?.properties ?? const {}, const []);
  }
  return node(
    0,
    const {'children-display': DBusString('submenu')},
    [
      if (depth != 0)
        for (final item in items) node(item.id, item.properties, const []),
    ],
  );
}
