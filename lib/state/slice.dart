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
    this.reflected = false,
    this.target,
    this.rejections = 0,
  });

  factory Slice.fromJson(Map<String, dynamic> j) => Slice(
    userId: j['userId'] as int,
    subject: decodeSubject(j['subject'] as Map<String, dynamic>),
    start: decodeInstant(j['start'])!,
    studied: Duration(milliseconds: j['studied'] as int),
    serverStarted: j['serverStarted'] as bool,
    confirmedAt: decodeInstant(j['confirmedAt']),
    seenInLog: j['seenInLog'] as bool? ?? false,
    elsewhere: j['elsewhere'] as bool? ?? false,
    delivered: j['delivered'] as bool? ?? false,
    reflected: j['reflected'] as bool? ?? false,
    target: j['target'] == null
        ? null
        : Duration(milliseconds: j['target'] as int),
    rejections: j['rejections'] as int? ?? 0,
  );

  static const maxRejections = 5;

  final int userId;
  final Subject subject;
  final DateTime start;
  Duration studied;

  /// YPT acknowledged the start, so this slice is closed with a stop.
  bool serverStarted;
  DateTime? confirmedAt;

  /// A day log has shown this session as running.
  bool seenInLog;
  bool elsewhere;

  /// The start request may or may not have arrived. Not persisted: anything
  /// read back from disk is checked against the day log anyway.
  bool startUncertain = false;

  bool delivered;

  /// The server's day log includes it, so it is not added on top.
  bool reflected;

  /// Server total for the subject at which a delivered slice must be included.
  Duration? target;
  int rejections;

  String get id => '$userId-${start.microsecondsSinceEpoch ~/ 1000}';
  DateTime get end => start.add(studied);
  String get key => subjectKey(subject.title);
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
    'reflected': reflected,
    if (target case final t?) 'target': t.inMilliseconds,
    'rejections': rejections,
  };
}

/// Whether [session] in a day log is [slice] rather than one of [others]: two
/// slices of a subject can start within the tolerance of each other.
bool records(StudySession session, Slice slice, Iterable<Slice> others) {
  if (subjectKey(session.subject) != slice.key ||
      !startsNear(session.start, slice.start)) {
    return false;
  }
  final distance = session.start.difference(slice.start).abs();
  return !others.any(
    (o) =>
        o.id != slice.id &&
        o.key == slice.key &&
        session.start.difference(o.start).abs() < distance,
  );
}
