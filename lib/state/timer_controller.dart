import 'dart:async';

import '../core/study_day.dart';
import '../data/models.dart';
import '../data/ypt_api.dart';
import '../storage/codecs.dart';
import '../storage/json_store.dart';
import 'auth_controller.dart';
import 'controllers.dart';
import 'slice.dart';
import 'sync_controller.dart';

class _Session {
  _Session(this.subject, {this.accumulated = Duration.zero});

  Subject subject;

  /// Study time of the slices before the last pause.
  Duration accumulated;

  /// Null while paused.
  Slice? live;
  DateTime? pausedSince;
}

class TimerControllerImpl extends TimerController {
  TimerControllerImpl({
    required this.auth,
    required this.sync,
    required this.api,
    required JsonStore sessionStore,
    required this.settings,
    DateTime Function()? now,
    this.onPomodoroPhase,
  }) : _store = sessionStore,
       _now = now ?? DateTime.now {
    _today = _studyDay(_now());
    sync
      ..liveSlice = (() => _session?.live)
      ..onDayLog = _applyReply
      ..addListener(_onSync);
    auth
      ..beforeSignOut = _closeForSignOut
      ..addListener(_onAuth);
    _onAuth();
  }

  static const pollInterval = Duration(seconds: 60);
  static const _sleepBudget = Duration(seconds: 3);

  /// Away for longer than this (crash, power loss), nobody can say the study
  /// went on, so the slice ends when the app was last known to be running.
  static const _abandonedSession = Duration(hours: 1);

  /// A break noticed this late ended while nobody was there.
  static const _abandonedBreak = Duration(minutes: 1);

  /// The server's clock and ours may disagree by this much.
  static const _clockSkew = Duration(minutes: 1);

  /// Two starts this close are one session seen by both sides.
  static const _sameStart = Duration(seconds: 5);

  final AuthControllerImpl auth;
  final SyncControllerImpl sync;
  final YptApi api;
  final SettingsController settings;
  final JsonStore _store;
  final DateTime Function() _now;
  void Function(PomodoroPhase next)? onPomodoroPhase;

  int? _userId;

  /// The saved session has been restored, so clicks can act at once.
  bool _ready = false;
  Future<void> _activation = Future.value();
  _Session? _session;
  int? _lastSubjectId;
  DayLog? _log;
  late String _today;
  String? _notice;
  bool _loading = false;
  bool _slept = false;
  bool _disposed = false;
  Timer? _tick;
  Timer? _poll;

  /// The minute figures listeners last heard of from a tick.
  (int, int)? _ticked;

  /// Today without the live slice. Adding the day up is too much for every
  /// tick, and it only changes when listeners are told.
  Duration? _settled;
  Future<void> _writes = Future.value();

  /// Bumped by every timer transition; a day log requested before one says
  /// nothing about the state after it.
  int _generation = 0;
  int _fetches = 0;

  bool _pomodoro = false;
  PomodoroPhase _pomodoroPhase = PomodoroPhase.focus;
  int _round = 0;
  Duration? _frozen;
  DateTime? _deadline;

  // State.

  @override
  TimerPhase get phase => switch (_session) {
    null => TimerPhase.idle,
    _Session(live: null) => TimerPhase.paused,
    _ => TimerPhase.running,
  };

  @override
  List<Subject> get subjects => _subjectsWhere(archived: false);
  @override
  List<Subject> get archivedSubjects => _subjectsWhere(archived: true);
  @override
  Subject? get active => switch (_session) {
    null => null,
    final session => _current(session.subject),
  };
  @override
  Subject? get lastUsed =>
      subjects.where((s) => s.id == _lastSubjectId).firstOrNull;
  @override
  Duration get elapsed {
    final session = _session;
    if (session == null) return Duration.zero;
    final live = session.live;
    return session.accumulated +
        (live == null ? Duration.zero : _since(live.start));
  }

  @override
  Duration get pausedFor => switch (_session?.pausedSince) {
    null => Duration.zero,
    final since => _since(since),
  };

  @override
  bool get startedElsewhere => _session?.live?.elsewhere ?? false;
  @override
  bool get loading => _loading;
  @override
  String? get notice => _notice;

  @override
  void clearNotice() {
    _notice = null;
    notifyListeners();
  }

  Duration _since(DateTime instant) {
    final d = _now().difference(instant);
    return d.isNegative ? Duration.zero : d;
  }

  List<Subject> _subjectsWhere({required bool archived}) => [
    for (final s in auth.account?.subjects ?? const <Subject>[])
      if (s.archived == archived) s,
  ]..sort((a, b) => a.order.compareTo(b.order));

  /// [subject] as the account has it now: it may have been renamed since.
  Subject _current(Subject subject) =>
      auth.account?.subjects.where((s) => s.id == subject.id).firstOrNull ??
      subject;

  String _studyDay(DateTime t) =>
      StudyDay.of(t, resetHour: settings.value.dayResetHour);

  // Today: server log, plus slices it does not include yet, plus the live one.

  Iterable<Slice> get _ended =>
      sync.slices.where((s) => !s.negligible && _studyDay(s.start) == _today);

  Iterable<Slice> get _unreflected => _ended.where((s) => !s.reflected);

  Slice? get _liveToday {
    final live = _session?.live;
    return live != null && _studyDay(live.start) == _today ? live : null;
  }

  /// A log may list the session that was running when it was fetched. Its time
  /// is counted from our own slice, live or ended.
  bool _isRunningEntry(StudySession s) {
    final live = _session?.live;
    // Listed even by a log that does not say anything is running.
    if (live != null &&
        live.isFor(s.subject, s.subjectId) &&
        s.start.difference(live.start).abs() < _sameStart) {
      return true;
    }
    final log = _log;
    final since = log?.activeSince;
    if (log == null || !log.isStudying || since == null) return false;
    if (s.start.difference(since).abs() >= _sameStart) return false;
    return [?live, ..._ended].any(
      (own) =>
          own.isFor(s.subject, s.subjectId) && startsNear(since, own.start),
    );
  }

  @override
  List<SubjectTotal> get todayBySubject {
    final totals = <String, SubjectTotal>{};
    void add(String title, Duration duration, {int? id, int? color}) {
      final key = subjectKey(title);
      final old = totals[key];
      totals[key] = SubjectTotal(
        id: old?.id ?? id,
        title: old?.title ?? title,
        color: old?.color ?? color,
        duration: (old?.duration ?? Duration.zero) + duration,
      );
    }

    for (final entry in _countedTotals().values) {
      add(entry.title, entry.duration, id: entry.id, color: entry.color);
    }
    for (final s in _unreflected) {
      final subject = _current(s.subject);
      add(subject.title, s.studied, id: subject.id, color: subject.color);
    }
    if (_liveToday case final live?) {
      final subject = _current(live.subject);
      add(
        subject.title,
        _since(live.start),
        id: subject.id,
        color: subject.color,
      );
    }
    return totals.values.toList()
      ..sort((a, b) => b.duration.compareTo(a.duration));
  }

  /// Server totals without the still-running entry.
  Map<String, SubjectTotal> _countedTotals() {
    final totals = _serverTotals(_log);
    for (final s in _log?.sessions ?? const <StudySession>[]) {
      final key = subjectKey(s.subject);
      final total = totals[key];
      if (total != null && _isRunningEntry(s)) {
        totals[key] = SubjectTotal(
          id: total.id,
          title: total.title,
          color: total.color,
          duration: total.duration - s.duration,
        );
      }
    }
    return totals;
  }

  /// YPT reports the same time as totals and as sessions; the larger of the two
  /// per subject is used, never their sum.
  static Map<String, SubjectTotal> _serverTotals(DayLog? log) {
    final fromSessions = <String, SubjectTotal>{};
    for (final s in log?.sessions ?? const <StudySession>[]) {
      final key = subjectKey(s.subject);
      final old = fromSessions[key]?.duration ?? Duration.zero;
      fromSessions[key] = SubjectTotal(
        id: s.subjectId,
        title: s.subject,
        color: s.color,
        duration: old + s.duration,
      );
    }
    final result = {
      for (final t in log?.subjects ?? const <SubjectTotal>[])
        subjectKey(t.title): t,
    };
    for (final MapEntry(:key, :value) in fromSessions.entries) {
      final known = result[key];
      if (known == null || known.duration < value.duration) result[key] = value;
    }
    return result;
  }

  @override
  Duration get todayTotal {
    final bySubject = todayBySubject.fold(
      Duration.zero,
      (sum, s) => sum + s.duration,
    );
    // The server total may cover time it does not break down.
    final log = _log;
    if (log == null) return bySubject;
    final broken = _serverTotals(log).values
        .fold(Duration.zero, (sum, s) => sum + s.duration);
    final rest = log.total - broken;
    return rest.isNegative ? bySubject : bySubject + rest;
  }

  @override
  Duration todayFor(Subject subject) =>
      todayBySubject
          .where((t) => subjectKey(t.title) == subjectKey(subject.title))
          .firstOrNull
          ?.duration ??
      Duration.zero;

  @override
  List<StudySession> get todaySessions {
    StudySession session(Slice s, Duration duration) {
      final subject = _current(s.subject);
      return StudySession(
        subject: subject.title,
        subjectId: subject.id,
        color: subject.color,
        start: s.start,
        duration: duration,
      );
    }

    return [
      for (final s in _log?.sessions ?? const <StudySession>[])
        if (!_isRunningEntry(s)) s,
      for (final s in _unreflected) session(s, s.studied),
      if (_liveToday case final live?) session(live, _since(live.start)),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  // Transitions. Each changes state synchronously and takes its place in the
  // server line before returning.

  @override
  Future<void> start(Subject subject) async {
    // No await otherwise: a stop clicked right after must see this start.
    if (!_ready) await _activation;
    if (_userId == null) return;
    final session = _session;
    if (session != null && session.subject.id == subject.id) {
      return session.live == null ? resume() : null;
    }
    final switching = session?.live != null;
    final ended = switching ? _endSlice(_now()) : null;
    final next = _session = _Session(subject);
    _lastSubjectId = subject.id;
    if (!switching) {
      _restartFocus(newCycle: session == null);
      _runPomodoro();
    }
    final started = _startSlice(next);
    await Future.wait([_changed(after: ended?.saved), ?ended?.sent, started]);
  }

  @override
  Future<void> pause() => _pause(_now(), freezePomodoro: true);

  Future<void> _pause(DateTime at, {bool freezePomodoro = false}) async {
    if (phase != TimerPhase.running) return;
    if (freezePomodoro) _freezePomodoro();
    final ended = _endSlice(at);
    await Future.wait([_changed(after: ended.saved), ended.sent]);
  }

  @override
  Future<void> resume() async {
    final session = _session;
    if (session == null || session.live != null) return;
    if (_pomodoroPhase != PomodoroPhase.focus) _restartFocus();
    _runPomodoro();
    final started = _startSlice(session);
    await Future.wait([_changed(), started]);
  }

  @override
  Future<void> stop() async {
    if (_session == null) return;
    final ended = _session!.live == null ? null : _endSlice(_now());
    _session = null;
    _restartFocus(newCycle: true);
    await Future.wait([_changed(after: ended?.saved), ?ended?.sent]);
  }

  @override
  Future<void> toggle() async {
    if (!_ready) await _activation;
    switch (phase) {
      case TimerPhase.running:
        await pause();
      case TimerPhase.paused:
        await resume();
      case TimerPhase.idle:
        final subject = lastUsed;
        if (subject != null) await start(subject);
    }
  }

  /// [toggle] for someone who found no timer running: one that a relaunch has
  /// just brought back is left alone.
  Future<void> run() async {
    if (!_ready) await _activation;
    if (phase != TimerPhase.running) await toggle();
  }

  Future<void> _startSlice(_Session session) {
    final slice = Slice(
      userId: _userId!,
      subject: _current(session.subject),
      start: _now(),
    );
    session
      ..live = slice
      ..pausedSince = null;
    return sync.inOrder(() async {
      if (_disposed || slice.userId != auth.userId) return;
      final caughtUp = await sync.sendBacklog();
      // Sending it may have found the login expired.
      if (_disposed || slice.userId != auth.userId) return;
      try {
        if (caughtUp) {
          sync.startSent();
          await auth.guard(() => api.startStudy(slice.subject));
          slice
            ..serverStarted = true
            ..confirmedAt = _now();
        } else {
          slice.unverified = true;
        }
      } on YptException catch (e) {
        if (e.kind == YptErrorKind.network || e.kind == YptErrorKind.protocol) {
          slice
            ..unverified = true
            ..sentAt = _now()
            ..confirmedAt = _now();
        } else if (e.kind == YptErrorKind.rejected) {
          _notice =
              'YPT refused to start the timer: ${e.message} '
              'Your time is still being recorded here.';
        }
      }
      if (_disposed) return;
      if (sync.contains(slice)) {
        await _guardDisk(sync.save());
      } else {
        await _persist();
      }
      notifyListeners();
    });
  }

  /// Moves the live slice to the queue. The session becomes paused.
  ({Future<void> saved, Future<void> sent}) _endSlice(DateTime at) {
    final session = _session!;
    final slice = session.live!;
    final studied = at.difference(slice.start);
    slice.studied = studied.isNegative ? Duration.zero : studied;
    if (_log?.date == _studyDay(slice.start)) {
      slice.target = _unreflected
          .where((s) => s.isFor(slice.subject.title, slice.subject.id))
          .fold<Duration>(
            _countedFor(_countedTotals(), slice) + slice.studied,
            (sum, s) => sum + s.studied,
          );
    }
    session
      ..accumulated += slice.studied
      ..pausedSince = at
      ..live = null;
    return sync.submit(slice);
  }

  Duration _countedFor(Map<String, SubjectTotal> totals, Slice slice) => totals
      .values
      .where((t) => slice.isFor(t.title, t.id))
      .fold(Duration.zero, (sum, t) => sum + t.duration);

  Future<void> _changed({Future<void>? after}) {
    _generation++;
    _updateTick();
    final written = _persist(after: after);
    notifyListeners();
    return written;
  }

  Future<void> _closeForSignOut() async {
    await _activation;
    await stop();
  }

  // Persistence.

  /// Writes the state as it is now, but only once [after] is on disk, so a
  /// crash never leaves an ended slice in neither file.
  Future<void> _persist({Future<void>? after}) {
    // Until the saved session has been read there is nothing to replace it.
    if (!_ready) return after ?? Future.value();
    final session = _session;
    final json = <String, dynamic>{
      'lastSubjectId': _lastSubjectId,
      'pomodoro': _pomodoro,
      if (session != null && _userId != null)
        'session': {
          'userId': _userId,
          'subject': encodeSubject(session.subject),
          'accumulated': session.accumulated.inMilliseconds,
          if (session.pausedSince case final at?)
            'pausedSince': encodeInstant(at),
          if (session.live case final live?) ...{
            'live': live.toJson(),
            'seenAt': encodeInstant(_now()),
          },
        },
    };
    return _writes = _writes.then(
      (_) => _guardDisk(() async {
        await after;
        await _store.write(json);
      }()),
    );
  }

  Future<void> _guardDisk(Future<void> write) async {
    try {
      await write;
    } catch (_) {
      if (_disposed) return;
      _notice = 'Could not save to disk. Check free space.';
      notifyListeners();
    }
  }

  /// True when what was found no longer applies and must be written again.
  Future<bool> _restore(int userId) async {
    try {
      await sync.load();
    } catch (_) {
      _notice = 'The queue of unsent study time could not be read.';
    }
    Map<String, dynamic>? json;
    try {
      json = await _store.read();
    } catch (_) {
      _notice = 'The saved timer could not be read.';
    }
    if (_disposed || userId != _userId || json == null) return false;
    _lastSubjectId = json['lastSubjectId'] as int?;
    _pomodoro = json['pomodoro'] as bool? ?? false;
    _restartFocus(newCycle: true);
    final saved = json['session'] as Map<String, dynamic>?;
    if (saved == null) return false;

    var live = saved['live'] == null
        ? null
        : Slice.fromJson(saved['live'] as Map<String, dynamic>);
    // Much may have happened to it on YPT's side while we were not running.
    live?.unverified = true;
    // Its start may have gone out without the answer reaching the disk.
    if (live != null && !live.serverStarted) live.sentAt = live.start;
    var accumulated = Duration(milliseconds: saved['accumulated'] as int);
    var pausedSince = decodeInstant(saved['pausedSince']);
    // Quit between queueing the slice and saving the session: it has ended.
    final ended = live == null ? null : sync.find(live.id);
    if (ended != null) {
      accumulated += ended.studied;
      pausedSince = ended.end;
      live = null;
    }

    final seenAt = decodeInstant(saved['seenAt']);
    final lastSeen =
        live != null && seenAt != null && seenAt.isAfter(live.start)
        ? seenAt
        : live?.start;
    if (saved['userId'] != userId) {
      // Another account's running timer: keep its time in the queue.
      if (live != null) {
        live.studied = lastSeen!.difference(live.start);
        try {
          await sync.submit(live).saved;
        } catch (_) {
          return false;
        }
      }
      return true;
    }
    _session =
        _Session(
            decodeSubject(saved['subject'] as Map<String, dynamic>),
            accumulated: accumulated,
          )
          ..live = live
          ..pausedSince = pausedSince;
    if (live != null && _now().difference(lastSeen!) > _abandonedSession) {
      _notice =
          'yptux was closed while the timer was running. '
          'It was paused at the last time it was seen open.';
      _endSlice(lastSeen).sent.ignore();
      return true;
    }
    if (live != null) _runPomodoro();
    return false;
  }

  // Server state.

  void _onAuth() {
    final userId = auth.userId;
    if (userId == _userId) {
      final cached = auth.account?.today;
      if (_log == null && cached != null) _applyLog(cached);
      notifyListeners();
      return;
    }
    if (_userId != null) _deactivate();
    _userId = userId;
    _ready = false;
    if (userId != null) _activation = _activate(userId);
    notifyListeners();
  }

  Future<void> _activate(int userId) async {
    _loading = true;
    var outdated = false;
    try {
      outdated = await _restore(userId);
    } catch (_) {
      // Valid JSON of the wrong shape: carry on without a saved timer.
      _notice = 'The saved timer could not be read.';
    }
    if (_disposed || userId != _userId) return;
    _ready = true;
    if (outdated) await _persist();
    final cached = auth.account?.today;
    if (cached != null) _applyLog(cached);
    _poll?.cancel();
    _poll = Timer.periodic(pollInterval, (_) {
      if (_session?.live != null) _persist();
      _fetch();
    });
    _updateTick();
    notifyListeners();
    // Not awaited: clicks must not wait for the network.
    unawaited(
      _fetch().then((_) async {
        if (_disposed || userId != _userId) return;
        _loading = false;
        notifyListeners();
        await sync.drain();
      }),
    );
  }

  /// The login is gone: stop counting, keeping the time for that account.
  void _deactivate() {
    final ended = _session?.live == null ? null : _endSlice(_now());
    _session = null;
    _log = null;
    _loading = false;
    _poll?.cancel();
    _restartFocus(newCycle: true);
    _changed(after: ended?.saved);
  }

  @override
  Future<void> refresh() async {
    await _activation;
    if (_userId == null) return;
    await Future.wait([auth.refreshAccount(), _fetch()]);
    await sync.drain();
  }

  Future<void> _fetch() async {
    final userId = _userId;
    if (userId == null || _disposed) return;
    _rollOver();
    final fetch = ++_fetches;
    final generation = _generation;
    final operations = sync.operations;
    final quiet = !sync.syncing;
    final date = _today;
    final live = _session?.live;
    final sessionDate = live == null ? date : _studyDay(live.start);
    final DayLog log;
    final DayLog sessionLog;
    try {
      log = await auth.guard(() => api.dayLog(date));
      sessionLog = sessionDate == date
          ? log
          : await auth.guard(() => api.dayLog(sessionDate));
    } on YptException {
      return;
    }
    if (_disposed || userId != _userId || fetch != _fetches) return;
    _applyLog(log);
    // The account usually names the session when the day log does not.
    if (_lacksName(log)) {
      await auth.refreshAccount();
      if (_disposed || userId != _userId || fetch != _fetches) return;
    }
    if (quiet &&
        !sync.syncing &&
        operations == sync.operations &&
        generation == _generation) {
      _reconcile(log, sessionLog, sameDay: sessionDate == date);
    }
  }

  /// A stop's answer. Unlike a fetched log it may carry nothing to show.
  void _applyReply(DayLog log) {
    if (log.total > Duration.zero) _applyLog(log);
  }

  Subject? _subjectNamed(String? title) => title == null
      ? null
      : auth.account?.subjects
            .where((s) => subjectKey(s.title) == subjectKey(title))
            .firstOrNull;

  /// The running session's subject, which day logs often omit.
  String? _activeTitle(DayLog log) {
    if (log.activeSubject case final title?) return title;
    final account = auth.account?.today;
    final since = account?.activeSince;
    final wanted = log.activeSince;
    return since != null &&
            wanted != null &&
            since.difference(wanted).abs() < _sameStart
        ? account!.activeSubject
        : null;
  }

  /// Whether [log] shows a session we would adopt, or did, without a name.
  bool _lacksName(DayLog log) {
    final since = log.activeSince;
    if (!log.isStudying || since == null || _activeTitle(log) != null) {
      return false;
    }
    final live = _session?.live;
    return live == null ? !_endedHere(since, null) : live.subject.id == 0;
  }

  /// A stop's answer names subjects without their colours or ids.
  DayLog _completed(DayLog log) => DayLog(
    date: log.date,
    total: log.total,
    subjects: [
      for (final t in log.subjects)
        SubjectTotal(
          id: t.id ?? _subjectNamed(t.title)?.id,
          title: t.title,
          color: t.color ?? _subjectNamed(t.title)?.color,
          duration: t.duration,
        ),
    ],
    sessions: [
      for (final s in log.sessions)
        StudySession(
          subject: s.subject,
          subjectId: s.subjectId ?? _subjectNamed(s.subject)?.id,
          color: s.color ?? _subjectNamed(s.subject)?.color,
          start: s.start,
          duration: s.duration,
        ),
    ],
    isStudying: log.isStudying,
    activeSince: log.activeSince,
    lastStoppedAt: log.lastStoppedAt,
    activeSubject: log.activeSubject,
  );

  void _applyLog(DayLog log) {
    if (log.date != _today) return;
    _log = _completed(log);
    _markReflected();
    notifyListeners();
  }

  void _markReflected() {
    final log = _log;
    final totals = _countedTotals();
    final sessions = [
      for (final s in log?.sessions ?? const <StudySession>[])
        if (!_isRunningEntry(s)) s,
    ];
    final known = [...sync.slices, ?_session?.live];
    for (final slice in _ended) {
      final target = slice.target;
      final counted =
          log != null &&
          slice.delivered &&
          target != null &&
          _countedFor(totals, slice) >= target - const Duration(seconds: 2);
      slice.reflected =
          counted || sessions.any((s) => records(s, slice, known));
    }
  }

  void _reconcile(DayLog today, DayLog sessionLog, {required bool sameDay}) {
    final live = _session?.live;
    if (live == null) {
      _adopt(today);
      return;
    }
    final since = sessionLog.activeSince ?? today.activeSince;
    final subject = _activeTitle(sessionLog) ?? _activeTitle(today);
    if ((sessionLog.isStudying || today.isStudying) && since != null) {
      final mine =
          startsNear(since, live.start) &&
          !_endedHere(since, subject, closerThan: live.start) &&
          (subject == null ||
              live.isFor(subject) ||
              subjectKey(subject) == subjectKey(_current(live.subject).title));
      if (mine) {
        if (!live.seenInLog) live.confirmedAt = since;
        live
          ..serverStarted = true
          ..seenInLog = true;
        _name(subject);
        _persist();
      } else if (live.serverStarted &&
          since.isAfter(live.confirmedAt!.add(const Duration(seconds: 30)))) {
        _dropSession();
        _adopt(today);
      }
      return;
    }
    // The log lags behind a start, so "not studying" alone proves nothing,
    // and a session YPT never saw cannot have been stopped there.
    if (!live.serverStarted) return;
    final stopped = sessionLog.lastStoppedAt ?? today.lastStoppedAt;
    // Our own previous stop must not pass for one, whatever the server's clock.
    final stoppedSince =
        stopped != null && stopped.isAfter(live.confirmedAt!.add(_clockSkew));
    // After the day rolls over a log's "not studying" is not about us.
    if (stoppedSince || (live.seenInLog && sameDay)) _dropSession();
  }

  /// Names a session adopted before its subject was known.
  void _name(String? title) {
    final session = _session!;
    final subject = _subjectNamed(title);
    if (session.subject.id != 0 || subject == null) return;
    session.subject = session.live!.subject = subject;
    _lastSubjectId = subject.id;
    _changed();
  }

  /// Stopped on another device: YPT already has the time, so send nothing.
  void _dropSession() {
    _session = null;
    _restartFocus(newCycle: true);
    _notice = 'The timer was stopped on another device.';
    _changed();
  }

  void _adopt(DayLog log) {
    final since = log.activeSince;
    if (!log.isStudying || since == null) return;
    final title = _activeTitle(log);
    // The log also lags behind a stop: do not revive what was ended here.
    if (_endedHere(since, title)) return;
    final subject =
        _subjectNamed(title) ??
        Subject(id: 0, title: title ?? 'Study', color: 0xFF9E9E9E);
    _session = _Session(subject)
      ..live = Slice(
        userId: _userId!,
        subject: subject,
        start: since,
        serverStarted: true,
        confirmedAt: since,
        seenInLog: true,
        elsewhere: true,
        unverified: true,
      );
    if (subject.id != 0) _lastSubjectId = subject.id;
    _restartFocus(newCycle: true);
    _runPomodoro();
    _changed();
  }

  /// Whether a running session reported as started at [since] is one of our
  /// queued or delivered slices. A lagging log still reports our own start,
  /// whereas a session begun after we stopped has a later one.
  bool _endedHere(DateTime since, String? title, {DateTime? closerThan}) =>
      sync.slices.any(
        (s) =>
            (title == null || s.isFor(title)) &&
            !since.isBefore(s.start.subtract(const Duration(minutes: 1))) &&
            !since.isAfter((s.confirmedAt ?? s.start).add(_clockSkew)) &&
            (closerThan == null ||
                since.difference(s.start).abs() <
                    since.difference(closerThan).abs()),
      );

  void _onSync() {
    _markReflected();
    notifyListeners();
  }

  // Clock.

  void _updateTick() {
    if (_session == null || _disposed) {
      _tick?.cancel();
      _tick = null;
    } else {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    }
  }

  /// Displays that count seconds refresh themselves, so listeners only hear
  /// when a figure shown to the minute has moved.
  void _onTick() {
    if (_rollOver()) _fetch();
    _advancePomodoro();
    final live = _session?.live;
    // Nothing shown moves while paused.
    if (live == null) return;
    final today = _liveToday == null ? Duration.zero : _since(live.start);
    final figures = (
      elapsed.inMinutes,
      ((_settled ??= todayTotal - today) + today).inMinutes,
    );
    if (figures == _ticked) return;
    _ticked = figures;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    _settled = null;
    super.notifyListeners();
  }

  bool _rollOver() {
    final date = _studyDay(_now());
    if (date == _today) return false;
    _today = date;
    _log = null;
    _markReflected();
    notifyListeners();
    return true;
  }

  Future<void> handleSleep() async {
    if (!settings.value.pauseOnSleep) return;
    if (_pomodoroPhase != PomodoroPhase.focus) {
      // Nobody is there to resume for when the break runs out.
      _restartFocus();
    }
    if (phase != TimerPhase.running) return;
    _slept = true;
    await pause().timeout(_sleepBudget, onTimeout: () {});
  }

  void handleWake() {
    if (_slept) {
      _slept = false;
      _notice = 'Paused while your computer was asleep';
      notifyListeners();
    }
    _rollOver();
    refresh();
  }

  Future<void> handleLock() async {
    if (settings.value.pauseOnLock) await pause();
  }

  // Subjects.

  @override
  Future<void> createSubject(String title, int color) =>
      _editSubjects(() async {
        final created = await auth.guard(() => api.createSubject(title, color));
        await auth.updateSubjects([...?auth.account?.subjects, created]);
      });

  @override
  Future<void> updateSubject(Subject subject) => _editSubjects(
    () => auth.guard(() => api.updateSubject(subject)),
    optimistic: (s) => s.id == subject.id ? subject : s,
  );

  @override
  Future<void> setArchived(Subject subject, {required bool archived}) =>
      _editSubjects(
        () => auth.guard(
          () => api.archiveSubject(subject.id, archived: archived),
        ),
        optimistic: (s) =>
            s.id == subject.id ? s.copyWith(archived: archived) : s,
      );

  @override
  Future<void> reorder(List<Subject> subjects) {
    final order = {for (final (i, s) in subjects.indexed) s.id: i};
    return _editSubjects(
      () => auth.guard(
        () => api.reorderSubjects([for (final s in subjects) s.id]),
      ),
      optimistic: (s) => s.copyWith(order: order[s.id]),
    );
  }

  Future<void> _editSubjects(
    Future<void> Function() call, {
    Subject Function(Subject)? optimistic,
  }) async {
    final before = auth.account?.subjects;
    if (before == null) return;
    if (optimistic != null) {
      await auth.updateSubjects(before.map(optimistic).toList());
    }
    try {
      await call();
    } on YptException catch (e) {
      if (_disposed) return;
      if (optimistic != null) await auth.updateSubjects(before);
      _notice = e.message;
      notifyListeners();
    }
  }

  // Pomodoro. Counts down to a wall-clock deadline, or holds what is left.

  @override
  bool get pomodoroEnabled => _pomodoro;

  @override
  set pomodoroEnabled(bool value) {
    if (value == _pomodoro) return;
    _pomodoro = value;
    _restartFocus(newCycle: true);
    if (phase == TimerPhase.running) _runPomodoro();
    _changed();
  }

  @override
  PomodoroPhase get pomodoroPhase => _pomodoroPhase;
  @override
  int get pomodoroRound => _round;

  @override
  Duration get pomodoroRemaining {
    if (!_pomodoro) return Duration.zero;
    final deadline = _deadline;
    if (deadline == null) return _frozen ?? _length(_pomodoroPhase);
    final left = deadline.difference(_now());
    return left.isNegative ? Duration.zero : left;
  }

  @override
  Future<void> skipPomodoroPhase() async {
    if (!_pomodoro || _session == null) return;
    if (_pomodoroPhase == PomodoroPhase.focus) {
      await _finishFocus(_now());
    } else {
      _restartFocus();
      onPomodoroPhase?.call(PomodoroPhase.focus);
      await resume();
    }
  }

  Duration _length(PomodoroPhase phase) => Duration(
    minutes: switch (phase) {
      PomodoroPhase.focus => settings.value.focusMinutes,
      PomodoroPhase.shortBreak => settings.value.shortBreakMinutes,
      PomodoroPhase.longBreak => settings.value.longBreakMinutes,
    },
  );

  void _restartFocus({bool newCycle = false}) {
    _pomodoroPhase = PomodoroPhase.focus;
    _deadline = null;
    _frozen = null;
    if (newCycle) _round = 0;
  }

  void _runPomodoro() {
    if (!_pomodoro) return;
    _deadline = _now().add(_frozen ?? _length(_pomodoroPhase));
    _frozen = null;
  }

  void _freezePomodoro() {
    if (!_pomodoro || _pomodoroPhase != PomodoroPhase.focus) return;
    _frozen = pomodoroRemaining;
    _deadline = null;
  }

  Future<void> _finishFocus(DateTime at) {
    _round++;
    _pomodoroPhase = _round % settings.value.roundsBeforeLongBreak == 0
        ? PomodoroPhase.longBreak
        : PomodoroPhase.shortBreak;
    _frozen = null;
    _deadline = at.add(_length(_pomodoroPhase));
    onPomodoroPhase?.call(_pomodoroPhase);
    if (phase == TimerPhase.running) return _pause(at);
    notifyListeners();
    return Future.value();
  }

  void _advancePomodoro() {
    final deadline = _deadline;
    if (!_pomodoro || deadline == null || _now().isBefore(deadline)) return;
    if (_pomodoroPhase == PomodoroPhase.focus) {
      // Ends at the deadline however late the tick came.
      _finishFocus(deadline);
    } else {
      final abandoned = _now().difference(deadline) > _abandonedBreak;
      _restartFocus();
      onPomodoroPhase?.call(PomodoroPhase.focus);
      if (abandoned) {
        notifyListeners();
      } else {
        resume();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _tick?.cancel();
    _poll?.cancel();
    sync
      ..removeListener(_onSync)
      ..liveSlice = (() => null)
      ..onDayLog = null;
    auth
      ..removeListener(_onAuth)
      ..beforeSignOut = null;
    super.dispose();
  }
}
