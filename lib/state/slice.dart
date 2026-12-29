import 'dart:math';

import '../data/models.dart';
import '../storage/codecs.dart';

/// Server and client start times of the same slice differ by less than this.
const sliceTolerance = Duration(minutes: 3);

String subjectKey(String title) => title.trim().toLowerCase();

bool startsNear(DateTime a, DateTime b) =>
    a.difference(b).abs() <= sliceTolerance;

/// One uninterrupted stretch of study: live in the timer, then queued until YPT
/// has it, then remembered so it is neither shown nor adopted twice.
class Slice {
  Slice({
    required this.userId,
    required this.subject,
    required this.start,
    this.studied = Duration.zero,
    this.serverStarted = false,
    this.confirmedAt,
    this.seenInLog = false,
    this.elsewhere = false,
    this.delivered = false,
    this.unverified = false,
    this.target,
    this.rejections = 0,
  });

  factory Slice.fromJson(Map<String, dynamic> j) => Slice(
    userId: j['userId'] as int,
    subject: decodeSubject(j['subject'] as Map<String, dynamic>),
    start: decodeInstant(j['start'])!,
    studied: Duration(milliseconds: max(0, j['studied'] as int)),
    serverStarted: j['serverStarted'] as bool,
    confirmedAt: decodeInstant(j['confirmedAt']),
    seenInLog: j['seenInLog'] as bool? ?? false,
    elsewhere: j['elsewhere'] as bool? ?? false,
    delivered: j['delivered'] as bool? ?? false,
    target: j['target'] == null
        ? null
        : Duration(milliseconds: j['target'] as int),
    rejections: j['rejections'] as int? ?? 0,
  );

  static const maxRejections = 5;

  final int userId;

  /// Replaced once, if a session adopted without a name gets one.
  Subject subject;
  final DateTime start;
  Duration studied;

  /// YPT acknowledged the start, so this slice is closed with a stop.
  bool serverStarted;

  /// The latest YPT can have started this session, on its own clock once a day
  /// log has shown it.
  DateTime? confirmedAt;

  /// A day log has shown this session as running.
  bool seenInLog;
  bool elsewhere;

  /// YPT may not be in the state this slice assumes (unanswered start, restored
  /// from disk, started elsewhere), so the day log is checked before sending.
  /// Not persisted: everything read back is checked anyway.
  bool unverified;

  /// When a request that may have arrived unanswered was made: the day log can
  /// take a while to show it.
  DateTime? sentAt;

  bool delivered;

  /// The day log in hand includes it, so it is not added on top. Judged anew
  /// against every log, so never persisted.
  bool reflected = false;

  /// Server total for the subject at which a delivered slice must be included.
  Duration? target;
  int rejections;

  String get id => '$userId-${start.microsecondsSinceEpoch ~/ 1000}';
  DateTime get end => start.add(studied);
  String get key => subjectKey(subject.title);

  /// Whether YPT's [title] or [id] can mean this slice's subject. A rename
  /// keeps the id; a session adopted without a name (id 0) can be any.
  bool isFor(String title, [int? id]) =>
      subject.id == 0 || id == subject.id || subjectKey(title) == key;
  bool get stuck => !delivered && rejections >= maxRejections;

  /// Too short to count. It is still sent if the server is timing it.
  bool get negligible => studied < const Duration(seconds: 1);

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'subject': encodeSubject(subject),
    'start': encodeInstant(start),
    'studied': studied.inMilliseconds,
    'serverStarted': serverStarted,
    if (confirmedAt case final at?) 'confirmedAt': encodeInstant(at),
    'seenInLog': seenInLog,
    'elsewhere': elsewhere,
    'delivered': delivered,
    if (target case final t?) 'target': t.inMilliseconds,
    'rejections': rejections,
  };
}

/// Whether [session] in a day log is [slice] rather than one of [others]: two
/// slices of a subject can start within the tolerance of each other.
bool records(StudySession session, Slice slice, Iterable<Slice> others) {
  bool couldBe(Slice s) =>
      s.isFor(session.subject, session.subjectId) &&
      startsNear(session.start, s.start) &&
      // Much shorter than the slice, it is some other stretch of study.
      s.studied - session.duration <= const Duration(minutes: 1);
  if (!couldBe(slice)) return false;
  final distance = session.start.difference(slice.start).abs();
  return !others.any(
    (o) =>
        o.id != slice.id &&
        couldBe(o) &&
        session.start.difference(o.start).abs() < distance,
  );
}
