import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/storage/app_paths.dart';
import 'package:yptux/storage/codecs.dart';
import 'package:yptux/storage/json_store.dart';

void main() {
  late Directory root;

  setUp(() async => root = await Directory.systemTemp.createTemp('yptux'));
  tearDown(() => root.delete(recursive: true));

  int mode(FileSystemEntity e) => e.statSync().mode & 0x1ff;

  test('directories follow XDG and are private', () async {
    final paths = await AppPaths.resolve(
      environment: {
        'HOME': '${root.path}/home',
        'XDG_CONFIG_HOME': '${root.path}/cfg',
        'XDG_STATE_HOME': 'relative/ignored',
      },
    );
    expect(paths.config.path, '${root.path}/cfg/yptux');
    expect(paths.state.path, '${root.path}/home/.local/state/yptux');
    expect(paths.data.path, '${root.path}/home/.local/share/yptux');
    for (final d in [paths.config, paths.state, paths.data]) {
      expect(mode(d), 448, reason: '0700');
    }
  });

  test('writes owner-only files and leaves no temporaries', () async {
    final store = FileJsonStore(File('${root.path}/a.json'));
    expect(await store.read(), isNull);
    await store.write({'a': 1});
    expect(await store.read(), {'a': 1});
    expect(mode(store.file), 384, reason: '0600');
    expect(root.listSync(), hasLength(1));
    await store.delete();
    expect(await store.read(), isNull);
  });

  test('a file that cannot be read is left in place', () async {
    final store = FileJsonStore(File('${root.path}/a.json'));
    await store.write({'a': 1});
    Process.runSync('chmod', ['000', store.file.path]);
    await expectLater(store.read(), throwsA(isA<FileSystemException>()));
    Process.runSync('chmod', ['600', store.file.path]);
    expect(await store.read(), {'a': 1});
  });

  test('concurrent writes land in call order', () async {
    final store = FileJsonStore(File('${root.path}/a.json'));
    final value = <String, dynamic>{};
    final writes = [for (var i = 0; i < 20; i++) store.write(value..['i'] = i)];
    await Future.wait(writes);
    expect(await store.read(), {'i': 19});
  });

  test(
    'a failed write keeps the old content',
    () async {
      final store = FileJsonStore(File('${root.path}/a.json'));
      await store.write({'a': 1});
      await Process.run('chmod', ['500', root.path]);
      await expectLater(
        store.write({'a': 2}),
        throwsA(isA<FileSystemException>()),
      );
      await Process.run('chmod', ['700', root.path]);
      expect(await store.read(), {'a': 1});
    },
    skip: Platform.environment['USER'] == 'root' ? 'root ignores modes' : null,
  );

  for (final (name, bytes) in [
    ('truncated', '{"a":'.codeUnits),
    ('not an object', '[1]'.codeUnits),
    ('not UTF-8', [0xff, 0xfe]),
  ]) {
    test('a $name file is set aside', () async {
      final file = File('${root.path}/a.json')..writeAsBytesSync(bytes);
      final store = FileJsonStore(file);
      expect(await store.read(), isNull);
      expect(file.existsSync(), false);
      expect(File('${file.path}.corrupt').readAsBytesSync(), bytes);
    });
  }

  test('the account cache round-trips', () {
    final account = AccountSnapshot(
      profile: const Profile(id: 1, nickname: 'n', countryId: 2),
      subjects: const [Subject(id: 3, title: 't', color: 4, archived: true)],
      today: DayLog(
        date: '2026-03-10',
        total: const Duration(minutes: 1),
        subjects: const [
          SubjectTotal(title: 't', duration: Duration(minutes: 1)),
        ],
        sessions: [
          StudySession(
            subject: 't',
            start: DateTime(2026, 3, 10, 9),
            duration: const Duration(minutes: 1),
          ),
        ],
      ),
    );
    final copy = decodeAccount(encodeAccount(account));
    expect(encodeAccount(copy), encodeAccount(account));
    expect(copy.today!.sessions.single.start, DateTime(2026, 3, 10, 9));
  });
}
