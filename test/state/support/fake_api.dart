import 'dart:async';

import 'package:yptux/core/study_day.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/data/ypt_api.dart';

const maths = Subject(id: 1, title: 'Maths', color: 0xFF0000FF, order: 1);
const art = Subject(id: 2, title: 'Art', color: 0xFF00FF00, order: 2);

const offlineError = YptException(YptErrorKind.network, 'offline');
const authError = YptException(YptErrorKind.auth, 'sign in again');
const rejectedError = YptException(YptErrorKind.rejected, 'no');
const protocolError = YptException(YptErrorKind.protocol, 'garbled');

/// A small in-memory YPT with controllable failures and delays.
class FakeApi implements YptApi {
  FakeApi(this.now);

  final DateTime Function() now;

  int userId = 7;
  final calls = <String>[];
  final sessions = <StudySession>[];
  List<Subject> subjects = [maths, art];
  ({String subject, DateTime since})? active;
  DateTime? lastStopped;

  bool offline = false;

  /// Errors thrown by the next calls of a method, in order.
  final failures = <String, List<YptException>>{};

  /// The request takes effect but the answer is lost.
  final loseResponse = <String>{};

  /// Calls of a method wait here before doing anything.
  final gates = <String, Completer<void>>{};

  /// Served instead of the real log while set.
  DayLog Function(String date)? staleLog;

  List<String> named(String method) => [
    for (final c in calls)
      if (c.split(' ').first == method) c,
  ];

  /// start/stop/record calls only, in the order they arrived.
  List<String> get writes => [
    for (final c in calls)
      if (const [
        'startStudy',
        'stopStudy',
        'recordSession',
      ].contains(c.split(' ').first))
        c,
  ];

  Future<T> _call<T>(String method, T Function() effect, [String? arg]) async {
    calls.add(arg == null ? method : '$method $arg');
    final gate = gates[method];
    if (gate != null) await gate.future;
    if (offline) throw offlineError;
    final queued = failures[method];
    if (queued != null && queued.isNotEmpty) throw queued.removeAt(0);
    final result = effect();
    if (loseResponse.remove(method)) throw offlineError;
    return result;
  }

  void addSession(Subject subject, DateTime start, Duration duration) =>
      sessions.add(
        StudySession(
          subject: subject.title,
          subjectId: subject.id,
          start: start,
          duration: duration,
        ),
      );

  DayLog log(String date) {
    final day = [
      for (final s in sessions)
        if (StudyDay.of(s.start) == date) s,
    ]..sort((a, b) => a.start.compareTo(b.start));
    final totals = <String, Duration>{};
    for (final s in day) {
      totals[s.subject] = (totals[s.subject] ?? Duration.zero) + s.duration;
    }
    return DayLog(
      date: date,
      total: totals.values.fold(Duration.zero, (a, b) => a + b),
      subjects: [
        for (final e in totals.entries)
          SubjectTotal(title: e.key, duration: e.value),
      ],
      sessions: day,
      isStudying: active != null,
      activeSince: active?.since,
      activeSubject: active?.subject,
      lastStoppedAt: lastStopped,
    );
  }

  AccountSnapshot get snapshot => AccountSnapshot(
    profile: Profile(id: userId, nickname: 'Sam', categoryId: 3, countryId: 4),
    subjects: subjects,
  );

  @override
  String? token;

  @override
  Future<AuthResult> signIn(String email, String password) => _call(
    'signIn',
    () => AuthResult(token: 'token-$userId', account: snapshot),
  );

  @override
  Future<AuthResult> signInWithGoogle({
    required String subjectId,
    required String email,
    required String accessToken,
  }) => _call(
    'signInWithGoogle',
    () => AuthResult(token: 'google-token', account: snapshot),
  );

  @override
  Future<AccountSnapshot> account() => _call('account', () => snapshot);

  @override
  Future<DayLog> dayLog(String date) =>
      _call('dayLog', () => staleLog?.call(date) ?? log(date), date);

  @override
  Future<List<DayLog>> range({
    required int userId,
    required String from,
    required String to,
  }) => _call('range', () {
    final dates = {for (final s in sessions) StudyDay.of(s.start)};
    return [
      for (final d in dates)
        if (d.compareTo(from) >= 0 && d.compareTo(to) <= 0) log(d),
    ];
  });

  /// What a start does to the server. Overridden to model other behaviours.
  void begin(Subject subject) =>
      active = (subject: subject.title, since: now());

  /// What a stop does to the server.
  void finish(Subject subject, DateTime start, Duration studied) {
    addSession(subject, start, studied);
    active = null;
    lastStopped = now();
  }

  @override
  Future<void> startStudy(Subject subject) =>
      _call('startStudy', () => begin(subject), subject.title);

  @override
  Future<DayLog?> stopStudy({
    required Subject subject,
    required DateTime start,
    required Duration studied,
  }) => _call('stopStudy', () {
    finish(subject, start, studied);
    return null;
  }, subject.title);

  @override
  Future<void> recordSession({
    required Subject subject,
    required DateTime start,
    required Duration studied,
  }) => _call(
    'recordSession',
    () => record(subject, start, studied),
    subject.title,
  );

  void record(Subject subject, DateTime start, Duration studied) =>
      addSession(subject, start, studied);

  @override
  Future<Subject> createSubject(String title, int color) => _call(
    'createSubject',
    () => Subject(id: 9, title: title, color: color, order: 9),
  );

  @override
  Future<void> updateSubject(Subject subject) => _call('updateSubject', () {});

  @override
  Future<void> archiveSubject(int id, {required bool archived}) =>
      _call('archiveSubject', () {});

  @override
  Future<void> reorderSubjects(List<int> ids) =>
      _call('reorderSubjects', () {});

  List<StudyGroup> groupList = const [
    StudyGroup(id: 1, name: 'One'),
    StudyGroup(id: 2, name: 'Two'),
  ];
  Map<int, List<GroupMember>> members = {};

  @override
  Future<List<StudyGroup>> groups() => _call('groups', () => groupList);

  @override
  Future<List<GroupMember>> groupMembers(
    int groupId, {
    required int countryId,
  }) => _call('groupMembers', () => members[groupId] ?? const [], '$groupId');

  @override
  Future<List<GroupMember>> groupRanking(
    int groupId, {
    required RankPeriod period,
    required int countryId,
  }) => _call(
    'groupRanking',
    () => [GroupMember(userId: 1, name: period.name, studied: Duration.zero)],
  );

  @override
  Future<int?> myCategoryRank({
    required int categoryId,
    required int countryId,
  }) => _call('myCategoryRank', () => 12);

  @override
  Future<List<RankEntry>> categoryRanking({
    required int categoryId,
    required int countryId,
    required RankPeriod period,
  }) => _call(
    'categoryRanking',
    () => [RankEntry(position: 1, name: period.name, studied: Duration.zero)],
  );

  List<Todo> todoList = [];
  List<DDay> dDayList = [];

  @override
  Future<List<DDay>> dDays() => _call('dDays', () => [...dDayList]);

  @override
  Future<void> createDDay(String title, DateTime date, int color) => _call(
    'createDDay',
    () => dDayList.add(DDay(id: dDayList.length, title: title, date: date)),
  );

  @override
  Future<void> deleteDDay(int id) =>
      _call('deleteDDay', () => dDayList.removeWhere((d) => d.id == id));

  @override
  Future<List<Todo>> todos(String date, {required int resetHour}) =>
      _call('todos', () => [...todoList.where((t) => t.date == date)], date);

  @override
  Future<void> createTodo(
    String title, {
    required String date,
    required int resetHour,
    int? subjectId,
  }) => _call(
    'createTodo',
    () =>
        todoList.add(Todo(id: 100 + todoList.length, title: title, date: date)),
  );

  @override
  Future<void> setTodoDone(Todo todo, {required bool done}) =>
      _call('setTodoDone', () {}, '$done');

  @override
  Future<void> deleteTodo(Todo todo) =>
      _call('deleteTodo', () => todoList.removeWhere((t) => t.id == todo.id));

  @override
  void close() {}
}
