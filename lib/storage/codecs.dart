/// JSON for the models this app keeps on disk. Unrelated to YPT's wire format.
library;

import '../data/models.dart';

int encodeInstant(DateTime t) => t.millisecondsSinceEpoch;

DateTime? decodeInstant(Object? ms) =>
    ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;

Map<String, dynamic> encodeSubject(Subject s) => {
  'id': s.id,
  'title': s.title,
  'color': s.color,
  'order': s.order,
  'archived': s.archived,
};

Subject decodeSubject(Map<String, dynamic> j) => Subject(
  id: j['id'] as int,
  title: j['title'] as String,
  color: j['color'] as int,
  order: j['order'] as int? ?? 100,
  archived: j['archived'] as bool? ?? false,
);

Map<String, dynamic> encodeAccount(AccountSnapshot a) => {
  'profile': {
    'id': a.profile.id,
    'nickname': a.profile.nickname,
    'email': a.profile.email,
    'category': a.profile.category,
    'categoryId': a.profile.categoryId,
    'countryId': a.profile.countryId,
  },
  'subjects': a.subjects.map(encodeSubject).toList(),
  if (a.today case final today?) 'today': _encodeDayLog(today),
};

AccountSnapshot decodeAccount(Map<String, dynamic> j) {
  final p = j['profile'] as Map<String, dynamic>;
  return AccountSnapshot(
    profile: Profile(
      id: p['id'] as int,
      nickname: p['nickname'] as String,
      email: p['email'] as String? ?? '',
      category: p['category'] as String? ?? '',
      categoryId: p['categoryId'] as int? ?? 0,
      countryId: p['countryId'] as int? ?? 0,
    ),
    subjects: [
      for (final s in j['subjects'] as List)
        decodeSubject(s as Map<String, dynamic>),
    ],
    today: j['today'] == null
        ? null
        : _decodeDayLog(j['today'] as Map<String, dynamic>),
  );
}

// Live status is deliberately not cached: it would be stale on the next start.
Map<String, dynamic> _encodeDayLog(DayLog d) => {
  'date': d.date,
  'total': d.total.inMilliseconds,
  'subjects': [
    for (final s in d.subjects)
      {
        'id': s.id,
        'title': s.title,
        'color': s.color,
        'ms': s.duration.inMilliseconds,
      },
  ],
  'sessions': [
    for (final s in d.sessions)
      {
        'subject': s.subject,
        'subjectId': s.subjectId,
        'color': s.color,
        'start': encodeInstant(s.start),
        'ms': s.duration.inMilliseconds,
      },
  ],
};

DayLog _decodeDayLog(Map<String, dynamic> j) => DayLog(
  date: j['date'] as String,
  total: Duration(milliseconds: j['total'] as int),
  subjects: [
    for (final s in j['subjects'] as List)
      SubjectTotal(
        id: s['id'] as int?,
        title: s['title'] as String,
        color: s['color'] as int?,
        duration: Duration(milliseconds: s['ms'] as int),
      ),
  ],
  sessions: [
    for (final s in j['sessions'] as List)
      StudySession(
        subject: s['subject'] as String,
        subjectId: s['subjectId'] as int?,
        color: s['color'] as int?,
        start: decodeInstant(s['start'])!,
        duration: Duration(milliseconds: s['ms'] as int),
      ),
  ],
);
