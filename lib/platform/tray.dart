import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'platform_services.dart';
import 'tray_icon.dart';
import 'tray_menu.dart';

/// StatusNotifierItem and its menu (KDE, Waybar, GNOME with AppIndicator).
class StatusNotifierTray implements Tray {
  StatusNotifierTray({DBusClient? bus}) : _bus = bus ?? DBusClient.session();

  static const _watcher = 'org.kde.StatusNotifierWatcher';
  static final _watcherPath = DBusObjectPath('/StatusNotifierWatcher');

  final DBusClient _bus;
  final _name = 'org.kde.StatusNotifierItem-$pid-1';
  final _available = ValueNotifier(false);
  final _subscriptions = <StreamSubscription<Object>>[];
  late final _item = _Item(this);
  late final _menu = _Menu(this);
  void Function(TrayCommand)? _onCommand;
  TrayState _state = const TrayState(
    title: 'yptux',
    running: false,
    paused: false,
  );
  int _revision = 1;

  /// True while a tray host is showing the icon.
  ValueListenable<bool> get available => _available;

  @override
  Future<bool> start(void Function(TrayCommand command) onCommand) async {
    _onCommand = onCommand;
    try {
      await _bus.registerObject(_item);
      await _bus.registerObject(_menu);
      await _bus.requestName(_name);
      _subscriptions.add(
        _bus.nameOwnerChanged
            .where((event) => event.name == _watcher)
            .listen((_) => _register()),
      );
      for (final signal in const [
        'StatusNotifierHostRegistered',
        'StatusNotifierHostUnregistered',
      ]) {
        _subscriptions.add(
          DBusSignalStream(
            _bus,
            interface: _watcher,
            name: signal,
          ).listen((_) => _register(), onError: (Object _) {}),
        );
      }
      await _register();
    } on Object {
      // No session bus.
    }
    return _available.value;
  }

  @override
  Future<void> update(TrayState state) async {
    final old = _state;
    final lookChanged = _look(old) != _look(state);
    final titleChanged = old.title != state.title;
    final stateChanged =
        old.running != state.running || old.paused != state.paused;
    _state = state;
    if (_onCommand == null || !(titleChanged || stateChanged)) return;
    try {
      if (lookChanged) await _item.emitSignal(_Item.interface, 'NewIcon');
      if (titleChanged) await _item.emitSignal(_Item.interface, 'NewTitle');
      await _item.emitSignal(_Item.interface, 'NewToolTip');
      await _menu.emitSignal(_Menu.interface, 'LayoutUpdated', [
        DBusUint32(++_revision),
        const DBusInt32(0),
      ]);
    } on Object {
      // The bus went away.
    }
  }

  @override
  Future<void> close() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _available.value = false;
    await _bus.close();
  }

  Future<void> _register() async {
    try {
      await _bus.callMethod(
        destination: _watcher,
        path: _watcherPath,
        interface: _watcher,
        name: 'RegisterStatusNotifierItem',
        values: [DBusString(_name)],
        noAutoStart: true,
      );
      final host = await DBusRemoteObject(
        _bus,
        name: _watcher,
        path: _watcherPath,
      ).getProperty(_watcher, 'IsStatusNotifierHostRegistered');
      _available.value = host.asBoolean();
    } on Object {
      _available.value = false;
    }
  }

  static TrayLook _look(TrayState state) => state.paused
      ? TrayLook.paused
      : state.running
      ? TrayLook.running
      : TrayLook.idle;
}

/// Read-only properties served from a map.
abstract class _Exported extends DBusObject {
  _Exported(super.path);

  Map<String, DBusValue> get values;

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async {
    final value = values[name];
    return value == null
        ? DBusMethodErrorResponse.unknownProperty()
        : DBusGetPropertyResponse(value);
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async =>
      DBusGetAllPropertiesResponse(values);
}

class _Item extends _Exported {
  _Item(this.tray) : super(DBusObjectPath('/StatusNotifierItem'));

  static const interface = 'org.kde.StatusNotifierItem';
  static const _sizes = [16, 22, 24, 32, 48];

  final StatusNotifierTray tray;
  final _pixmaps = <TrayLook, DBusArray>{};

  DBusArray get _icon {
    final look = StatusNotifierTray._look(tray._state);
    return _pixmaps[look] ??= _pixmapArray([
      for (final size in _sizes)
        DBusStruct([
          DBusInt32(size),
          DBusInt32(size),
          DBusArray.byte(trayPixmap(size, look)),
        ]),
    ]);
  }

  static DBusArray _pixmapArray(List<DBusValue> pixmaps) =>
      DBusArray(DBusSignature('(iiay)'), pixmaps);

  @override
  Map<String, DBusValue> get values {
    final title = tray._state.title;
    final none = _pixmapArray(const []);
    return {
      'Category': const DBusString('ApplicationStatus'),
      'Id': const DBusString('yptux'),
      'Title': DBusString(title),
      'Status': const DBusString('Active'),
      'WindowId': const DBusInt32(0),
      'IconName': const DBusString(''),
      'IconPixmap': _icon,
      'OverlayIconName': const DBusString(''),
      'OverlayIconPixmap': none,
      'AttentionIconName': const DBusString(''),
      'AttentionIconPixmap': none,
      'AttentionMovieName': const DBusString(''),
      'IconThemePath': const DBusString(''),
      'ToolTip': DBusStruct([
        const DBusString(''),
        none,
        DBusString(title),
        const DBusString(''),
      ]),
      'ItemIsMenu': const DBusBoolean(false),
      'Menu': tray._menu.path,
    };
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    switch (methodCall.name) {
      case 'Activate':
        tray._onCommand?.call(TrayCommand.showWindow);
      case 'SecondaryActivate':
        tray._onCommand?.call(TrayCommand.toggle);
      case 'ContextMenu' || 'Scroll':
        break;
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
    return DBusMethodSuccessResponse();
  }
}

class _Menu extends _Exported {
  _Menu(this.tray) : super(DBusObjectPath('/MenuBar'));

  static const interface = 'com.canonical.dbusmenu';

  final StatusNotifierTray tray;

  List<TrayMenuItem> get _items => trayMenu(tray._state);

  @override
  Map<String, DBusValue> get values => {
    'Version': const DBusUint32(3),
    'TextDirection': const DBusString('ltr'),
    'Status': const DBusString('normal'),
    'IconThemePath': DBusArray.string(const []),
  };

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    final args = methodCall.values;
    switch (methodCall.name) {
      case 'GetLayout':
        return DBusMethodSuccessResponse([
          DBusUint32(tray._revision),
          menuLayout(
            _items,
            parent: args[0].asInt32(),
            depth: args[1].asInt32(),
          ),
        ]);
      case 'GetGroupProperties':
        final ids = args[0].asInt32Array().toSet();
        return DBusMethodSuccessResponse([
          DBusArray(DBusSignature('(ia{sv})'), [
            for (final item in _items)
              if (ids.isEmpty || ids.contains(item.id))
                DBusStruct([
                  DBusInt32(item.id),
                  DBusDict.stringVariant(item.properties),
                ]),
          ]),
        ]);
      case 'GetProperty':
        final value = _find(args[0].asInt32())?.properties[args[1].asString()];
        return value == null
            ? DBusMethodErrorResponse.invalidArgs()
            : DBusMethodSuccessResponse([DBusVariant(value)]);
      case 'Event':
        _event(args[0].asInt32(), args[1].asString());
        return DBusMethodSuccessResponse();
      case 'EventGroup':
        for (final event in args[0].asArray()) {
          final fields = event.asStruct();
          _event(fields[0].asInt32(), fields[1].asString());
        }
        return DBusMethodSuccessResponse([DBusArray.int32(const [])]);
      case 'AboutToShow':
        return DBusMethodSuccessResponse(const [DBusBoolean(false)]);
      case 'AboutToShowGroup':
        return DBusMethodSuccessResponse([
          DBusArray.int32(const []),
          DBusArray.int32(const []),
        ]);
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
  }

  TrayMenuItem? _find(int id) =>
      _items.where((item) => item.id == id).firstOrNull;

  void _event(int id, String type) {
    final item = _find(id);
    if (type != 'clicked' || item == null || !item.enabled) return;
    final command = item.command;
    if (command != null) tray._onCommand?.call(command);
  }
}
