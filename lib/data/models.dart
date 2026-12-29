/// Domain models shared by every layer. Plain data only: wire parsing lives in
/// `lib/data/wire.dart` so YPT's terse keys never leak out of the data layer.
library;

class Subject {
  const Subject({
    required this.id,
    required this.title,
    required this.color,
    this.order = 100,
    this.archived = false,
  });

  final int id;
  final String title;

  /// ARGB.
  final int color;
  final int order;
  final bool archived;

  Subject copyWith({String? title, int? color, int? order, bool? archived}) =>
      Subject(
        id: id,
        title: title ?? this.title,
        color: color ?? this.color,
        order: order ?? this.order,
        archived: archived ?? this.archived,
      );
}

/// One recorded study slice.
class StudySession {
  const StudySession({
    required this.subject,
    required this.start,
    required this.duration,
    this.subjectId,
    this.color,
  });

  final String subject;
  final int? subjectId;
  final int? color;

  /// Local time.
  final DateTime start;
  final Duration duration;

  DateTime get end => start.add(duration);
}

class SubjectTotal {
  const SubjectTotal({
    required this.title,
    required this.duration,
    this.id,
    this.color,
  });

  final int? id;
  final String title;
  final int? color;
  final Duration duration;
}

/// A study day as the server sees it.
class DayLog {
  const DayLog({
    required this.date,
    this.total = Duration.zero,
    this.subjects = const [],
    this.sessions = const [],
    this.isStudying = false,
    this.activeSince,
    this.lastStoppedAt,
    this.activeSubject,
  });

  /// `yyyy-MM-dd` study day (see [StudyDay]).
  final String date;
  final Duration total;

  /// Longest first.
  final List<SubjectTotal> subjects;

  /// Oldest first.
  final List<StudySession> sessions;

  /// Whether YPT believes a timer is running (possibly started on the phone).
  final bool isStudying;
  final DateTime? activeSince;
  final DateTime? lastStoppedAt;
  final String? activeSubject;
}

class Profile {
  const Profile({
    required this.id,
    required this.nickname,
    this.email = '',
    this.category = '',
    this.categoryId = 0,
    this.countryId = 0,
  });

  final int id;
  final String nickname;
  final String email;
  final String category;
  final int categoryId;
  final int countryId;
}

/// Everything `/user/v2/reload/info` (and sign-in) returns that we use.
class AccountSnapshot {
  const AccountSnapshot({
    required this.profile,
    required this.subjects,
    this.today,
  });

  final Profile profile;
  final List<Subject> subjects;
  final DayLog? today;
}

class AuthResult {
  const AuthResult({required this.token, required this.account});

  final String token;
  final AccountSnapshot account;
}

class StudyGroup {
  const StudyGroup({
    required this.id,
    required this.name,
    this.memberCount = 0,
    this.capacity = 0,
    this.goal,
    this.notice,
  });

  final int id;
  final String name;
  final int memberCount;
  final int capacity;
  final Duration? goal;
  final String? notice;
}

class GroupMember {
  const GroupMember({
    required this.userId,
    required this.name,
    required this.studied,
    this.isStudying = false,
    this.activeSince,
    this.subject,
  });

  final int userId;
  final String name;

  /// Today, or over the ranking period when returned by a ranking call.
  final Duration studied;
  final bool isStudying;
  final DateTime? activeSince;
  final String? subject;
}

enum RankPeriod { day, week, month }

class RankEntry {
  const RankEntry({
    required this.position,
    required this.name,
    required this.studied,
    this.userId,
    this.isMe = false,
  });

  final int position;
  final int? userId;
  final String name;
  final Duration studied;
  final bool isMe;
}

class DDay {
  const DDay({
    required this.id,
    required this.title,
    required this.date,
    this.color,
  });

  final int id;
  final String title;

  /// Local midnight of the target day.
  final DateTime date;
  final int? color;
}

class Todo {
  const Todo({
    required this.id,
    required this.title,
    required this.date,
    this.done = false,
    this.subjectId,
    this.raw = const {},
  });

  final int id;
  final String title;

  /// `yyyy-MM-dd` study day.
  final String date;
  final bool done;
  final int? subjectId;

  /// Untouched server object, needed because edits must echo unknown fields.
  final Map<String, dynamic> raw;
}
