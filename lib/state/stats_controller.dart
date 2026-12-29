import '../core/study_day.dart';
import '../data/models.dart';
import '../data/ypt_api.dart';
import 'auth_controller.dart';
import 'controllers.dart';

class StatsControllerImpl extends StatsController {
  StatsControllerImpl({
    required this.auth,
    required this.api,
    required this.timer,
    required this.settings,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    auth.addListener(_onAuth);
    timer.addListener(notifyListeners);
    _userId = auth.userId;
  }

  static const _days = 26 * 7;

  final AuthControllerImpl auth;
  final YptApi api;

  /// Today comes from here: it knows of time YPT does not have yet.
  final TimerController timer;
  final SettingsController settings;
  final DateTime Function() _now;

  int? _userId;
  bool _loading = false;
  String? _error;
  DateTime? _selected;
  DayLog? _day;
  List<DayTotal> _history = const [];
  int? _categoryRank;
  RankPeriod _period = RankPeriod.day;
  List<RankEntry> _ranking = const [];
  int _loads = 0;
  int _dayRequests = 0;
  int _rankRequests = 0;
  bool _disposed = false;

  DateTime get _today =>
      StudyDay.dateOf(_now(), resetHour: settings.value.dayResetHour);

  @override
  bool get loading => _loading;
  @override
  String? get error => _error;
  @override
  DateTime get selectedDay => _selected ?? _today;
  @override
  DayLog? get day {
    final date = StudyDay.format(selectedDay);
    if (_userId == null || date != StudyDay.format(_today)) return _day;
    return DayLog(
      date: date,
      total: timer.todayTotal,
      subjects: timer.todayBySubject,
      sessions: timer.todaySessions,
    );
  }

  @override
  List<DayTotal> get history {
    final today = StudyDay.format(_today);
    return [
      for (final d in _history)
        d.date == today ? DayTotal(today, timer.todayTotal) : d,
    ];
  }

  @override
  int? get categoryRank => _categoryRank;
  @override
  RankPeriod get rankPeriod => _period;
  @override
  List<RankEntry> get ranking => _ranking;

  @override
  int get streak {
    final days = history;
    var count = 0;
    for (var i = days.length - 1; i >= 0; i--) {
      if (days[i].total > Duration.zero) {
        count++;
      } else if (i != days.length - 1) {
        break;
      }
    }
    return count;
  }

  @override
  Future<void> load() async {
    final userId = auth.userId;
    final profile = auth.profile;
    if (userId == null || profile == null) return;
    final load = ++_loads;
    _loading = true;
    _error = null;
    notifyListeners();

    final today = _today;
    final dates = [
      for (var i = _days - 1; i >= 0; i--)
        StudyDay.format(DateTime(today.year, today.month, today.day - i)),
    ];
    await Future.wait([
      _attempt(() async {
        final logs = await auth.guard(
          () => api.range(userId: userId, from: dates.first, to: dates.last),
        );
        if (load != _loads) return;
        final totals = {for (final log in logs) log.date: log.total};
        _history = [
          for (final date in dates)
            DayTotal(date, totals[date] ?? Duration.zero),
        ];
      }),
      _loadDay(),
      _attempt(() async {
        final rank = await auth.guard(
          () => api.myCategoryRank(
            categoryId: profile.categoryId,
            countryId: profile.countryId,
          ),
        );
        if (load == _loads) _categoryRank = rank;
      }),
      _loadRanking(),
    ]);
    if (_disposed || load != _loads) return;
    _loading = false;
    notifyListeners();
  }

  @override
  Future<void> selectDay(DateTime day) async {
    _selected = DateTime(day.year, day.month, day.day);
    _day = null;
    _error = null;
    notifyListeners();
    await _loadDay();
  }

  @override
  Future<void> selectRankPeriod(RankPeriod period) async {
    _period = period;
    _ranking = const [];
    _error = null;
    notifyListeners();
    await _loadRanking();
  }

  Future<void> _loadDay() {
    final request = ++_dayRequests;
    final date = StudyDay.format(selectedDay);
    return _attempt(() async {
      final log = await auth.guard(() => api.dayLog(date));
      if (request == _dayRequests) _day = log;
    }, current: () => request == _dayRequests);
  }

  Future<void> _loadRanking() {
    final profile = auth.profile;
    if (profile == null) return Future.value();
    final request = ++_rankRequests;
    return _attempt(() async {
      final entries = await auth.guard(
        () => api.categoryRanking(
          categoryId: profile.categoryId,
          countryId: profile.countryId,
          period: _period,
        ),
      );
      if (request == _rankRequests) _ranking = entries;
    }, current: () => request == _rankRequests);
  }

  Future<void> _attempt(
    Future<void> Function() work, {
    bool Function()? current,
  }) async {
    final userId = _userId;
    try {
      await work();
    } on YptException catch (e) {
      if (userId == _userId && (current?.call() ?? true)) _error = e.message;
    }
    if (!_disposed) notifyListeners();
  }

  void _onAuth() {
    if (auth.userId == _userId) return;
    _userId = auth.userId;
    _loads++;
    _dayRequests++;
    _rankRequests++;
    _loading = false;
    _error = null;
    _selected = null;
    _day = null;
    _history = const [];
    _categoryRank = null;
    _ranking = const [];
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    auth.removeListener(_onAuth);
    timer.removeListener(notifyListeners);
    super.dispose();
  }
}
