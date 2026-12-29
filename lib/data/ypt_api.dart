import 'models.dart';

/// Why a call failed. The distinction drives behaviour: only [auth] may ever
/// discard the saved login, and only [network] means "try again later".
enum YptErrorKind { network, auth, rejected, protocol }

class YptException implements Exception {
  const YptException(this.kind, this.message, {this.code});

  final YptErrorKind kind;

  /// Safe to show to the user. Never contains credentials.
  final String message;

  /// YPT's own code (`c`), when present.
  final String? code;

  bool get isNetwork => kind == YptErrorKind.network;
  bool get isAuth => kind == YptErrorKind.auth;

  @override
  String toString() => 'YptException(${kind.name}, $message, code: $code)';
}

/// The only gateway to YPT. Every method throws [YptException] on failure and
/// never returns made-up empty data in place of an error.
abstract interface class YptApi {
  String? get token;
  set token(String? value);

  Future<AuthResult> signIn(String email, String password);

  /// Exchanges an already-verified Google identity for a YPT session. Throws
  /// `rejected` when no YPT account is linked to it.
  Future<AuthResult> signInWithGoogle({
    required String subjectId,
    required String email,
    required String accessToken,
  });

  Future<AccountSnapshot> account();

  Future<DayLog> dayLog(String date);

  /// One entry per day that has data, for the inclusive range.
  Future<List<DayLog>> range({
    required int userId,
    required String from,
    required String to,
  });

  Future<void> startStudy(Subject subject);

  /// Ends the session YPT is running for us. [studied] excludes nothing: it is
  /// the full slice from [start].
  Future<DayLog?> stopStudy({
    required Subject subject,
    required DateTime start,
    required Duration studied,
  });

  /// Records a finished slice the server never saw start (studied offline).
  Future<void> recordSession({
    required Subject subject,
    required DateTime start,
    required Duration studied,
  });

  Future<Subject> createSubject(String title, int color);
  Future<void> updateSubject(Subject subject);
  Future<void> archiveSubject(int id, {required bool archived});
  Future<void> reorderSubjects(List<int> ids);

  Future<List<StudyGroup>> groups();
  Future<List<GroupMember>> groupMembers(int groupId, {required int countryId});
  Future<List<GroupMember>> groupRanking(
    int groupId, {
    required RankPeriod period,
    required int countryId,
  });

  Future<int?> myCategoryRank({
    required int categoryId,
    required int countryId,
  });
  Future<List<RankEntry>> categoryRanking({
    required int categoryId,
    required int countryId,
    required RankPeriod period,
  });

  Future<List<DDay>> dDays();
  Future<void> createDDay(String title, DateTime date, int color);
  Future<void> deleteDDay(int id);

  Future<List<Todo>> todos(String date, {required int resetHour});
  Future<void> createTodo(
    String title, {
    required String date,
    required int resetHour,
    int? subjectId,
  });
  Future<void> setTodoDone(Todo todo, {required bool done});
  Future<void> deleteTodo(Todo todo);

  void close();
}
