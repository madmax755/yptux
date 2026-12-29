/// Defensive parsing of YPT's terse JSON. Nothing outside `lib/data` should see
/// these keys. A malformed item is dropped (`null`) rather than failing a list.
library;

import 'dart:convert';
import 'dart:math';

import '../core/study_day.dart';
import 'models.dart';

typedef Json = Map<String, dynamic>;

const int _fallbackColor = 0xFF9E9E9E;

/// YPT uses dates like 2019-07-01 (and older) to mean "never".
const int _firstRealYear = 2020;

int? asInt(Object? value) => switch (value) {
  int v => v,
  double v when v.isFinite => v.toInt(),
  String v => int.tryParse(v.trim()) ?? asInt(double.tryParse(v.trim())),
  _ => null,
};

bool? asBool(Object? value) => switch (value) {
  bool v => v,
  num v => v != 0,
  'true' || '1' => true,
  'false' || '0' => false,
  _ => null,
};

String asText(Object? value) =>
    value is String || value is num ? value.toString().trim() : '';

Json? asMap(Object? value) => value is Map<String, dynamic> ? value : null;

Iterable<Json> asMaps(Object? value) =>
    value is List ? value.whereType<Json>() : const [];

/// An ISO timestamp (or epoch milliseconds) as local time.
DateTime? asInstant(Object? value) {
  final parsed = switch (value) {
    String v => DateTime.tryParse(v.trim())?.toLocal(),
    int v when v > 0 && v < 8640000000000000 =>
      DateTime.fromMillisecondsSinceEpoch(v),
    _ => null,
  };
  return parsed == null || parsed.year < _firstRealYear ? null : parsed;
}

/// Normalises `2026-9-3` or `2026-09-03T…` to `2026-09-03`.
String? asDay(Object? value) {
  final match = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})')
      .firstMatch(asText(value));
  if (match == null) return null;
  final [year, month, day] = [
    for (var i = 1; i <= 3; i++) int.parse(match.group(i)!),
  ];
  return StudyDay.format(DateTime(year, month, day));
}

int? asColor(Object? value) {
  final color = asInt(value);
  // Java clients store ARGB signed, so mask back to 32 bits.
  return color == null || color == 0 ? null : color & 0xFFFFFFFF;
}

Duration _millis(Object? value) =>
    Duration(milliseconds: max(0, asInt(value) ?? 0));

/// The `user_id` claim of YPT's JWT, for responses that omit the account id.
int? jwtUserId(String? token) {
  final parts = token?.split('.') ?? const [];
  if (parts.length != 3) return null;
  try {
    final payload = utf8.decode(
      base64Url.decode(base64Url.normalize(parts[1])),
    );
    return asInt(asMap(jsonDecode(payload))?['user_id']);
  } on FormatException {
    return null;
  }
}

Subject? parseSubject(Json json) {
  final id = asInt(json['id']);
  final title = asText(json['tt'] ?? json['title']);
  if (id == null || id <= 0 || title.isEmpty) return null;
  return Subject(
    id: id,
    title: title,
    color: asColor(json['co']) ?? _fallbackColor,
    order: asInt(json['or']) ?? 100,
    archived: asBool(json['ia']) ?? false,
  );
}

/// Live (not deleted) subjects in display order.
List<Subject> parseSubjects(Object? list) =>
    asMaps(list)
        .where((json) => asBool(json['dl']) != true)
        .map(parseSubject)
        .nonNulls
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));

/// Id and colour of subjects, looked up by title or id.
class _SubjectIndex {
  _SubjectIndex(Iterable<Json> entries) {
    for (final json in entries) {
      final title = asText(json['tt'] ?? json['t']);
      if (title.isEmpty) continue;
      final id = asInt(json['id']);
      final color = asColor(json['co'] ?? json['c']);
      if (id != null) {
        ids.putIfAbsent(title, () => id);
        titles[id] = title;
      }
      if (color != null) colors.putIfAbsent(title, () => color);
    }
  }

  final ids = <String, int>{};
  final titles = <int, String>{};
  final colors = <String, int>{};
}

/// Builds a day from the `dl` object.
///
/// [totals] is the `ss` list and `dl['ls']` the sessions. Both report the same
/// time, so each is summed on its own and the larger wins per subject.
/// [lookup] only supplies ids and colours. [profile] is the `p` object, which
/// carries the running state when `dl` does not. Without either, a last start
/// after the last stop means running, but only if [now] is given.
DayLog parseDayLog(
  Json dl, {
  required String date,
  Object? totals,
  Iterable<Json> lookup = const [],
  Json? profile,
  DateTime? now,
}) {
  final index = _SubjectIndex([...asMaps(totals), ...lookup]);
  final fromTotals = <String, int>{};
  for (final json in asMaps(totals)) {
    final title = asText(json['tt']);
    final millis = _millis(json['sm']).inMilliseconds;
    if (title.isEmpty || millis == 0) continue;
    fromTotals[title] = (fromTotals[title] ?? 0) + millis;
  }

  final fromSessions = <String, int>{};
  final sessions = <StudySession>[];
  var sessionMillis = 0;
  for (final json in asMaps(dl['ls'])) {
    final duration = _millis(json['sm']);
    if (duration == Duration.zero) continue;
    final id = asInt(json['subject_id'] ?? json['si'] ?? json['sid']);
    final title = index.titles[id] ?? asText(json['sb']);
    sessionMillis += duration.inMilliseconds;
    if (title.isNotEmpty) {
      fromSessions[title] =
          (fromSessions[title] ?? 0) + duration.inMilliseconds;
    }
    final start = asInstant(json['st']);
    if (start == null) continue;
    sessions.add(
      StudySession(
        subject: title,
        subjectId: id ?? index.ids[title],
        color: index.colors[title],
        start: start,
        duration: duration,
      ),
    );
  }
  sessions.sort((a, b) => a.start.compareTo(b.start));

  final subjects = [
    for (final title in {...fromTotals.keys, ...fromSessions.keys})
      SubjectTotal(
        id: index.ids[title],
        title: title,
        color: index.colors[title],
        duration: Duration(
          milliseconds: max(fromTotals[title] ?? 0, fromSessions[title] ?? 0),
        ),
      ),
  ]..sort((a, b) => b.duration.compareTo(a.duration));

  final started = asInstant(dl['st'] ?? profile?['st']);
  final stopped = asInstant(dl['sp'] ?? profile?['sp']);
  final studying =
      asBool(dl['is']) ??
      asBool(profile?['is']) ??
      _looksRunning(started, stopped, now);
  final activeSubject = asText(dl['sb'] ?? profile?['sb']);

  return DayLog(
    date: date,
    // Each source is free of double counting by itself, unlike their sum.
    total: Duration(
      milliseconds: [
        _millis(dl['sm']).inMilliseconds,
        fromTotals.values.fold(0, (a, b) => a + b),
        sessionMillis,
      ].reduce(max),
    ),
    subjects: subjects,
    sessions: sessions,
    isStudying: studying,
    activeSince: studying ? started : null,
    lastStoppedAt: stopped,
    activeSubject: studying && activeSubject.isNotEmpty ? activeSubject : null,
  );
}

bool _looksRunning(DateTime? started, DateTime? stopped, DateTime? now) {
  if (now == null || started == null) return false;
  if (stopped != null && !started.isAfter(stopped)) return false;
  return now.difference(started) < const Duration(days: 1);
}

/// Days of a `/logs/range/days` response, oldest first.
List<DayLog> parseRange(Json json, {required String from, required String to}) {
  final lookup = [...asMaps(json['ss']), ...asMaps(json['sbs'])];
  final days = <String, Json>{};
  for (final entry in asMaps(json['ls'])) {
    final date = asDay(entry['dt']);
    if (date == null || date.compareTo(from) < 0 || date.compareTo(to) > 0) {
      continue;
    }
    final day = days.putIfAbsent(date, () => {'ls': [], 'ss': [], 'sm': 0});
    (day['ls'] as List).addAll(asMaps(entry['ls']));
    (day['ss'] as List).addAll(asMaps(entry['ss']));
    day['sm'] = max(day['sm'] as int, asInt(entry['sm']) ?? 0);
  }
  return [
    for (final date in days.keys.toList()..sort())
      parseDayLog(
        days[date]!,
        date: date,
        totals: days[date]!['ss'],
        lookup: lookup,
      ),
  ].where((day) => day.total > Duration.zero).toList();
}

/// The sign-in / reload payload. Returns `null` without an id or subject list.
AccountSnapshot? parseAccount(
  Json json, {
  required DateTime now,
  int? fallbackUserId,
}) {
  final p = asMap(json['p']);
  final id = asInt(json['id'] ?? p?['id']) ?? fallbackUserId;
  if (id == null || json['ss'] is! List) return null;
  return AccountSnapshot(
    profile: Profile(
      id: id,
      nickname: asText(json['n'] ?? p?['n']),
      email: asText(json['e']),
      category: asText(json['ct']),
      categoryId: asInt(json['ci']) ?? 0,
      countryId: asInt(json['coid']) ?? 0,
    ),
    subjects: parseSubjects(json['ss']),
    today: _accountToday(json, now),
  );
}

DayLog? _accountToday(Json json, DateTime now) {
  final today = StudyDay.of(now);
  final dl = asMap(json['dl']);
  final p = asMap(json['p']);
  // `dl` is the last day with data, which may be long ago.
  if (dl != null && asDay(dl['dt']) == (asDay(json['today']) ?? today)) {
    return parseDayLog(
      dl,
      date: today,
      totals: json['ss'],
      profile: p,
      now: now,
    );
  }
  if (asBool(p?['is']) != true) return null;
  return parseDayLog(const {}, date: today, profile: p);
}

StudyGroup? parseGroup(Json json) {
  final id = asInt(json['id'] ?? json['groupID']);
  final name = asText(json['t'] ?? json['title']);
  if (id == null || name.isEmpty) return null;
  final goalHours = asInt(json['gt']) ?? 0;
  final notice = asText(json['sn'] ?? json['nt']);
  return StudyGroup(
    id: id,
    name: name,
    memberCount: asInt(json['jc']) ?? 0,
    capacity: asInt(json['mc']) ?? 0,
    goal: goalHours > 0 ? Duration(hours: goalHours) : null,
    notice: notice.isEmpty ? null : notice,
  );
}

GroupMember? parseMember(Json json) {
  final userId = asInt(json['ud']);
  if (userId == null) return null;
  final dl = asMap(json['dl']);
  final studying = asBool(dl?['is']) ?? false;
  final subject = asText(dl?['sn'] ?? dl?['sb']);
  return GroupMember(
    userId: userId,
    name: asText(json['n']),
    studied: _millis(dl?['sm'] ?? json['sm']),
    isStudying: studying,
    activeSince: studying ? asInstant(dl?['st']) : null,
    subject: studying && subject.isNotEmpty ? subject : null,
  );
}

RankEntry? parseRankEntry(Json json, {required int position, int? myId}) {
  final userId = asInt(json['ud']);
  final name = asText(json['n']);
  if (userId == null && name.isEmpty) return null;
  // `sd` here is an avatar id, not a study time.
  return RankEntry(
    position: asInt(json['rank']) ?? position,
    userId: userId,
    name: name,
    studied: _millis(asMap(json['dl'])?['sm'] ?? json['sm']),
    isMe: myId != null && userId == myId,
  );
}

DDay? parseDDay(Json json) {
  final id = asInt(json['id']);
  final date = asDay(json['dt'] ?? json['date']);
  if (id == null || date == null) return null;
  return DDay(
    id: id,
    title: asText(json['tt'] ?? json['title']),
    date: DateTime.parse(date),
    color: asColor(json['color'] ?? json['c']),
  );
}

/// `null` for deleted or unscheduled items.
Todo? parseTodo(Json json, {required int resetHour}) {
  final id = asInt(json['id']);
  if (id == null || asBool(json['dl']) == true) return null;
  // All-day items are stamped midnight UTC: only their date is meaningful.
  final start = asInstant(json['sa']);
  final date = asBool(json['ad']) == true
      ? asDay(json['sa'])
      : start == null
      ? null
      : StudyDay.of(start, resetHour: resetHour);
  if (date == null) return null;
  return Todo(
    id: id,
    title: asText(json['t']),
    date: date,
    done: json['s'] != null && json['s'] != 0 && json['s'] != false,
    subjectId: asInt(json['sd']),
    raw: json,
  );
}
