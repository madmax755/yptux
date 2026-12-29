/// Invented data for tests and screenshots.
library;

import 'package:yptux/core/study_day.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/state/controllers.dart';

/// A Wednesday afternoon.
final demoNow = DateTime(2026, 3, 18, 16, 20);
final demoToday = DateTime(2026, 3, 18);

const demoSubjects = [
  Subject(id: 1, title: 'Organic chemistry', color: 0xFF3FA66B),
  Subject(id: 2, title: 'Linear algebra', color: 0xFF3F8EDB),
  Subject(id: 3, title: 'Japanese grammar', color: 0xFFD9619A),
  Subject(id: 4, title: 'Thesis writing', color: 0xFFE8A13A),
  Subject(id: 5, title: 'Anatomy flashcards', color: 0xFF9B6BD3),
  Subject(id: 6, title: 'Reading', color: 0xFF2AA5A0),
];

const longSubjects = [
  Subject(
    id: 1,
    title: 'Advanced thermodynamics and statistical mechanics, part two',
    color: 0xFF3FA66B,
  ),
  Subject(
    id: 2,
    title: 'Pneumonoultramicroscopicsilicovolcanoconiosis',
    color: 0xFF3F8EDB,
  ),
  ...[
    Subject(id: 3, title: 'Japanese grammar', color: 0xFFD9619A),
    Subject(id: 4, title: 'Thesis writing', color: 0xFFE8A13A),
  ],
];

const demoArchived = [
  Subject(id: 9, title: 'Driving theory', color: 0xFF78879A, archived: true),
];

StudySession _session(Subject s, int hour, int minute, int length) =>
    StudySession(
      subject: s.title,
      subjectId: s.id,
      color: s.color,
      start: DateTime(2026, 3, 18, hour, minute),
      duration: Duration(minutes: length),
    );

List<StudySession> demoSessions(List<Subject> s) => [
  _session(s[1], 7, 10, 52),
  _session(s[2], 8, 20, 35),
  _session(s[0], 9, 30, 95),
  _session(s[3], 11, 40, 48),
  _session(s[1], 13, 15, 40),
  _session(s[0], 14, 56, 84),
];

List<SubjectTotal> totalsOf(List<StudySession> sessions) {
  final byTitle = <String, SubjectTotal>{};
  for (final s in sessions) {
    byTitle[s.subject] = SubjectTotal(
      id: s.subjectId,
      title: s.subject,
      color: s.color,
      duration: (byTitle[s.subject]?.duration ?? Duration.zero) + s.duration,
    );
  }
  return byTitle.values.toList()
    ..sort((a, b) => b.duration.compareTo(a.duration));
}

/// 26 weeks ending today, with a believable rhythm.
List<DayTotal> demoHistory() => [
  for (var back = 181; back >= 0; back--)
    () {
      final d = DateTime(2026, 3, 18 - back);
      final wobble = (back * 37 + d.weekday * 53) % 211;
      var minutes = 90 + wobble + (d.weekday >= 6 ? -60 : 40);
      if (back > 13 && (back % 17 == 0 || back % 29 == 3)) minutes = 0;
      if (back > 120) minutes = (minutes * 0.55).round();
      if (back == 0) minutes = 354;
      return DayTotal(StudyDay.format(d), Duration(minutes: minutes));
    }(),
];

const demoGroups = [
  StudyGroup(
    id: 1,
    name: 'Early birds',
    memberCount: 14,
    capacity: 30,
    goal: Duration(hours: 5),
    notice: 'Cameras off, phones away. Check in before nine.',
  ),
  StudyGroup(id: 2, name: 'Exam season 2026', memberCount: 48, capacity: 50),
  StudyGroup(id: 3, name: 'Night owls library', memberCount: 7, capacity: 20),
];

GroupMember _member(
  int id,
  String name,
  int minutes, {
  String? subject,
  int? since,
}) => GroupMember(
  userId: id,
  name: name,
  studied: Duration(minutes: minutes),
  isStudying: since != null,
  activeSince: since == null
      ? null
      : demoNow.subtract(Duration(minutes: since, seconds: id * 7 % 60)),
  subject: subject,
);

final demoMembers = [
  _member(11, 'Juniper', 412, subject: 'Contract law', since: 68),
  _member(42, 'Robin Vale', 354, subject: 'Organic chemistry', since: 24),
  _member(12, 'Tamsin', 301, subject: 'Calculus', since: 12),
  _member(13, 'Okapi', 188, subject: 'Pharmacology', since: 3),
  _member(14, 'Marlowe', 265),
  _member(15, 'Quillon', 140),
  _member(16, 'Sable', 35),
];

final demoRanking = [
  for (final (i, name) in [
    'Juniper',
    'Fennel',
    'Brisket',
    'Calloway',
    'Wren',
  ].indexed)
    RankEntry(
      position: i + 1,
      name: name,
      studied: Duration(minutes: 640 - i * 47),
    ),
  const RankEntry(
    position: 38,
    name: 'Robin Vale',
    studied: Duration(minutes: 354),
    isMe: true,
  ),
];

final demoDDays = [
  DDay(id: 1, title: 'Chemistry final', date: DateTime(2026, 3, 30)),
  DDay(id: 2, title: 'Thesis draft due', date: DateTime(2026, 4, 24)),
  DDay(id: 3, title: 'JLPT N2', date: DateTime(2026, 7, 5), color: 0xFFD9619A),
  DDay(id: 4, title: 'Lab report', date: DateTime(2026, 3, 15)),
];

const demoTodos = [
  Todo(
    id: 1,
    title: 'Problem set 7, questions 1 to 6',
    date: '2026-03-18',
    subjectId: 2,
    done: true,
  ),
  Todo(
    id: 2,
    title: 'Revise reaction mechanisms',
    date: '2026-03-18',
    subjectId: 1,
  ),
  Todo(
    id: 3,
    title: 'Draft the methods section',
    date: '2026-03-18',
    subjectId: 4,
  ),
  Todo(id: 4, title: 'Return library books', date: '2026-03-18'),
];

const demoProfile = Profile(
  id: 42,
  nickname: 'Robin Vale',
  email: 'robin@example.org',
  category: 'University students',
);
