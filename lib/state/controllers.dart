/// Contracts between the UI and the app logic. Screens depend only on this
/// file, so they can be built and tested against fakes.
library;

import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/ypt_api.dart';

enum AuthPhase { restoring, signedOut, signingIn, signedIn }

abstract class AuthController extends ChangeNotifier {
  AuthPhase get phase;
  Profile? get profile;

  /// Human-readable, null when there is nothing to report.
  String? get error;

  /// False until the user supplies a Google OAuth client (see README).
  bool get googleConfigured;

  /// Restores the saved login. A network failure keeps the user signed in with
  /// cached data; only an explicit auth rejection signs out.
  Future<void> restore();
  Future<void> signIn(String email, String password);

  /// Opens the system browser. [cancelGoogle] aborts the wait.
  Future<void> signInWithGoogle();
  void cancelGoogle();
  Future<void> configureGoogle({
    required String clientId,
    required String clientSecret,
  });

  /// Stops a running timer first, then forgets the login.
  Future<void> signOut();
}

enum TimerPhase { idle, running, paused }

enum PomodoroPhase { focus, shortBreak, longBreak }

abstract class TimerController extends ChangeNotifier {
  TimerPhase get phase;

  /// Non-archived, in display order.
  List<Subject> get subjects;
  List<Subject> get archivedSubjects;

  /// The running/paused subject.
  Subject? get active;

  /// Last used subject, what [toggle] starts.
  Subject? get lastUsed;

  /// Elapsed study time of the current session including earlier slices before
  /// a pause. Recomputed from wall-clock instants, never from tick counts.
  Duration get elapsed;

  /// Length of the current pause.
  Duration get pausedFor;

  /// Today including the live slice.
  Duration get todayTotal;
  Duration todayFor(Subject subject);

  /// Today's subjects including the live slice, longest first.
  List<SubjectTotal> get todayBySubject;
  List<StudySession> get todaySessions;

  /// True when the running session was started on another device.
  bool get startedElsewhere;

  bool get loading;

  /// Transient message for a snackbar; cleared with [clearNotice].
  String? get notice;
  void clearNotice();

  /// Starting while another subject runs switches to it.
  Future<void> start(Subject subject);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();

  /// running -> pause, paused -> resume, idle -> start [lastUsed].
  Future<void> toggle();

  Future<void> refresh();

  Future<void> createSubject(String title, int color);
  Future<void> updateSubject(Subject subject);
  Future<void> setArchived(Subject subject, {required bool archived});
  Future<void> reorder(List<Subject> subjects);

  // Pomodoro: null when off.
  bool get pomodoroEnabled;
  set pomodoroEnabled(bool value);
  PomodoroPhase get pomodoroPhase;
  Duration get pomodoroRemaining;

  /// Completed focus blocks in this cycle.
  int get pomodoroRound;
  Future<void> skipPomodoroPhase();
}

/// Slices that have not reached YPT yet.
abstract class SyncController extends ChangeNotifier {
  bool get online;
  int get pending;

  /// Sessions YPT has repeatedly refused; they need the user's decision.
  int get stuck;

  /// Study time held by the [stuck] sessions.
  Duration get stuckTotal;
  bool get syncing;
  Future<void> syncNow();
  Future<void> discardStuck();
}

class DayTotal {
  const DayTotal(this.date, this.total);
  final String date;
  final Duration total;
}

abstract class StatsController extends ChangeNotifier {
  bool get loading;
  String? get error;

  /// Local midnight of the selected day.
  DateTime get selectedDay;
  DayLog? get day;

  /// Last ~26 weeks ending today, one entry per calendar day, oldest first.
  List<DayTotal> get history;

  /// Consecutive days with study up to today (today may still be empty).
  int get streak;
  int? get categoryRank;
  RankPeriod get rankPeriod;
  List<RankEntry> get ranking;

  Future<void> load();
  Future<void> selectDay(DateTime day);
  Future<void> selectRankPeriod(RankPeriod period);
}

abstract class GroupsController extends ChangeNotifier {
  bool get loading;
  String? get error;
  List<StudyGroup> get groups;
  StudyGroup? get selected;

  /// Studying first, then by time studied.
  List<GroupMember> get members;

  /// Null shows [members] (live view).
  RankPeriod? get rankingPeriod;
  List<GroupMember> get ranking;

  Future<void> load();
  Future<void> select(StudyGroup group);
  Future<void> showRanking(RankPeriod? period);

  /// Polling runs only while a screen that shows groups is visible.
  void setVisible(bool visible);
}

abstract class PlannerController extends ChangeNotifier {
  bool get loading;
  String? get error;
  List<DDay> get dDays;

  /// Local midnight.
  DateTime get selectedDay;
  List<Todo> get todos;

  Future<void> load();
  Future<void> selectDay(DateTime day);
  Future<void> addDDay(String title, DateTime date, int color);
  Future<void> removeDDay(DDay dDay);
  Future<void> addTodo(String title);
  Future<void> toggleTodo(Todo todo);
  Future<void> removeTodo(Todo todo);
}

/// [system] takes the desktop's own colours where it publishes them.
enum ThemeChoice { system, light, dark }

/// Colours (ARGB) of a desktop with a system-wide theme.
@immutable
class DesktopTheme {
  const DesktopTheme({
    required this.light,
    required this.background,
    required this.foreground,
    required this.accent,
    this.danger,
    this.cornerRadius = 0,
  });

  final bool light;
  final int background;
  final int foreground;
  final int accent;
  final int? danger;
  final double cornerRadius;
}

@immutable
class Settings {
  const Settings({
    this.theme = ThemeChoice.system,
    this.dayResetHour = 5,
    this.dailyGoal = const Duration(hours: 4),
    this.pauseOnSleep = true,
    this.pauseOnLock = false,
    this.notifications = true,
    this.closeToTray = true,
    this.focusMinutes = 25,
    this.shortBreakMinutes = 5,
    this.longBreakMinutes = 15,
    this.roundsBeforeLongBreak = 4,
  });

  final ThemeChoice theme;
  final int dayResetHour;
  final Duration dailyGoal;
  final bool pauseOnSleep;
  final bool pauseOnLock;
  final bool notifications;

  /// Only honoured when a tray is actually available.
  final bool closeToTray;
  final int focusMinutes;
  final int shortBreakMinutes;
  final int longBreakMinutes;
  final int roundsBeforeLongBreak;

  Settings copyWith({
    ThemeChoice? theme,
    int? dayResetHour,
    Duration? dailyGoal,
    bool? pauseOnSleep,
    bool? pauseOnLock,
    bool? notifications,
    bool? closeToTray,
    int? focusMinutes,
    int? shortBreakMinutes,
    int? longBreakMinutes,
    int? roundsBeforeLongBreak,
  }) => Settings(
    theme: theme ?? this.theme,
    dayResetHour: dayResetHour ?? this.dayResetHour,
    dailyGoal: dailyGoal ?? this.dailyGoal,
    pauseOnSleep: pauseOnSleep ?? this.pauseOnSleep,
    pauseOnLock: pauseOnLock ?? this.pauseOnLock,
    notifications: notifications ?? this.notifications,
    closeToTray: closeToTray ?? this.closeToTray,
    focusMinutes: focusMinutes ?? this.focusMinutes,
    shortBreakMinutes: shortBreakMinutes ?? this.shortBreakMinutes,
    longBreakMinutes: longBreakMinutes ?? this.longBreakMinutes,
    roundsBeforeLongBreak: roundsBeforeLongBreak ?? this.roundsBeforeLongBreak,
  );
}

abstract class SettingsController extends ChangeNotifier {
  Settings get value;
  Future<void> update(Settings next);
}

/// Window behaviour the UI can request.
abstract class WindowController extends ChangeNotifier {
  bool get mini;
  Future<void> setMini(bool mini);

  /// Whether a tray host exists on this desktop.
  bool get trayAvailable;
}

/// Re-exported so screens need a single import for error handling.
typedef ApiError = YptException;
