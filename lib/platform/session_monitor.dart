import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';

import 'platform_services.dart';

/// Sleep from logind, lock from logind and the desktop screensaver.
class DbusSessionMonitor implements SessionMonitor {
  DbusSessionMonitor({DBusClient? system, DBusClient? session})
    : _system = system ?? DBusClient.system(),
      _session = session ?? DBusClient.session();

  static const _logind = 'org.freedesktop.login1';
  static const _manager = 'org.freedesktop.login1.Manager';
  static final _logindPath = DBusObjectPath('/org/freedesktop/login1');
  static const _sleepBudget = Duration(seconds: 4);

  final DBusClient _system;
  final DBusClient _session;
  final _subscriptions = <StreamSubscription<DBusSignal>>[];
  final _sinceLock = Stopwatch();
  RandomAccessFile? _inhibitor;
  bool _closed = false;

  @override
  Future<void> start({
    required Future<void> Function() onSleep,
    required void Function() onWake,
    required void Function() onLock,
  }) async {
    void locked() {
      // logind and the screensaver both report the same lock.
      if (_sinceLock.isRunning && _sinceLock.elapsed.inSeconds < 2) return;
      _sinceLock
        ..reset()
        ..start();
      onLock();
    }

    if (await _reachable(_system)) {
      _listen(
        DBusSignalStream(
          _system,
          sender: _logind,
          path: _logindPath,
          interface: _manager,
          name: 'PrepareForSleep',
        ),
        (signal) async {
          if (signal.values.first.asBoolean()) {
            try {
              await onSleep().timeout(_sleepBudget);
            } finally {
              await _release();
            }
          } else {
            onWake();
            await _inhibit();
          }
        },
      );
      await _inhibit();
      final path = await _sessionPath();
      if (path != null) {
        _listen(
          DBusSignalStream(
            _system,
            sender: _logind,
            path: path,
            interface: 'org.freedesktop.login1.Session',
            name: 'Lock',
          ),
          (_) => locked(),
        );
        // Returns once the bus has the match rule, so no lock is missed.
        await _system.ping();
      }
    }
    if (await _reachable(_session)) {
      for (final interface in const [
        'org.freedesktop.ScreenSaver',
        'org.gnome.ScreenSaver',
      ]) {
        _listen(
          DBusSignalStream(
            _session,
            interface: interface,
            name: 'ActiveChanged',
          ),
          (signal) {
            if (signal.values.first.asBoolean()) locked();
          },
        );
      }
      await _session.ping();
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _release();
    await _system.close();
    await _session.close();
  }

  void _listen(DBusSignalStream stream, void Function(DBusSignal) onSignal) {
    _subscriptions.add(stream.listen(onSignal, onError: (Object _) {}));
  }

  Future<bool> _reachable(DBusClient bus) async {
    try {
      await bus.ping().timeout(const Duration(seconds: 5));
      return true;
    } on Object {
      return false;
    }
  }

  Future<void> _inhibit() async {
    try {
      final reply = await _call('Inhibit', const [
        DBusString('sleep'),
        DBusString('yptux'),
        DBusString('Save the running study session'),
        DBusString('delay'),
      ], 'h');
      final file = reply.first.asUnixFd().toFile();
      if (_closed) {
        await file.close();
      } else {
        await _release();
        _inhibitor = file;
      }
    } on Object {
      // Without the inhibitor, sleep is still reported, just not delayed.
    }
  }

  Future<void> _release() async {
    final file = _inhibitor;
    _inhibitor = null;
    await file?.close();
  }

  /// Our login session. Services started by systemd --user belong to none, but
  /// inherit XDG_SESSION_ID from the desktop.
  Future<DBusObjectPath?> _sessionPath() async {
    final id = Platform.environment['XDG_SESSION_ID'];
    try {
      final reply = id != null
          ? await _call('GetSession', [DBusString(id)], 'o')
          : await _call('GetSessionByPID', [DBusUint32(pid)], 'o');
      return reply.first.asObjectPath();
    } on Object {
      return null;
    }
  }

  Future<List<DBusValue>> _call(
    String method,
    List<DBusValue> values,
    String signature,
  ) async {
    final reply = await _system
        .callMethod(
          destination: _logind,
          path: _logindPath,
          interface: _manager,
          name: method,
          values: values,
          replySignature: DBusSignature(signature),
        )
        .timeout(const Duration(seconds: 5));
    return reply.returnValues;
  }
}
