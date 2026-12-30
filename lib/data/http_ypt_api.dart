import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/study_day.dart';
import 'models.dart';
import 'wire.dart';
import 'ypt_api.dart';

const _userAgent = 'yptux/0.1 (Linux)';
const _appVersion = 810046;
const _language = 'en';
const _deviceModel = 'Desktop';
const _deviceType = 'LINUX';

const _unreachable = YptException(
  YptErrorKind.network,
  'Could not reach YPT. Check your connection.',
);
const _unexpected = YptException(
  YptErrorKind.protocol,
  'YPT sent an unexpected response.',
);

/// [YptApi] over HTTPS. It never logs, and no error message carries request or
/// response content.
class HttpYptApi implements YptApi {
  HttpYptApi({
    Uri? baseUri,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : _base = baseUri ?? Uri.parse('https://pi.tgclab.com'),
       _client = client ?? http.Client(),
       _now = clock ?? DateTime.now {
    final local = _base.host == 'localhost' || _base.host == '127.0.0.1';
    if (!_base.isScheme('https') && !(local && _base.isScheme('http'))) {
      throw ArgumentError('YPT must be reached over HTTPS.');
    }
  }

  final Uri _base;
  final http.Client _client;
  final DateTime Function() _now;
  final Duration timeout;

  @override
  String? token;

  @override
  Future<AuthResult> signIn(String email, String password) async {
    final json = await _post(
      '/user/sign-in-jwt',
      {
        'email': email,
        'password': password,
        'loginProvider': 'Email',
        'new': true,
        'getx': true,
        'language': _language,
      },
      signedIn: false,
      rejections: const {
        '112': 'Wrong email or password.',
        '113': 'Wrong email or password.',
      },
    );
    return _authResult(json);
  }

  /// The endpoint doubles as sign-up, so no nickname, country or category is
  /// ever sent.
  @override
  Future<AuthResult> signInWithGoogle({
    required String subjectId,
    required String email,
  }) async {
    const unlinked = 'No YPT account is linked to this Google account.';
    final json = await _post(
      '/user/social/sign-up-jwt',
      {
        // Blank on purpose, as in Desky and Mpt. With our own client's token
        // here, YPT answered a real sign-in as unauthorised.
        'accessToken': '',
        'providerId': 'g$subjectId',
        'email': email,
        'loginProvider': 'Google',
        'new': true,
        'getx': true,
        'version': _appVersion,
        'language': _language,
      },
      signedIn: false,
      rejections: const {'111': unlinked, '113': unlinked},
    );
    return _authResult(json);
  }

  AuthResult _authResult(Json json) {
    final jwt = asText(json['jwt']);
    if (jwt.isEmpty) throw _unexpected;
    final account = _account(json, jwt);
    token = jwt;
    return AuthResult(token: jwt, account: account);
  }

  AccountSnapshot _account(Json json, String? jwt) =>
      parseAccount(json, now: _now(), fallbackUserId: jwtUserId(jwt)) ??
      (throw _unexpected);

  @override
  Future<AccountSnapshot> account() async {
    // Null cursors ask for everything; timestamps would return only changes.
    final json = await _post('/user/v2/reload/info', {
      'pv': 0,
      'cd': {
        for (final key in ['su', 'sbu', 'cu', 'eu', 'du', 'tu']) key: null,
      },
      'version': _appVersion,
      'language': _language,
      'deviceModel': _deviceModel,
      'deviceType': _deviceType,
    });
    return _account(json, token);
  }

  @override
  Future<DayLog> dayLog(String date) async {
    final dated = await _dayLog(date, {'date': date});
    if (date != StudyDay.of(_now()) || dated.sessions.isNotEmpty) return dated;
    // YPT buckets days in the account's timezone, which may not be ours.
    final current = await _dayLog(date, const {});
    // Unless it is plainly about today it may be the last day with data.
    final better =
        current.sessions.any((s) => StudyDay.of(s.start) == date) ||
        (!_hasData(dated) && current.isStudying);
    return better ? current : dated;
  }

  bool _hasData(DayLog day) => day.total > Duration.zero || day.isStudying;

  Future<DayLog> _dayLog(String date, Map<String, String> query) async {
    final json = await _get('/logs/day', query);
    if (!json.containsKey('dl')) throw _unexpected;
    return parseDayLog(
      asMap(json['dl']) ?? const {},
      date: date,
      totals: json['ss'],
      lookup: asMaps(json['sbs']),
      now: date == StudyDay.of(_now()) ? _now() : null,
    );
  }

  @override
  Future<List<DayLog>> range({
    required int userId,
    required String from,
    required String to,
  }) async {
    final json = await _post('/logs/range/days', {
      'id': userId,
      'isMember': true,
      'startDate': from,
      'endDate': to,
    });
    _requireList(json, 'ls');
    return parseRange(json, from: from, to: to);
  }

  @override
  Future<void> startStudy(Subject subject) => _post('/study/start', {
    'subject': subject.title,
    'subject_id': subject.id,
    'deviceModel': _deviceModel,
    'taskId': null,
  });

  @override
  Future<DayLog?> stopStudy({
    required Subject subject,
    required DateTime start,
    required Duration studied,
  }) async {
    final json = await _post('/study/stop', {
      'subject': subject.title,
      'subject_id': subject.id,
      'startedAt': start.millisecondsSinceEpoch,
      'study_ms': studied.inMilliseconds,
      'deviceModel': _deviceModel,
    });
    final dl = asMap(json['dl']);
    if (dl == null) return null;
    return parseDayLog(
      dl,
      date: asDay(dl['dt']) ?? StudyDay.of(start),
      totals: json['ss'],
      lookup: asMaps(json['sbs']),
    );
  }

  @override
  Future<void> recordSession({
    required Subject subject,
    required DateTime start,
    required Duration studied,
  }) => _post('/logs/v2/study/manual', {
    'subject_id': subject.id,
    'subject': subject.title,
    'startedAt': start.millisecondsSinceEpoch,
    'stopAt': start.add(studied).millisecondsSinceEpoch,
    'study_ms': studied.inMilliseconds,
    'deviceModel': _deviceModel,
    'language': _language,
  });

  @override
  Future<Subject> createSubject(String title, int color) async {
    final json = await _post('/user/subject/create', {
      'title': title,
      'color': _argb(color),
    });
    final created = asMap(json['sb'] ?? json['subject']);
    return (created == null ? null : parseSubject(created)) ??
        (throw _unexpected);
  }

  @override
  Future<void> updateSubject(Subject subject) => _post('/user/subject/edit', {
    'id': subject.id,
    'title': subject.title,
    'color': _argb(subject.color),
    'is_archived': subject.archived,
  });

  @override
  Future<void> archiveSubject(int id, {required bool archived}) => _post(
    '/user/subject/archive/change',
    {'id': id, 'is_archived': archived, 'new': true},
  );

  @override
  Future<void> reorderSubjects(List<int> ids) => _post('/user/subject/orders', {
    'orders': [
      for (final (index, id) in ids.indexed) {'id': id, 'order': index + 1},
    ],
  });

  @override
  Future<List<StudyGroup>> groups() async {
    final json = await _get('/group/groups/v2');
    // Joined groups are spread over several arrays.
    final lists = [
      for (final key in ['gs', 'ms', 'cs', 'ps']) json[key],
    ].whereType<List<dynamic>>();
    if (lists.isEmpty) throw _unexpected;
    final byId = <int, StudyGroup>{};
    for (final group in lists.expand(asMaps).map(parseGroup).nonNulls) {
      byId.putIfAbsent(group.id, () => group);
    }
    return byId.values.toList();
  }

  @override
  Future<List<GroupMember>> groupMembers(
    int groupId, {
    required int countryId,
  }) async {
    final json = await _get('/logs/group/members/v2', {
      'groupID': '$groupId',
      'countryID': '$countryId',
      'isLooking': 'false',
      'version': '$_appVersion',
    });
    return _requireList(json, 'ms').map(parseMember).nonNulls.toList();
  }

  @override
  Future<List<GroupMember>> groupRanking(
    int groupId, {
    required RankPeriod period,
    required int countryId,
  }) async {
    final json = await _get('/logs/group/member/ranks', {
      ..._rankQuery(period, countryId),
      'categoryID': '0',
      'groupID': '$groupId',
    });
    return _requireList(json, 'ms').map(parseMember).nonNulls.toList()
      ..sort((a, b) => b.studied.compareTo(a.studied));
  }

  @override
  Future<int?> myCategoryRank({
    required int categoryId,
    required int countryId,
  }) async {
    final json = await _get('/logs/my-category-rank', {
      'category_id': '$categoryId',
      'country_id': '$countryId',
    });
    final rank = asInt(json['mr']);
    return rank != null && rank > 0 ? rank : null;
  }

  @override
  Future<List<RankEntry>> categoryRanking({
    required int categoryId,
    required int countryId,
    required RankPeriod period,
  }) async {
    final json = await _get('/logs/category/member/ranks', {
      ..._rankQuery(period, countryId),
      'categoryID': '$categoryId',
      'groupID': '0',
    });
    final myId = jwtUserId(token);
    return [
      for (final (index, item) in _requireList(json, 'ms').indexed)
        ?parseRankEntry(item, position: index + 1, myId: myId),
    ];
  }

  Map<String, String> _rankQuery(RankPeriod period, int countryId) {
    final today = StudyDay.dateOf(_now());
    final date = switch (period) {
      RankPeriod.day => today,
      RankPeriod.week => DateTime(
        today.year,
        today.month,
        today.day - (today.weekday - DateTime.monday),
      ),
      RankPeriod.month => DateTime(today.year, today.month),
    };
    return {
      'type': period.name,
      'countryID': '$countryId',
      'isCam': 'false',
      // Ranking dates are not zero-padded.
      'date': '${date.year}-${date.month}-${date.day}',
      'page': '1',
    };
  }

  @override
  Future<List<DDay>> dDays() async {
    final json = await _get('/user/d-day/get');
    // The list key is unconfirmed, and may be absent when there are none.
    final list = [
      'ds',
      'd',
      'ddays',
      'r',
      'ls',
      'dl',
    ].map((key) => json[key]).whereType<List<dynamic>>().firstOrNull;
    return asMaps(list).map(parseDDay).nonNulls.toList();
  }

  @override
  Future<void> createDDay(String title, DateTime date, int color) => _post(
    '/user/d-day/create',
    {'title': title, 'date': StudyDay.format(date), 'color': _argb(color)},
  );

  @override
  Future<void> deleteDDay(int id) => _post('/user/d-day/delete', {'id': id});

  @override
  Future<List<Todo>> todos(String date, {required int resetHour}) async {
    // YPT applies the account's timezone, so ask wide and filter here.
    const margin = Duration(hours: 12);
    final start = StudyDay.startOf(date, resetHour: resetHour);
    final end = StudyDay.endOf(date, resetHour: resetHour);
    final json = await _get('/study/study-plan/get-by-date', {
      'start_at': _iso(start.subtract(margin)),
      'end_at': _iso(end.add(margin)),
      'is_unscheduled': 'true',
    });
    return _requireList(json, 'r')
        .map((item) => parseTodo(item, resetHour: resetHour))
        .nonNulls
        .where((todo) => todo.date == date)
        .toList();
  }

  @override
  Future<void> createTodo(
    String title, {
    required String date,
    required int resetHour,
    int? subjectId,
  }) => _post('/study/study-plan/rest', {
    'title': title,
    'subject_id': subjectId,
    'start_at': _iso(StudyDay.startOf(date, resetHour: resetHour)),
    'all_day': false,
    'order': 0,
    'score': null,
    'duration': null,
  });

  @override
  Future<void> setTodoDone(Todo todo, {required bool done}) => _send(
    'PUT',
    '/study/study-plan/rest',
    body: {
      'id': todo.id,
      'title': todo.title,
      'subject_id': todo.subjectId,
      'start_at': todo.raw['sa'],
      'all_day': todo.raw['ad'] ?? false,
      'order': todo.raw['o'] ?? 0,
      'score': done ? 1 : null,
      'duration': todo.raw['d'],
    },
  );

  @override
  Future<void> deleteTodo(Todo todo) =>
      _send('DELETE', '/study/study-plan/rest', body: {'id': todo.id});

  @override
  void close() => _client.close();

  /// YPT's Java types hold colours as signed 32-bit integers.
  int _argb(int color) => color.toSigned(32);

  String _iso(DateTime instant) => instant.toUtc().toIso8601String();

  List<Json> _requireList(Json json, String key) {
    if (json[key] is! List) throw _unexpected;
    return asMaps(json[key]).toList();
  }

  Future<Json> _get(String path, [Map<String, String>? query]) =>
      _send('GET', path, query: query);

  Future<Json> _post(
    String path,
    Json body, {
    bool signedIn = true,
    Map<String, String> rejections = const {},
  }) => _send(
    'POST',
    path,
    body: body,
    signedIn: signedIn,
    rejections: rejections,
  );

  Future<Json> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Json? body,
    bool signedIn = true,
    Map<String, String> rejections = const {},
  }) async {
    final uri = _base.replace(
      path: path,
      queryParameters: query == null || query.isEmpty ? null : query,
    );
    final jwt = signedIn ? token : null;
    final request = http.Request(method, uri)
      // A redirect (captive portal) must not carry the token anywhere.
      ..followRedirects = false
      ..headers.addAll({
        'User-Agent': _userAgent,
        'Content-Type': 'application/json',
        'Authorization': jwt == null ? 'JWT' : 'JWT $jwt',
      });
    if (body != null) request.bodyBytes = utf8.encode(jsonEncode(body));

    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } on TimeoutException {
      throw _unreachable;
    } on http.ClientException {
      throw _unreachable;
    } on IOException {
      throw _unreachable;
    }
    return _decode(response, rejections, signedIn: signedIn);
  }

  Json _decode(
    http.Response response,
    Map<String, String> rejections, {
    required bool signedIn,
  }) {
    final status = response.statusCode;
    // Not 403: firewalls and captive portals answer that, and it must not cost
    // the user their login. YPT itself reports a bad token as code 108.
    if (status == 401) throw signedIn ? _signedOut(null) : _notAccepted('401');
    if (status >= 500 ||
        (status >= 300 && status < 400) ||
        status == 408 ||
        status == 429) {
      throw _unreachable;
    }
    if (status != 200) throw _unexpected;

    final Json? json;
    try {
      json = asMap(jsonDecode(utf8.decode(response.bodyBytes)));
    } on FormatException {
      throw _unexpected;
    }
    return switch (json?['s']) {
      true => json!,
      false => throw _refusal(json!['c'], rejections, signedIn: signedIn),
      _ => throw _unexpected,
    };
  }

  YptException _signedOut(String? code) => YptException(
    YptErrorKind.auth,
    'Your YPT session has expired. Please sign in again.',
    code: code,
  );

  /// A sign-in has no session to expire.
  YptException _notAccepted(String code) => YptException(
    YptErrorKind.rejected,
    'YPT did not accept this sign-in (code $code).',
    code: code,
  );

  YptException _refusal(
    Object? raw,
    Map<String, String> rejections, {
    required bool signedIn,
  }) {
    // Only short, code-shaped values are kept: the server could echo anything.
    final text = asText(raw);
    final code = RegExp(r'^(\d{1,6}|[a-z_]{1,40})$').hasMatch(text)
        ? text
        : null;
    if (code == '108') return signedIn ? _signedOut(code) : _notAccepted('108');
    final message =
        rejections[code] ??
        switch (code) {
          '104' => 'YPT rejected the request.',
          '112' => 'YPT could not authenticate this account.',
          '113' => 'Wrong email or password.',
          'alert_server_error_msg' => 'YPT reported a server error.',
          null => 'YPT refused the request.',
          _ => 'YPT refused the request (code $code).',
        };
    return YptException(YptErrorKind.rejected, message, code: code);
  }
}
