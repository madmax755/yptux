import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:path/path.dart' as p;

import 'platform_services.dart';

enum SecretBackend { keyring, file }

class SecretStoreException implements Exception {
  const SecretStoreException(this.message);
  final String message;

  @override
  String toString() => 'SecretStoreException: $message';
}

/// The freedesktop Secret Service (GNOME Keyring, KWallet, KeePassXC), using a
/// "plain" session: the secret crosses the user's own session bus unencrypted.
class SecretServiceStore implements SecretStore {
  SecretServiceStore(
    this._bus, {
    this.promptTimeout = const Duration(minutes: 1),
    this.callTimeout = const Duration(seconds: 20),
  });

  static const _name = 'org.freedesktop.secrets';
  static const _iface = 'org.freedesktop.Secret';
  static final _root = DBusObjectPath('/org/freedesktop/secrets');

  final DBusClient _bus;
  final Duration promptTimeout;
  final Duration callTimeout;

  Future<bool> isAvailable() async =>
      await _bus.nameHasOwner(_name) ||
      (await _bus.listActivatableNames()).contains(_name);

  @override
  Future<String?> read(String key) async {
    final (unlocked, locked) = await _search(key);
    var item = unlocked.firstOrNull;
    if (item == null) {
      if (locked.isEmpty) return null;
      await _unlock(locked);
      item = locked.first;
    }
    return _withSession((session) async {
      final reply = await _call(item!, 'Item', 'GetSecret', [
        session,
      ], '(oayays)');
      final secret = reply[0].asStruct();
      return utf8.decode(secret[2].asByteArray().toList());
    });
  }

  @override
  Future<void> write(String key, String value) async {
    final alias = await _call(_root, 'Service', 'ReadAlias', const [
      DBusString('default'),
    ], 'o');
    final collection = alias[0].asObjectPath();
    if (collection.value == '/') {
      throw const SecretStoreException('no default keyring');
    }
    await _unlock([collection]);
    await _withSession((session) async {
      final reply = await _call(collection, 'Collection', 'CreateItem', [
        DBusDict.stringVariant({
          '$_iface.Item.Label': DBusString('yptux ($key)'),
          '$_iface.Item.Attributes': _attributes(key),
        }),
        DBusStruct([
          session,
          DBusArray.byte(const []),
          DBusArray.byte(utf8.encode(value)),
          const DBusString('text/plain; charset=utf8'),
        ]),
        const DBusBoolean(true),
      ], 'oo');
      await _prompt(reply[1].asObjectPath());
    });
  }

  @override
  Future<void> delete(String key) async {
    final (unlocked, locked) = await _search(key);
    if (locked.isNotEmpty) await _unlock(locked);
    for (final item in [...unlocked, ...locked]) {
      final reply = await _call(item, 'Item', 'Delete', const [], 'o');
      await _prompt(reply[0].asObjectPath());
    }
  }

  DBusDict _attributes(String key) =>
      DBusDict(DBusSignature('s'), DBusSignature('s'), {
        const DBusString('application'): const DBusString('yptux'),
        const DBusString('key'): DBusString(key),
      });

  Future<(List<DBusObjectPath>, List<DBusObjectPath>)> _search(
    String key,
  ) async {
    final reply = await _call(_root, 'Service', 'SearchItems', [
      _attributes(key),
    ], 'aoao');
    return (
      reply[0].asObjectPathArray().toList(),
      reply[1].asObjectPathArray().toList(),
    );
  }

  Future<void> _unlock(List<DBusObjectPath> objects) async {
    final reply = await _call(_root, 'Service', 'Unlock', [
      DBusArray.objectPath(objects),
    ], 'aoo');
    await _prompt(reply[1].asObjectPath());
  }

  /// Runs a keyring dialog; "/" means none is needed.
  Future<void> _prompt(DBusObjectPath prompt) async {
    if (prompt.value == '/') return;
    final completed = DBusSignalStream(
      _bus,
      path: prompt,
      interface: '$_iface.Prompt',
      name: 'Completed',
    ).first;
    completed.ignore();
    await _call(prompt, 'Prompt', 'Prompt', const [DBusString('')], '');
    final DBusSignal signal;
    try {
      signal = await completed.timeout(promptTimeout);
    } on TimeoutException {
      await _call(prompt, 'Prompt', 'Dismiss', const [], '');
      throw const SecretStoreException('keyring prompt timed out');
    }
    if (signal.values[0].asBoolean()) {
      throw const SecretStoreException('keyring prompt dismissed');
    }
  }

  Future<T> _withSession<T>(Future<T> Function(DBusObjectPath) action) async {
    final reply = await _call(_root, 'Service', 'OpenSession', const [
      DBusString('plain'),
      DBusVariant(DBusString('')),
    ], 'vo');
    final session = reply[1].asObjectPath();
    try {
      return await action(session);
    } finally {
      await _call(session, 'Session', 'Close', const [], '');
    }
  }

  Future<List<DBusValue>> _call(
    DBusObjectPath path,
    String interface,
    String method,
    List<DBusValue> values,
    String signature,
  ) async {
    final reply = await _bus
        .callMethod(
          destination: _name,
          path: path,
          interface: '$_iface.$interface',
          name: method,
          values: values,
          replySignature: DBusSignature(signature),
        )
        .timeout(callTimeout);
    return reply.returnValues;
  }
}

/// Fallback for desktops without a keyring: one 0600 file per key.
class FileSecretStore implements SecretStore {
  FileSecretStore(this.directory);

  final Directory directory;

  File _file(String key) =>
      File(p.join(directory.path, Uri.encodeComponent(key)));

  @override
  Future<String?> read(String key) async {
    try {
      return await _file(key).readAsString();
    } on PathNotFoundException {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    await directory.create(recursive: true);
    await _chmod('700', directory.path);
    final file = _file(key);
    final temp = File('${file.path}.tmp');
    if (await temp.exists()) await temp.delete();
    await temp.create(exclusive: true);
    await _chmod('600', temp.path);
    await temp.writeAsString(value, flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _file(key).delete();
    } on PathNotFoundException {
      // Already gone.
    }
  }

  /// dart:io cannot set permissions.
  Future<void> _chmod(String mode, String path) async {
    final result = await Process.run('chmod', [mode, path]);
    if (result.exitCode != 0) {
      throw FileSystemException('chmod $mode failed', path);
    }
  }
}

/// Keyring first, file when the keyring is absent or fails.
///
/// A file exists only when it is newer than whatever the keyring holds, so it
/// always wins on read; an empty one marks a deletion the keyring missed.
class FallbackSecretStore implements SecretStore {
  FallbackSecretStore(this._file, {this._keyring, this._bus})
    : _backend = _keyring == null ? SecretBackend.file : SecretBackend.keyring;

  final FileSecretStore _file;
  final SecretStore? _keyring;
  final DBusClient? _bus;
  SecretBackend _backend;

  /// Set after a failure so a dismissed unlock dialog is not shown again.
  bool _keyringFailed = false;

  /// Where the last secret was read from or written to.
  SecretBackend get backend => _backend;

  SecretStore? get _usable => _keyringFailed ? null : _keyring;

  @override
  Future<String?> read(String key) async {
    final local = await _file.read(key);
    if (local != null) {
      _backend = SecretBackend.file;
      return local.isEmpty ? null : local;
    }
    final keyring = _usable;
    if (keyring == null) return null;
    try {
      return await keyring.read(key);
    } on Object {
      _fail();
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    final keyring = _usable;
    if (keyring != null) {
      try {
        await keyring.write(key, value);
        await _file.delete(key);
        _backend = SecretBackend.keyring;
        return;
      } on Object {
        _fail();
      }
    }
    await _file.write(key, value);
    _backend = SecretBackend.file;
  }

  @override
  Future<void> delete(String key) async {
    // Tried even after a failure: signing out should erase the keyring too.
    final keyring = _keyring;
    if (keyring != null) {
      try {
        await keyring.delete(key);
        await _file.delete(key);
        return;
      } on Object {
        _fail();
      }
    }
    await _file.write(key, '');
  }

  Future<void> close() async => _bus?.close();

  void _fail() {
    _keyringFailed = true;
    _backend = SecretBackend.file;
  }
}

/// Uses the Secret Service when the session bus has or can start one.
Future<FallbackSecretStore> openSecretStore(
  Directory directory, {
  DBusClient? bus,
}) async {
  final client = bus ?? DBusClient.session();
  final keyring = SecretServiceStore(client);
  var available = false;
  try {
    available = await keyring.isAvailable().timeout(const Duration(seconds: 5));
  } on Object {
    // No session bus.
  }
  if (!available) await client.close();
  return FallbackSecretStore(
    FileSecretStore(directory),
    keyring: available ? keyring : null,
    bus: available ? client : null,
  );
}
