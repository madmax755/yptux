/// A stateful, in-memory stand-in for YPT, for tests and demos. All names and
/// history are invented.
///
/// `dart run tool/fake_server.dart [--port 8787] [--empty]`
///
/// Sign in with demo@example.com / demo. Control endpoints: POST
/// `/__fake/remote-start` `{subject, minutes?}`, `/__fake/remote-stop`, `/__fake/fail`
/// `{mode: none|500|drop|auth}`, and GET `/__fake/log`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

typedef _Json = Map<String, dynamic>;

const _userId = 9000001;
const _email = 'demo@example.com';
const _password = 'demo';
const _googleProviderId = 'gdemo-google-id';
const _resetHour = 5;
const _hour = 3600000;
const _minute = 60000;

String _segment(_Json json) =>
    base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');

final String _token =
    '${_segment({'alg': 'none'})}.${_segment({'user_id': _userId})}.fake';

Future<void> main(List<String> args) async {
  final portFlag = args.indexOf('--port');
  final port = portFlag < 0 ? 8787 : int.parse(args[portFlag + 1]);
  final server = FakeYptServer(empty: args.contains('--empty'));
  final uri = await server.start(port: port);
  stdout.writeln('Fake YPT on $uri  ($_email / $_password)');
}

class _Slice {
  _Slice(this.subjectId, this.title, this.start, this.millis);

  final int subjectId;
  final String title;
  final DateTime start;
  final int millis;
}

class FakeYptServer {
  FakeYptServer({bool empty = false, DateTime Function()? clock})
    : _now = clock ?? DateTime.now {
    if (!empty) _seed();
  }

  final DateTime Function() _now;
  HttpServer? _server;
  String _failMode = 'none';

  /// Requests received, without passwords or access tokens.
  final List<Map<String, dynamic>> requests = [];

  final List<_Json> _subjects = [];
  final List<_Slice> _slices = [];
  final List<_Json> _groups = [];
  final Map<int, List<_Json>> _members = {};
  final List<_Json> _dDays = [];
  final List<_Json> _todos = [];
  _Slice? _running;
  DateTime? _lastStart;
  DateTime? _lastStop;
  int _nextId = 1000;

  Future<Uri> start({int port = 0}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server = server;
    server.listen(_handle);
    return Uri.parse('http://127.0.0.1:${server.port}');
  }

  Future<void> stop() async => _server?.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    try {
      final text = await utf8.decoder.bind(request).join();
      final body = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as _Json;
      final path = request.uri.path;
      if (path.startsWith('/__fake/')) {
        return await _reply(request, _control(path, body));
      }
      requests.add({
        'method': request.method,
        'path': request.uri.toString(),
        'time': _now().toIso8601String(),
        'body': {...body}..remove('password'),
      });
      switch (_failMode) {
        case '500':
          request.response.statusCode = 500;
          request.response.write('Internal Server Error');
          return await request.response.close();
        case 'drop':
          final socket = await request.response.detachSocket(
            writeHeaders: false,
          );
          return socket.destroy();
        case 'auth':
          return await _reply(request, _error('108'));
      }
      await _reply(request, _route(request, path, body));
    } catch (error) {
      stderr.writeln('fake server: $error');
      request.response.statusCode = 500;
      await request.response.close();
    }
  }

  Future<void> _reply(HttpRequest request, _Json? json) async {
    final response = request.response;
    if (json == null) {
      response.statusCode = 404;
    } else {
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(json));
    }
    await response.close();
  }

  _Json _ok([_Json fields = const {}]) => {'s': true, ...fields};

  _Json _error(String code) => {'s': false, 'c': code};

  _Json? _control(String path, _Json body) {
    switch (path) {
      case '/__fake/remote-start':
        final wanted = body['subject'];
        final subject = _subjects
            .where((s) => s['tt'] == wanted || s['id'] == wanted)
            .firstOrNull;
        if (subject == null) return _error('104');
        _begin(
          subject['id'] as int,
          subject['tt'] as String,
          ago: Duration(minutes: body['minutes'] as int? ?? 0),
        );
      case '/__fake/remote-stop':
        final running = _running;
        if (running != null) _finish(_now().difference(running.start));
      case '/__fake/fail':
        _failMode = '${body['mode']}';
      case '/__fake/log':
        return _ok({'requests': requests});
      default:
        return null;
    }
    return _ok();
  }

  _Json? _route(HttpRequest request, String path, _Json body) {
    final query = request.uri.queryParameters;
    switch ((request.method, path)) {
      case ('POST', '/user/sign-in-jwt'):
        if (body['email'] != _email) return _error('113');
        if (body['password'] != _password) return _error('112');
        return _ok({'jwt': _token, ..._accountJson()});
      case ('POST', '/user/social/sign-up-jwt'):
        if (body['accessToken'] != '') return _error('108');
        if (body['providerId'] != _googleProviderId) return _error('111');
        return _ok({'jwt': _token, ..._accountJson()});
    }
    if (request.headers.value('authorization') != 'JWT $_token') {
      return _error('108');
    }
    switch ((request.method, path)) {
      case ('POST', '/user/v2/reload/info'):
        return _ok(_accountJson());
      case ('GET', '/logs/day'):
        final date = query['date'] ?? _studyDay(_now());
        return _ok({
          'dl': _dayJson(date),
          'ss': _subjectsJson(date),
          'sbs': [
            for (final s in _subjects) {'t': s['tt'], 'c': s['co']},
          ],
        });
      case ('POST', '/logs/range/days'):
        return _ok(_rangeJson(body));
      case ('POST', '/study/start'):
        final running = _running;
        if (running != null) _finish(_now().difference(running.start));
        _begin(body['subject_id'] as int, body['subject'] as String);
        return _ok({'dl': _dayJson(_studyDay(_now()))});
      case ('POST', '/study/stop'):
        if (_running != null) {
          _lastStart = DateTime.fromMillisecondsSinceEpoch(
            body['startedAt'] as int,
          );
          _finish(Duration(milliseconds: body['study_ms'] as int));
        }
        return _ok({'dl': _dayJson(_studyDay(_now()))});
      case ('POST', '/logs/v2/study/manual'):
        _slices.add(
          _Slice(
            body['subject_id'] as int,
            body['subject'] as String,
            DateTime.fromMillisecondsSinceEpoch(body['startedAt'] as int),
            body['study_ms'] as int,
          ),
        );
        return _ok();
      case ('POST', '/user/subject/create'):
        final subject = _addSubject(
          body['title'] as String,
          body['color'] as int,
        );
        return _ok({'sb': subject, 'ss': _subjectsJson(_studyDay(_now()))});
      case ('POST', '/user/subject/edit'):
        return _editSubject(body['id'], {
          'tt': body['title'],
          'co': body['color'],
          'ia': body['is_archived'],
        });
      case ('POST', '/user/subject/archive/change'):
        return _editSubject(body['id'], {'ia': body['is_archived']});
      case ('POST', '/user/subject/orders'):
        for (final entry in (body['orders'] as List).cast<_Json>()) {
          _editSubject(entry['id'], {'or': entry['order']});
        }
        return _ok();
      case ('GET', '/group/groups/v2'):
        return _ok({'gs': _groups, 'ms': [], 'cs': [], 'ps': []});
      case ('GET', '/logs/group/members/v2'):
        return _ok({'ms': _members[int.parse(query['groupID']!)] ?? []});
      case ('GET', '/logs/group/member/ranks'):
        final members = _members[int.parse(query['groupID']!)] ?? [];
        return _ok({
          'ms': [
            for (final m in members)
              {
                ...m,
                'dl': {
                  ...m['dl'] as _Json,
                  'sm': (m['dl']['sm'] as int) * _periodScale(query['type']),
                },
              },
          ],
        });
      case ('GET', '/logs/category/member/ranks'):
        return _ok({'ms': _categoryRanks(query['type'])});
      case ('GET', '/logs/my-category-rank'):
        return _ok({'mr': _slices.isEmpty ? 0 : 128});
      case ('GET', '/user/d-day/get'):
        return _ok({'ds': _dDays});
      case ('POST', '/user/d-day/create'):
        final dDay = _addDDay(
          body['title'] as String,
          body['date'] as String,
          body['color'] as int,
        );
        return _ok({'d': dDay});
      case ('POST', '/user/d-day/delete'):
        _dDays.removeWhere((d) => d['id'] == body['id']);
        return _ok();
      case ('GET', '/study/study-plan/get-by-date'):
        final from = DateTime.parse(query['start_at']!);
        final to = DateTime.parse(query['end_at']!);
        return _ok({
          'r': _todos.where((todo) {
            final at = DateTime.parse(todo['sa'] as String);
            return !at.isBefore(from) && at.isBefore(to);
          }).toList(),
        });
      case ('POST', '/study/study-plan/rest'):
        return _ok({'r': _addTodo(body)});
      case ('PUT', '/study/study-plan/rest'):
        final todo = _todos.where((t) => t['id'] == body['id']).firstOrNull;
        if (todo == null) return _error('104');
        todo.addAll({
          't': body['title'],
          'sd': body['subject_id'],
          'sa': body['start_at'],
          's': body['score'],
        });
        return _ok();
      case ('DELETE', '/study/study-plan/rest'):
        _todos.removeWhere((t) => t['id'] == body['id']);
        return _ok();
      default:
        return null;
    }
  }

  // Study state

  void _begin(int subjectId, String title, {Duration ago = Duration.zero}) {
    final start = _now().subtract(ago);
    _lastStart = start;
    _running = _Slice(subjectId, title, start, 0);
  }

  void _finish(Duration studied) {
    final running = _running!;
    _slices.add(
      _Slice(
        running.subjectId,
        running.title,
        _lastStart ?? running.start,
        studied.inMilliseconds,
      ),
    );
    _running = null;
    _lastStop = _now();
  }

  // JSON views

  static String _day(DateTime d) =>
      '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  static String _studyDay(DateTime t) =>
      _day(DateTime(t.year, t.month, t.hour < _resetHour ? t.day - 1 : t.day));

  static String _stamp(DateTime t) =>
      t.toUtc().toIso8601String().replaceFirst('Z', '+00:00');

  List<_Slice> _slicesOn(String date) =>
      _slices.where((s) => _studyDay(s.start) == date).toList()
        ..sort((a, b) => a.start.compareTo(b.start));

  static int _sum(Iterable<_Slice> slices) =>
      slices.fold(0, (sum, s) => sum + s.millis);

  List<_Json> _sessionsJson(List<_Slice> slices) => [
    for (final s in slices)
      {
        'sb': s.title,
        'sm': s.millis,
        'st': _stamp(s.start),
        'ia': false,
        'ad': false,
      },
  ];

  _Json _dayJson(String date) {
    final slices = _slicesOn(date);
    final today = date == _studyDay(_now());
    return {
      'id': -1,
      'dt': date,
      'sm': _sum(slices),
      'ls': _sessionsJson(slices),
      'is': today && _running != null,
      if (today && _lastStart != null) 'st': _stamp(_lastStart!),
      if (today && _lastStop != null) 'sp': _stamp(_lastStop!),
    };
  }

  List<_Json> _subjectsJson(String date) {
    final slices = _slicesOn(date);
    return [
      for (final s in _subjects)
        {...s, 'sm': _sum(slices.where((x) => x.subjectId == s['id']))},
    ];
  }

  _Json _accountJson() {
    final today = _studyDay(_now());
    return {
      'id': _userId,
      'n': 'Demo Student',
      'e': _email,
      'ct': 'University',
      'ci': 439,
      'coid': 23,
      'today': today,
      'p': {
        'is': _running != null,
        'sb': _running?.title,
        if (_lastStart != null) 'st': _stamp(_lastStart!),
        if (_lastStop != null) 'sp': _stamp(_lastStop!),
      },
      'dl': _dayJson(today),
      'ss': _subjectsJson(today),
    };
  }

  _Json _rangeJson(_Json body) {
    final from = body['startDate'] as String;
    final to = body['endDate'] as String;
    final dates =
        _slices
            .map((s) => _studyDay(s.start))
            .where((d) => d.compareTo(from) >= 0 && d.compareTo(to) <= 0)
            .toSet()
            .toList()
          ..sort();
    return {
      'ls': [
        for (final date in dates)
          {
            'dt': date,
            'sm': _sum(_slicesOn(date)),
            'ls': _sessionsJson(_slicesOn(date)),
          },
      ],
      'ss': _subjects,
    };
  }

  static int _periodScale(String? type) => switch (type) {
    'week' => 5,
    'month' => 21,
    _ => 1,
  };

  List<_Json> _categoryRanks(String? type) {
    const names = ['Ada', 'Bruno', 'Chiara', 'Dmitri', 'Elif', 'Femi', 'Greta'];
    return [
      if (_slices.isNotEmpty)
        for (var i = 0; i < 20; i++)
          {
            'ud': i == 11 ? _userId : 7000 + i,
            'n': i == 11
                ? 'Demo Student'
                : '${names[i % names.length]} ${i + 1}',
            'sd': -1,
            'dl': {'sm': (13 * _hour - i * 25 * _minute) * _periodScale(type)},
          },
    ];
  }

  // Mutations

  _Json _addSubject(String title, int color) {
    final subject = <String, dynamic>{
      'id': _nextId++,
      'tt': title,
      'co': color,
      'or': _subjects.length + 1,
      'ia': false,
      'dl': false,
    };
    _subjects.add(subject);
    return subject;
  }

  _Json _editSubject(Object? id, _Json changes) {
    final subject = _subjects.where((s) => s['id'] == id).firstOrNull;
    if (subject == null) return _error('104');
    subject.addAll(changes);
    return _ok();
  }

  _Json _addDDay(String title, String date, int color) {
    final dDay = <String, dynamic>{
      'id': _nextId++,
      'tt': title,
      'dt': date,
      'st': null,
      'color': color,
    };
    _dDays.add(dDay);
    return dDay;
  }

  _Json _addTodo(_Json body) {
    final todo = <String, dynamic>{
      'id': _nextId++,
      't': body['title'],
      'sd': body['subject_id'],
      'sa': body['start_at'],
      's': body['score'],
      'o': body['order'],
      'd': body['duration'],
      'ad': body['all_day'],
      'dl': false,
    };
    _todos.add(todo);
    return todo;
  }

  // Seed data

  void _seed() {
    const subjects = {
      'Mathematics': 0xFF5B8DEF,
      'Physics': 0xFF8E6CE0,
      'English': 0xFF2FB67C,
      'History': 0xFFE9A23B,
      'Programming': 0xFFE5604D,
      'Reading': 0xFF26A9B8,
    };
    subjects.forEach(_addSubject);
    _seedHistory(Random(42));
    _seedGroups(Random(7));

    final now = _now();
    _addDDay(
      'Final exams',
      _day(now.add(const Duration(days: 23))),
      0xFFE5604D,
    );
    _addDDay('Essay due', _day(now.add(const Duration(days: 6))), 0xFF5B8DEF);
    final today = DateTime.parse(_studyDay(now));
    for (final (index, title) in [
      'Problem set 4',
      'Review lecture notes',
      'Vocabulary flashcards',
    ].indexed) {
      _addTodo({
        'title': title,
        'subject_id': _subjects[index]['id'],
        'start_at': _stamp(
          DateTime(today.year, today.month, today.day, 9 + index),
        ),
        'score': index == 0 ? 1 : null,
        'order': index,
        'all_day': false,
      });
    }
  }

  void _seedHistory(Random random) {
    void add(DateTime start, int millis) {
      final subject = _subjects[random.nextInt(_subjects.length)];
      _slices.add(
        _Slice(subject['id'] as int, subject['tt'] as String, start, millis),
      );
    }

    final now = _now();
    final today = DateTime.parse(_studyDay(now));
    for (var back = 182; back >= 1; back--) {
      if (back > 1 && random.nextInt(8) == 0) continue;
      var start = DateTime(
        today.year,
        today.month,
        today.day - back,
        8 + random.nextInt(3),
        random.nextInt(60),
      );
      for (var i = 2 + random.nextInt(4); i > 0; i--) {
        final millis = (20 + random.nextInt(80)) * _minute;
        add(start, millis);
        start = start.add(
          Duration(milliseconds: millis, minutes: 10 + random.nextInt(50)),
        );
      }
    }

    // Three slices of today that have already happened, whatever the hour.
    final dayStart = DateTime(today.year, today.month, today.day, _resetHour);
    final slot = now.difference(dayStart).inMilliseconds ~/ 4;
    for (var i = 0; i < 3; i++) {
      final millis = min(slot * 3 ~/ 4, (35 + 10 * i) * _minute);
      if (millis >= _minute) {
        add(now.subtract(Duration(milliseconds: (3 - i) * slot)), millis);
      }
    }
    _lastStart = _slices.last.start;
    _lastStop = _lastStart!.add(Duration(milliseconds: _slices.last.millis));
  }

  void _seedGroups(Random random) {
    const names = [
      'Mina',
      'Theo',
      'Priya',
      'Lars',
      'Noor',
      'Mateo',
      'Ines',
      'Kofi',
    ];
    const groups = {
      'Early Birds': 'Lights on before breakfast.',
      'Quiet Library': 'Cameras off, focus on.',
    };
    var groupId = 500;
    groups.forEach((title, slogan) {
      groupId++;
      _groups.add({
        'id': groupId,
        't': title,
        'sn': slogan,
        'jc': names.length,
        'mc': 30,
        'gt': 4 + groupId % 3,
      });
      _members[groupId] = [
        for (final (index, name) in names.indexed)
          _member(groupId * 100 + index, name, index % 3 == 0, random),
      ];
    });
  }

  _Json _member(int id, String name, bool studying, Random random) {
    final since = _now().subtract(Duration(minutes: 5 + random.nextInt(80)));
    return {
      'ud': id,
      'n': name,
      'dl': {
        'sm': random.nextInt(7 * 60) * _minute,
        'is': studying,
        'st': _stamp(since),
        if (studying) 'sb': 'Mathematics',
      },
    };
  }
}
