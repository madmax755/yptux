import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yptux/data/http_ypt_api.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/data/ypt_api.dart';

import '../../tool/fake_server.dart';

const _today = '2026-12-29';
DateTime _clock() => DateTime(2026, 12, 29, 15);

Matcher _fails(YptErrorKind kind, [String? message]) => throwsA(
  isA<YptException>()
      .having((e) => e.kind, 'kind', kind)
      .having((e) => e.message, 'message', message ?? isNotEmpty),
);

HttpYptApi _mocked(
  FutureOr<http.Response> Function(http.Request request) handler, {
  Duration timeout = const Duration(seconds: 1),
}) => HttpYptApi(
  client: MockClient((request) async => handler(request)),
  timeout: timeout,
  clock: _clock,
);

http.Response _json(Object body) => http.Response(jsonEncode(body), 200);

void main() {
  late FakeYptServer server;
  late Uri baseUri;
  late HttpYptApi api;
  late AuthResult auth;

  setUp(() async {
    server = FakeYptServer(clock: _clock);
    baseUri = await server.start();
    api = HttpYptApi(baseUri: baseUri, clock: _clock);
    auth = await api.signIn('demo@example.com', 'demo');
  });

  tearDown(() async {
    api.close();
    await server.stop();
  });

  Future<void> control(String name, [Object body = const {}]) =>
      http.post(baseUri.resolve('/__fake/$name'), body: jsonEncode(body));

  Map<String, dynamic> lastBody() =>
      server.requests.last['body'] as Map<String, dynamic>;

  test('refuses plain HTTP to a remote host', () {
    expect(
      () => HttpYptApi(baseUri: Uri.parse('http://pi.tgclab.com')),
      throwsArgumentError,
    );
    expect(HttpYptApi().token, isNull);
  });

  test('signs in and reloads the account', () async {
    expect(api.token, auth.token);
    expect(auth.account.profile.nickname, 'Demo Student');
    expect(auth.account.subjects, hasLength(6));

    final account = await api.account();
    expect(account.profile.id, 9000001);
    expect(account.today!.sessions, isNotEmpty);
  });

  test('wrong credentials are rejected, not an auth failure', () async {
    for (final (email, password) in [
      ('demo@example.com', 'nope'),
      ('x@example.com', 'demo'),
    ]) {
      await expectLater(
        api.signIn(email, password),
        _fails(YptErrorKind.rejected, 'Wrong email or password.'),
      );
    }
  });

  test('Google sign-in, linked and unlinked', () async {
    Future<AuthResult> google(String id) =>
        api.signInWithGoogle(subjectId: id, email: 'demo@example.com');

    expect((await google('demo-google-id')).token, isNotEmpty);
    expect(lastBody().keys, isNot(contains('nickname')));
    expect(lastBody()['accessToken'], '');
    await expectLater(
      google('stranger'),
      _fails(
        YptErrorKind.rejected,
        'No YPT account is linked to this Google account.',
      ),
    );
  });

  test('a refused sign-in does not claim a session expired', () async {
    for (final response in [
      http.Response('{"s":false,"c":"108"}', 200),
      http.Response('', 401),
    ]) {
      final refusing = HttpYptApi(client: MockClient((_) async => response));
      await expectLater(
        refusing.signInWithGoogle(subjectId: 'x', email: 'a@example.com'),
        throwsA(
          isA<YptException>()
              .having((e) => e.kind, 'kind', YptErrorKind.rejected)
              .having((e) => e.message, 'message', contains('sign-in (code')),
        ),
      );
    }
  });

  test('a bad token is an auth failure', () async {
    api.token = 'stale';
    await expectLater(api.account(), _fails(YptErrorKind.auth));
    api.token = null;
    await expectLater(api.groups(), _fails(YptErrorKind.auth));
  });

  test('day log agrees with itself and history spans 26 weeks', () async {
    final day = await api.dayLog(_today);
    final fromSessions = day.sessions.fold(
      Duration.zero,
      (sum, s) => sum + s.duration,
    );
    expect(day.total, fromSessions);
    expect(day.subjects.map((s) => s.id), everyElement(isNotNull));
    expect(day.isStudying, isFalse);

    final days = await api.range(
      userId: auth.account.profile.id,
      from: '2026-07-01',
      to: _today,
    );
    expect(days.length, greaterThan(130));
    expect(days.last.date, _today);
    expect(days.last.total, day.total);
  });

  test('an empty today is retried without a date', () async {
    final asked = <String>[];
    final mocked = _mocked((request) {
      asked.add(request.url.query);
      final dated = request.url.hasQuery;
      return _json({
        's': true,
        'dl': {
          'ls': [
            if (!dated)
              {'sb': 'A', 'sm': 60000, 'st': _clock().toIso8601String()},
          ],
        },
      });
    });

    final today = await mocked.dayLog(_today);
    expect((today.date, today.sessions.length), (_today, 1));
    expect(asked, ['date=$_today', '']);

    asked.clear();
    expect((await mocked.dayLog('2026-12-01')).sessions, isEmpty);
    expect(asked, ['date=2026-12-01']);
  });

  test('start, remote state and stop', () async {
    final subject = auth.account.subjects.first;
    final before = await api.dayLog(_today);

    await api.startStudy(subject);
    expect(lastBody()['subject_id'], subject.id);
    final running = await api.dayLog(_today);
    expect(running.isStudying, isTrue);
    expect(running.activeSince, _clock());

    final stopped = await api.stopStudy(
      subject: subject,
      start: _clock(),
      studied: const Duration(minutes: 25),
    );
    expect(stopped!.isStudying, isFalse);
    expect(stopped.lastStoppedAt, _clock());
    expect(stopped.total, before.total + const Duration(minutes: 25));
    expect(lastBody()['study_ms'], 25 * 60000);
  });

  test('a timer started and stopped elsewhere is visible', () async {
    await control('remote-start', {'subject': 'Physics'});
    expect((await api.account()).today!.activeSubject, 'Physics');
    await control('remote-stop');
    expect((await api.dayLog(_today)).isStudying, isFalse);
  });

  test('records an offline slice', () async {
    final subject = auth.account.subjects.last;
    final start = DateTime(2026, 12, 28, 23);
    await api.recordSession(
      subject: subject,
      start: start,
      studied: const Duration(minutes: 10),
    );
    expect(lastBody()['stopAt'] - lastBody()['startedAt'], 600000);
    final day = await api.dayLog('2026-12-28');
    expect(day.sessions.where((s) => s.start == start), hasLength(1));
  });

  test('creates, edits, archives and reorders subjects', () async {
    final made = await api.createSubject('Latin', 0xFF112233);
    expect((made.title, made.color), ('Latin', 0xFF112233));

    await api.updateSubject(made.copyWith(title: 'Greek'));
    await api.archiveSubject(made.id, archived: true);
    final ids = (await api.account()).subjects.map((s) => s.id).toList();
    await api.reorderSubjects(ids.reversed.toList());

    final subjects = (await api.account()).subjects;
    expect(subjects.first.title, 'Greek');
    expect(subjects.first.archived, isTrue);
    expect(subjects.map((s) => s.id), ids.reversed);
  });

  test('colours go out as the signed 32-bit integers YPT stores', () async {
    await api.createSubject('Latin', 0xFF112233);
    expect(lastBody()['color'], -15654349);
    await api.createDDay('Exam', _clock(), 0xFF000000);
    expect(lastBody()['color'], -16777216);
  });

  test('the last day with data does not pass for today', () async {
    final stale = _mocked(
      (request) => _json({
        's': true,
        'dl': request.url.queryParameters.containsKey('date')
            ? {'sm': 0}
            : {
                'dt': '2026-12-20',
                'sm': 3600000,
                'ls': [
                  {'sb': 'Maths', 'sm': 3600000, 'st': '2026-12-20T10:00:00'},
                ],
              },
      }),
    );
    expect((await stale.dayLog(_today)).total, Duration.zero);
  });

  test('groups, members and rankings', () async {
    final groups = await api.groups();
    expect(groups, hasLength(2));
    final id = groups.first.id;

    final members = await api.groupMembers(id, countryId: 23);
    expect(members, hasLength(8));
    expect(members.where((m) => m.isStudying).first.activeSince, isNotNull);

    final ranking = await api.groupRanking(
      id,
      period: RankPeriod.week,
      countryId: 23,
    );
    expect(ranking.first.studied, greaterThanOrEqualTo(ranking.last.studied));
    // Monday of the week of Tuesday 29 December, unpadded.
    expect(server.requests.last['path'], contains('date=2026-12-28'));

    final category = await api.categoryRanking(
      categoryId: 439,
      countryId: 23,
      period: RankPeriod.month,
    );
    expect(server.requests.last['path'], contains('date=2026-12-1&'));
    expect(category.where((e) => e.isMe).single.position, 12);
    expect(await api.myCategoryRank(categoryId: 439, countryId: 23), 128);
  });

  test('d-days', () async {
    await api.createDDay('Trip', DateTime(2027, 3, 5), 0xFF000001);
    var trip = (await api.dDays()).singleWhere((d) => d.title == 'Trip');
    expect(trip.date, DateTime(2027, 3, 5));
    await api.deleteDDay(trip.id);
    expect((await api.dDays()).map((d) => d.title), isNot(contains('Trip')));
  });

  test('todos', () async {
    await api.createTodo('Read', date: _today, resetHour: 5, subjectId: 1000);
    Future<Todo?> read() async => (await api.todos(
      _today,
      resetHour: 5,
    )).where((t) => t.title == 'Read').firstOrNull;

    var todo = (await read())!;
    expect((todo.done, todo.subjectId), (false, 1000));
    await api.setTodoDone(todo, done: true);
    todo = (await read())!;
    expect(todo.done, isTrue);
    await api.deleteTodo(todo);
    expect(await read(), isNull);
  });

  test('an empty account is empty, not an error', () async {
    final empty = FakeYptServer(empty: true, clock: _clock);
    final fresh = HttpYptApi(baseUri: await empty.start(), clock: _clock);
    addTearDown(empty.stop);
    addTearDown(fresh.close);

    final result = await fresh.signIn('demo@example.com', 'demo');
    expect(result.account.subjects, isEmpty);
    expect(await fresh.groups(), isEmpty);
    expect((await fresh.dayLog(_today)).total, Duration.zero);
    expect(await fresh.myCategoryRank(categoryId: 1, countryId: 23), isNull);
  });

  group('error mapping', () {
    test('server failure, dropped connection and code 108', () async {
      await control('fail', {'mode': '500'});
      await expectLater(api.account(), _fails(YptErrorKind.network));
      await control('fail', {'mode': 'drop'});
      await expectLater(api.account(), _fails(YptErrorKind.network));
      await control('fail', {'mode': 'auth'});
      await expectLater(api.account(), _fails(YptErrorKind.auth));
      await control('fail', {'mode': 'none'});
      await api.account();
    });

    test('nothing listening', () async {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      final gone = HttpYptApi(baseUri: Uri.parse('http://127.0.0.1:$port'));
      await expectLater(gone.account(), _fails(YptErrorKind.network));
    });

    test('timeout and TLS failure', () async {
      final slow = _mocked(
        (_) => Completer<http.Response>().future,
        timeout: const Duration(milliseconds: 20),
      );
      await expectLater(slow.account(), _fails(YptErrorKind.network));
      final tls = _mocked((_) => throw const HandshakeException('bad cert'));
      await expectLater(tls.account(), _fails(YptErrorKind.network));
    });

    for (final (name, response, kind) in [
      ('401', http.Response('', 401), YptErrorKind.auth),
      ('403', http.Response('', 403), YptErrorKind.protocol),
      ('redirect', http.Response('', 302), YptErrorKind.network),
      ('429', http.Response('', 429), YptErrorKind.network),
      ('404', http.Response('', 404), YptErrorKind.protocol),
      ('captive portal', http.Response('<html>', 200), YptErrorKind.protocol),
      ('a JSON array', http.Response('[]', 200), YptErrorKind.protocol),
      ('no status flag', _json({'ms': []}), YptErrorKind.protocol),
      ('a missing list', _json({'s': true}), YptErrorKind.protocol),
      ('a refusal', _json({'s': false, 'c': '104'}), YptErrorKind.rejected),
    ]) {
      test(name, () async {
        await expectLater(
          _mocked((_) => response).groupMembers(1, countryId: 23),
          _fails(kind),
        );
      });
    }

    test('every list call fails loudly on a wrong shape', () async {
      final odd = _mocked((_) => _json({'s': true}));
      for (final call in <Future<Object?> Function()>[
        odd.account,
        () => odd.dayLog(_today),
        () => odd.range(userId: 1, from: _today, to: _today),
        odd.groups,
        () => odd.todos(_today, resetHour: 5),
        () => odd.createSubject('a', 1),
      ]) {
        await expectLater(call(), _fails(YptErrorKind.protocol));
      }
    });

    test('headers', () async {
      final seen = <String?>[];
      final mocked = _mocked((request) {
        seen.add(request.headers['Authorization']);
        expect(request.headers['User-Agent'], 'yptux/0.1 (Linux)');
        expect(request.followRedirects, isFalse);
        return _json({'s': true});
      });
      await mocked.deleteDDay(1);
      mocked.token = 'abc';
      await mocked.deleteDDay(1);
      expect(seen, ['JWT', 'JWT abc']);
    });

    test('no message ever carries the password or token', () async {
      const password = 'hunter2secret';
      const token = 'aaa.bbb.ccc';
      final responses = <http.Response Function()>[
        () => _json({'s': false, 'c': password, 'm': token}),
        () => _json({'s': false, 'c': token}),
        () => http.Response('$password $token', 200),
        () => http.Response('$password $token', 500),
        () => throw http.ClientException('$password $token'),
      ];
      for (final respond in responses) {
        final mocked = _mocked((_) => respond())..token = token;
        for (final call in <Future<Object?> Function()>[
          () => mocked.signIn('a@example.com', password),
          mocked.account,
        ]) {
          final error = await call().then<Object?>(
            (_) => null,
            onError: (Object e) => e,
          );
          expect(error, isA<YptException>());
          expect('$error', isNot(contains(password)));
          expect('$error', isNot(contains(token)));
        }
      }
      expect(jsonEncode(server.requests), isNot(contains('"password"')));
    });
  });
}
