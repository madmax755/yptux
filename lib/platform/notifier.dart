import 'package:dbus/dbus.dart';

import 'app_id.dart';
import 'platform_services.dart';

class DesktopNotifier implements Notifier {
  DesktopNotifier({DBusClient? bus}) : _bus = bus ?? DBusClient.session();

  static const _name = 'org.freedesktop.Notifications';
  static final _path = DBusObjectPath('/org/freedesktop/Notifications');

  final DBusClient _bus;
  int _id = 0;
  bool? _markup;

  /// Serialises calls so each notification replaces the one before it.
  Future<void> _queue = Future.value();

  @override
  Future<void> show(String title, String body) => _enqueue(() async {
    _markup ??= (await _call(
      'GetCapabilities',
      const [],
      'as',
    ))[0].asStringArray().contains('body-markup');
    final reply = await _call('Notify', [
      const DBusString('yptux'),
      DBusUint32(_id),
      const DBusString(appId),
      DBusString(title),
      DBusString(_markup! ? _escape(body) : body),
      DBusArray.string(const []),
      DBusDict.stringVariant(const {'desktop-entry': DBusString(appId)}),
      const DBusInt32(-1),
    ], 'u');
    _id = reply[0].asUint32();
  });

  @override
  Future<void> close() => _enqueue(() async {
    if (_id == 0) return;
    final id = _id;
    _id = 0;
    await _call('CloseNotification', [DBusUint32(id)], '');
  });

  Future<void> _enqueue(Future<void> Function() action) =>
      _queue = _queue.then((_) async {
        try {
          await action();
        } on Object {
          // No notification daemon.
        }
      });

  Future<List<DBusValue>> _call(
    String method,
    List<DBusValue> values,
    String signature,
  ) async {
    final reply = await _bus
        .callMethod(
          destination: _name,
          path: _path,
          interface: _name,
          name: method,
          values: values,
          replySignature: DBusSignature(signature),
        )
        .timeout(const Duration(seconds: 5));
    return reply.returnValues;
  }

  static String _escape(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}
