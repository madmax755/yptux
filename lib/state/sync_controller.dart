import 'dart:async';

import '../core/study_day.dart';
import '../data/models.dart';
import '../data/ypt_api.dart';
import '../storage/json_store.dart';
import 'auth_controller.dart';
import 'controllers.dart';
import 'slice.dart';

/// Owns the on-disk queue of unsent slices and the single line in which every
/// start and stop reaches the server.
class SyncControllerImpl extends SyncController {
  SyncControllerImpl({
    required this.auth,
    required this.api,
    required this._store,
    required this.settings,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    auth.online.addListener(_onReachability);
    auth.addListener(notifyListeners);
  }

  static const _firstRetry = Duration(seconds: 15);
  static const _lastRetry = Duration(minutes: 5);
  static const _keepDelivered = Duration(days: 3);

  /// The longest the day log is expected to trail a request.
  static const _logLag = Duration(minutes: 1);

  final AuthControllerImpl auth;
  final YptApi api;
  final SettingsController settings;
  final JsonStore _store;
  final DateTime Function() _now;

  /// The slice being timed right now, supplied by the timer.
  Slice? Function() liveSlice = () => null;

  /// Receives the day log some stop calls answer with.
  void Function(DayLog log)? onDayLog;

  final _slices = <String, Slice>{};

  /// Submitted but never attempted: these need no day-log check.
  final _fresh = <String>{};

  /// Already waiting in line.
  final _lined = <String>{};

  /// Entries this version cannot read, written back untouched.
  final _unreadable = <Object?>[];

  Future<void>? _loading;
  Future<void> _line = Future.value();
  Future<void>? _draining;
  Timer? _retry;
  Duration _retryDelay = _firstRetry;
  int _active = 0;
  int _operations = 0;
  bool _disposed = false;

  @override
  bool get online => auth.online.value;
  @override
  int get pending => _queued.length;
  @override
  int get stuck => _queued.where((s) => s.stuck).length;
  @override
  Duration get stuckTotal => _queued
      .where((s) => s.stuck)
      .fold(Duration.zero, (sum, s) => sum + s.studied);
  @override
  bool get syncing => _active > 0;

  /// Unchanged and [syncing] false means no request overlapped.
  int get operations => _operations;

  /// Every remembered slice of the signed-in account.
  List<Slice> get slices => [
    for (final s in _slices.values)
      if (s.userId == auth.userId) s,
  ];

  List<Slice> get _queued => [
    for (final s in slices)
      if (!s.delivered && !s.negligible) s,
  ];

  bool contains(Slice slice) => _slices.containsKey(slice.id);

  /// A remembered slice of any account.
  Slice? find(String id) => _slices[id];

  /// Fails, and can be called again, while the queue file cannot be read:
  /// carrying on as if it were empty would overwrite it.
  Future<void> load() => _loading ??= _load().onError((Object e, StackTrace s) {
    _loading = null;
    Error.throwWithStackTrace(e, s);
  });

  Future<void> _load() async {
    final json = await _store.read();
    final stored = json?['slices'] ?? const [];
    // Whatever is not understood is written back, never dropped.
    for (final item in stored is List ? stored : [stored]) {
      try {
        final slice = Slice.fromJson(item as Map<String, dynamic>);
        _slices.putIfAbsent(slice.id, () => slice);
      } catch (_) {
        _unreadable.add(item);
      }
    }
    if (!_disposed) notifyListeners();
  }

  /// Runs [operation] after everything submitted before it.
  Future<T> inOrder<T>(Future<T> Function() operation) {
    _operations++;
    _active++;
    final result = _line.then((_) => operation());
    _line = result.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      _active--;
      if (!_disposed) notifyListeners();
    });
    return result;
  }

  /// Queues a finished slice. Its place in line is taken before this returns;
  /// [saved] completes once it is on disk, [sent] after the first attempt.
  ({Future<void> saved, Future<void> sent}) submit(Slice slice) {
    _slices[slice.id] = slice;
    _fresh.add(slice.id);
    final saved = save()..ignore();
    final sent = _attempt(slice, after: saved);
    notifyListeners();
    return (saved: saved, sent: sent);
  }

  Future<void> save() async {
    await load();
    final horizon = _now().subtract(_keepDelivered);
    _slices.removeWhere((_, s) => s.delivered && s.start.isBefore(horizon));
    await _store.write({
      'slices': [for (final s in _slices.values) s.toJson(), ..._unreadable],
    });
  }

  @override
  Future<void> syncNow() => _drain(includeStuck: true);

  Future<void> drain() => _drain(includeStuck: false);

  @override
  Future<void> discardStuck() async {
    for (final slice in slices.where((s) => s.stuck)) {
      _slices.remove(slice.id);
    }
    notifyListeners();
    try {
      await save();
    } catch (_) {
      // Gone for this run; the next successful save drops them for good.
    }
  }

  Future<void> _drain({required bool includeStuck}) async {
    // A running pass may have skipped the stuck ones.
    if (includeStuck) await _draining;
    return _draining ??= () async {
      _retry?.cancel();
      _retry = null;
      try {
        await load();
        final queue =
            slices
                .where((s) => !s.delivered && (includeStuck || !s.stuck))
                .toList()
              ..sort((a, b) => a.start.compareTo(b.start));
        for (final slice in queue) {
          if (_disposed || auth.userId != slice.userId) break;
          await _attempt(slice);
          // The rest would fail the same way.
          if (!online) break;
        }
      } catch (_) {
        // The queue could not be read; the next pass tries again.
      } finally {
        _draining = null;
        _scheduleRetry();
      }
    }();
  }

  /// Retries what failed earlier, and is false if that failed again.
  /// A start must not overtake a stop, or YPT keeps timing the stopped session
  /// until then. Call from inside [inOrder].
  Future<bool> sendBacklog() async {
    try {
      await load();
    } catch (_) {
      return true;
    }
    // Untried ones were finished after this turn was taken.
    final backlog =
        slices
            .where((s) => !s.delivered && !s.stuck && !_fresh.contains(s.id))
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    for (final slice in backlog) {
      if (!await _deliver(slice)) return false;
    }
    return true;
  }

  /// A start was just sent, which makes YPT record what it was still timing,
  /// perhaps a session whose own start or stop went unanswered.
  void startSent() {
    for (final slice in _slices.values) {
      if (!slice.delivered && slice.sentAt != null) slice.sentAt = _now();
    }
  }

  Future<void> _attempt(Slice slice, {Future<void>? after}) {
    if (!_lined.add(slice.id)) return Future.value();
    return inOrder(() async {
      try {
        try {
          await after;
        } catch (_) {
          // A full disk must not also keep the time from reaching YPT.
        }
        await _deliver(slice);
      } finally {
        _lined.remove(slice.id);
      }
    });
  }

  /// False if a request for [slice] failed.
  Future<bool> _deliver(Slice slice) async {
    // Waiting for its account's next sign-in, it is no longer fresh.
    if (slice.userId != auth.userId) _fresh.remove(slice.id);
    if (_disposed ||
        slice.userId != auth.userId ||
        slice.delivered ||
        !contains(slice)) {
      return true;
    }
    var ok = true;
    final replay = !_fresh.remove(slice.id) || slice.unverified;
    try {
      if (replay) {
        await _replay(slice);
      } else if (slice.negligible && !slice.serverStarted) {
        _slices.remove(slice.id);
      } else {
        await _send(slice, stop: slice.serverStarted);
      }
      _retryDelay = _firstRetry;
    } on YptException catch (e) {
      ok = false;
      if (e.kind == YptErrorKind.rejected || e.kind == YptErrorKind.protocol) {
        slice.rejections++;
      }
    }
    if (_disposed) return ok;
    notifyListeners();
    try {
      await save();
    } catch (_) {
      // Still queued in memory; the day-log check covers a repeat.
    }
    if (_draining == null) _scheduleRetry();
    return ok;
  }

  /// An earlier attempt may have arrived, and the server's running session may
  /// no longer be this one.
  Future<void> _replay(Slice slice) async {
    final resetHour = settings.value.dayResetHour;
    final date = StudyDay.of(slice.start, resetHour: resetHour);
    final today = StudyDay.of(_now(), resetHour: resetHour);
    final log = await auth.guard(() => api.dayLog(date));
    final current = date == today
        ? log
        : await auth.guard(() => api.dayLog(today));

    final live = liveSlice();
    // While a newer start is unanswered the log may still show what it ended.
    if (live != null && !live.serverStarted && _mayStillArrive(live)) return;
    final since = current.activeSince ?? log.activeSince;
    final studying = current.isStudying || log.isStudying;
    final activeSubject = current.activeSubject ?? log.activeSubject;
    final others = [..._slices.values, ?live];
    // A live session YPT acknowledged replaced whatever ran before it. Else
    // the running session is that of the slice starting closest to it.
    final stillRunning =
        !(live?.serverStarted ?? false) &&
        studying &&
        since != null &&
        startsNear(since, slice.start) &&
        (activeSubject == null || slice.isFor(activeSubject)) &&
        !others.any(
          (o) =>
              o.id != slice.id &&
              (activeSubject == null || o.isFor(activeSubject)) &&
              since.difference(o.start).abs() <
                  since.difference(slice.start).abs(),
        );

    if (!stillRunning && log.sessions.any((s) => records(s, slice, others))) {
      slice.delivered = true;
      return;
    }
    if (!stillRunning) {
      // Kept even when negligible: the running session may yet show up, and
      // must then be known as ours.
      if (_mayStillArrive(slice)) return;
      // Acknowledged and not replaced, it still needs its stop.
      if (slice.negligible && (!slice.serverStarted || live != null)) {
        _slices.remove(slice.id);
        return;
      }
    }
    // A stop ends whatever YPT is timing, so it is only safe when that is
    // this slice or nothing at all.
    await _send(
      slice,
      stop: stillRunning || (slice.serverStarted && live == null && !studying),
    );
  }

  /// A request the log does not show yet; posting again would count twice.
  bool _mayStillArrive(Slice slice) {
    final sent = slice.sentAt;
    return sent != null && _now().difference(sent).abs() < _logLag;
  }

  Future<void> _send(Slice slice, {required bool stop}) async {
    DayLog? log;
    try {
      if (stop) {
        log = await auth.guard(
          () => api.stopStudy(
            subject: slice.subject,
            start: slice.start,
            studied: slice.studied,
          ),
        );
      } else {
        await auth.guard(
          () => api.recordSession(
            subject: slice.subject,
            start: slice.start,
            studied: slice.studied,
          ),
        );
      }
    } on YptException catch (e) {
      final refusedStop = stop && e.kind == YptErrorKind.rejected;
      // Either way, the log may not yet show what YPT is really doing.
      if (e.isNetwork || refusedStop) slice.sentAt = _now();
      // Refused long after: YPT is not timing it, so record it instead.
      if (refusedStop && _now().difference(slice.end) >= _logLag) {
        slice.serverStarted = false;
      }
      rethrow;
    }
    slice.delivered = true;
    if (log != null && !_disposed) onDayLog?.call(log);
  }

  void _scheduleRetry() {
    if (_disposed || _retry != null) return;
    final waiting = slices.any((s) => !s.delivered && !s.stuck);
    if (!waiting) return;
    _retry = Timer(_retryDelay, () {
      _retry = null;
      drain();
    });
    final next = _retryDelay * 2;
    _retryDelay = next > _lastRetry ? _lastRetry : next;
  }

  void _onReachability() {
    notifyListeners();
    if (online && slices.any((s) => !s.delivered && !_lined.contains(s.id))) {
      _retryDelay = _firstRetry;
      // Not from inside the call that reported it.
      scheduleMicrotask(drain);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    auth.online.removeListener(_onReachability);
    auth.removeListener(notifyListeners);
    super.dispose();
  }
}
