import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/platform/platform_services.dart';
import 'package:yptux/platform/secret_store.dart';

import 'test_bus.dart';

class _Keyring implements SecretStore {
  final values = <String, String>{};
  bool broken = false;

  void _check() {
    if (broken) throw const SecretStoreException('locked');
  }

  @override
  Future<String?> read(String key) async {
    _check();
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _check();
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _check();
    values.remove(key);
  }
}

/// A locked keyring whose unlock dialog the user dismisses.
class _LockedService extends DBusObject {
  _LockedService() : super(DBusObjectPath('/org/freedesktop/secrets'));

  int prompts = 0;
  final prompt = _Prompt();

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    switch (call.name) {
      case 'SearchItems':
        return DBusMethodSuccessResponse([
          DBusArray.objectPath(const []),
          DBusArray.objectPath([DBusObjectPath('/item')]),
        ]);
      case 'Unlock':
        prompts++;
        return DBusMethodSuccessResponse([
          DBusArray.objectPath(const []),
          prompt.path,
        ]);
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
  }
}

class _Prompt extends DBusObject {
  _Prompt() : super(DBusObjectPath('/prompt'));

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    await emitSignal('org.freedesktop.Secret.Prompt', 'Completed', const [
      DBusBoolean(true),
      DBusVariant(DBusString('')),
    ]);
    return DBusMethodSuccessResponse();
  }
}

void main() {
  late Directory dir;
  late FileSecretStore file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('yptux-secrets');
    file = FileSecretStore(Directory('${dir.path}/store'));
  });
  tearDown(() => dir.delete(recursive: true));

  test('file store keeps secrets private', () async {
    expect(await file.read('token'), isNull);
    await file.write('token', 'first');
    await file.write('token', 'sécret');
    expect(await file.read('token'), 'sécret');
    expect(file.directory.statSync().mode & 0x1ff, 0x1c0); // 0700
    final entries = file.directory.listSync();
    expect(entries, hasLength(1));
    expect(entries.single.statSync().mode & 0x1ff, 0x180); // 0600
    await file.delete('token');
    await file.delete('token');
    expect(await file.read('token'), isNull);
  });

  test('a fallback write beats the stale keyring value', () async {
    final keyring = _Keyring()..values['token'] = 'stale';
    final broken = FallbackSecretStore(file, keyring: keyring..broken = true);
    await broken.write('token', 'new');
    expect(broken.backend, SecretBackend.file);

    final recovered = FallbackSecretStore(
      file,
      keyring: keyring..broken = false,
    );
    expect(await recovered.read('token'), 'new');
    await recovered.write('token', 'newer');
    expect(recovered.backend, SecretBackend.keyring);
    expect(keyring.values['token'], 'newer');
    expect(await file.read('token'), isNull);
  });

  test('a delete the keyring missed stays deleted', () async {
    final keyring = _Keyring()..values['token'] = 'stale';
    await FallbackSecretStore(file).delete('token');
    final store = FallbackSecretStore(file, keyring: keyring);
    expect(await store.read('token'), isNull);
    await store.delete('token');
    expect(keyring.values, isEmpty);
    expect(await file.read('token'), isNull);
  });

  test('without a keyring service the file is used', () async {
    await withBus(markTestSkipped, (bus) async {
      final store = await openSecretStore(file.directory, bus: bus.client());
      expect(store.backend, SecretBackend.file);
      await store.write('token', 'value');
      expect(await store.read('token'), 'value');
    });
  });

  test('a dismissed unlock falls back without asking again', () async {
    await withBus(markTestSkipped, (bus) async {
      final server = bus.client();
      final service = _LockedService();
      await server.registerObject(service);
      await server.registerObject(service.prompt);
      await server.requestName('org.freedesktop.secrets');

      final store = await openSecretStore(file.directory, bus: bus.client());
      expect(await store.read('token'), isNull);
      expect(store.backend, SecretBackend.file);
      await store.write('token', 'value');
      expect(await store.read('token'), 'value');
      expect(service.prompts, 1);
    });
  });
}
