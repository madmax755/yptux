import 'package:yptux/core/study_day.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/state/controllers.dart';

import 'demo.dart';

class FakeAuth extends AuthController {
  @override
  AuthPhase phase = AuthPhase.signedIn;
  @override
  Profile? profile = demoProfile;
  @override
  String? error;
  @override
  bool googleConfigured = false;

  final calls = <String>[];

  void set(AuthPhase next, {String? error}) {
    phase = next;
    this.error = error;
    notifyListeners();
  }

  @override
  Future<void> restore() async => calls.add('restore');

  @override
  Future<void> signIn(String email, String password) async {
    calls.add('signIn $email');
    set(AuthPhase.signedOut, error: 'Wrong email or password.');
  }

  @override
  Future<void> signInWithGoogle() async {
    calls.add('google');
    set(AuthPhase.signingIn);
  }

  @override
  void cancelGoogle() {
    calls.add('cancelGoogle');
    set(AuthPhase.signedOut);
  }

  @override
  Future<void> configureGoogle({
    required String clientId,
    required String clientSecret,
  }) async {
    calls.add('configureGoogle $clientId');
    googleConfigured = true;
    notifyListeners();
  }

  @override
  Future<void> signOut() async {
    calls.add('signOut');
    set(AuthPhase.signedOut);
  }
}

class FakeTimer extends TimerController {
  FakeTimer({List<Subject> subjects = demoSubjects})
    : subjects = [...subjects],
      todaySessions = subjects.length >= 4 ? demoSessions(subjects) : [] {
    active = subjects.firstOrNull;
    lastUsed = active;
    if (active == null) phase = TimerPhase.idle;
  }

  final calls = <String>[];

  @override
  TimerPhase phase = TimerPhase.running;
  @override
  List<Subject> subjects;
  @override
  List<Subject> archivedSubjects = [...demoArchived];
  @override
  Subject? active;
  @override
  Subject? lastUsed;
  @override
  Duration elapsed = const Duration(hours: 1, minutes: 24, seconds: 7);
  @override
  Duration pausedFor = const Duration(minutes: 4);
  @override
  List<StudySession> todaySessions;
  @override
  bool startedElsewhere = false;
  @override
  bool loading = false;
  @override
  String? notice;
  @override
  bool pomodoroEnabled = true;
  @override
  PomodoroPhase pomodoroPhase = PomodoroPhase.focus;
  @override
  Duration pomodoroRemaining = const Duration(minutes: 18, seconds: 22);
  @override
  int pomodoroRound = 1;

  void changed() => notifyListeners();

  @override
  Duration get todayTotal =>
      todaySessions.fold(Duration.zero, (sum, s) => sum + s.duration);

  @override
  Duration todayFor(Subject subject) => todaySessions
      .where((s) => s.subjectId == subject.id)
      .fold(Duration.zero, (sum, s) => sum + s.duration);

  @override
  List<SubjectTotal> get todayBySubject => totalsOf(todaySessions);

  @override
  void clearNotice() => notice = null;

  @override
  Future<void> start(Subject subject) async {
    calls.add('start ${subject.id}');
    active = lastUsed = subject;
    phase = TimerPhase.running;
    elapsed = Duration.zero;
    changed();
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    phase = TimerPhase.paused;
    changed();
  }

  @override
  Future<void> resume() async {
    calls.add('resume');
    phase = TimerPhase.running;
    changed();
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    phase = TimerPhase.idle;
    active = null;
    elapsed = Duration.zero;
    changed();
  }

  @override
  Future<void> toggle() async => switch (phase) {
    TimerPhase.running => pause(),
    TimerPhase.paused => resume(),
    TimerPhase.idle => start(lastUsed!),
  };

  @override
  Future<void> refresh() async => calls.add('refresh');

  @override
  Future<void> createSubject(String title, int color) async {
    calls.add('create $title');
    subjects = [
      ...subjects,
      Subject(id: 100 + subjects.length, title: title, color: color),
    ];
    changed();
  }

  @override
  Future<void> updateSubject(Subject subject) async {
    calls.add('update ${subject.title}');
    subjects = [for (final s in subjects) s.id == subject.id ? subject : s];
    changed();
  }

  @override
  Future<void> setArchived(Subject subject, {required bool archived}) async {
    calls.add('archive ${subject.id} $archived');
  }

  @override
  Future<void> reorder(List<Subject> subjects) async {
    calls.add('reorder ${subjects.map((s) => s.id).join(',')}');
    this.subjects = subjects;
    changed();
  }

  @override
  Future<void> skipPomodoroPhase() async => calls.add('skip');
}

class FakeSync extends SyncController {
  @override
  bool online = true;
  @override
  int pending = 0;
  @override
  int stuck = 0;
  @override
  Duration stuckTotal = Duration.zero;
  @override
  bool syncing = false;

  final calls = <String>[];

  @override
  Future<void> syncNow() async => calls.add('syncNow');

  @override
  Future<void> discardStuck() async => calls.add('discardStuck');
}

class FakeStats extends StatsController {
  @override
  bool loading = false;
  @override
  String? error;
  @override
  DateTime selectedDay = demoToday;
  @override
  List<DayTotal> history = demoHistory();
  @override
  DayLog? day = DayLog(
    date: StudyDay.format(demoToday),
    total: const Duration(minutes: 354),
    sessions: demoSessions(demoSubjects),
    subjects: totalsOf(demoSessions(demoSubjects)),
  );
  @override
  int streak = 23;
  @override
  int? categoryRank = 38;
  @override
  RankPeriod rankPeriod = RankPeriod.day;
  @override
  List<RankEntry> ranking = demoRanking;

  final calls = <String>[];

  @override
  Future<void> load() async => calls.add('load');

  @override
  Future<void> selectDay(DateTime day) async {
    calls.add('selectDay ${StudyDay.format(day)}');
    selectedDay = day;
    notifyListeners();
  }

  @override
  Future<void> selectRankPeriod(RankPeriod period) async {
    calls.add('rank ${period.name}');
    rankPeriod = period;
    notifyListeners();
  }
}

class FakeGroups extends GroupsController {
  @override
  bool loading = false;
  @override
  String? error;
  @override
  List<StudyGroup> groups = demoGroups;
  @override
  StudyGroup? selected = demoGroups.first;
  @override
  List<GroupMember> members = demoMembers;
  @override
  RankPeriod? rankingPeriod;
  @override
  List<GroupMember> ranking = demoMembers;

  final calls = <String>[];

  @override
  Future<void> load() async => calls.add('load');

  @override
  Future<void> select(StudyGroup group) async {
    calls.add('select ${group.id}');
    selected = group;
    notifyListeners();
  }

  @override
  Future<void> showRanking(RankPeriod? period) async {
    calls.add('ranking ${period?.name}');
    rankingPeriod = period;
    notifyListeners();
  }

  @override
  void setVisible(bool visible) => calls.add('visible $visible');
}

class FakePlanner extends PlannerController {
  @override
  bool loading = false;
  @override
  String? error;
  @override
  List<DDay> dDays = demoDDays;
  @override
  DateTime selectedDay = demoToday;
  @override
  List<Todo> todos = demoTodos;

  final calls = <String>[];

  @override
  Future<void> load() async => calls.add('load');

  @override
  Future<void> selectDay(DateTime day) async {
    calls.add('selectDay ${StudyDay.format(day)}');
    selectedDay = day;
    notifyListeners();
  }

  @override
  Future<void> addDDay(String title, DateTime date, int color) async =>
      calls.add('addDDay $title');

  @override
  Future<void> removeDDay(DDay dDay) async => calls.add('removeDDay');

  @override
  Future<void> addTodo(String title) async => calls.add('addTodo $title');

  @override
  Future<void> toggleTodo(Todo todo) async => calls.add('toggle ${todo.id}');

  @override
  Future<void> removeTodo(Todo todo) async => calls.add('remove ${todo.id}');
}

class FakeSettings extends SettingsController {
  @override
  Settings value = const Settings(dailyGoal: Duration(hours: 8));

  @override
  Future<void> update(Settings next) async {
    value = next;
    notifyListeners();
  }
}

class FakeWindow extends WindowController {
  @override
  bool mini = false;
  @override
  bool trayAvailable = true;

  @override
  Future<void> setMini(bool mini) async {
    this.mini = mini;
    notifyListeners();
  }
}
