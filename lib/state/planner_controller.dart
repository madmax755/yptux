import '../core/study_day.dart';
import '../data/models.dart';
import '../data/ypt_api.dart';
import 'auth_controller.dart';
import 'controllers.dart';

class PlannerControllerImpl extends PlannerController {
  PlannerControllerImpl({
    required this.auth,
    required this.api,
    required this.settings,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    auth.addListener(_onAuth);
    _userId = auth.userId;
  }

  final AuthControllerImpl auth;
  final YptApi api;
  final SettingsController settings;
  final DateTime Function() _now;

  int? _userId;
  bool _loading = false;
  String? _error;
  List<DDay> _dDays = const [];
  DateTime? _selected;
  List<Todo> _todos = const [];
  int _todoRequest = 0;
  Future<void> _writes = Future.value();

  /// Latest toggle per to-do, so an older failure cannot undo a newer choice.
  final _toggles = <int, int>{};
  bool _disposed = false;

  int get _resetHour => settings.value.dayResetHour;

  @override
  bool get loading => _loading;
  @override
  String? get error => _error;
  @override
  List<DDay> get dDays => _dDays;
  @override
  DateTime get selectedDay =>
      _selected ?? StudyDay.dateOf(_now(), resetHour: _resetHour);
  @override
  List<Todo> get todos => _todos;

  @override
  Future<void> load() async {
    if (_userId == null) return;
    _loading = true;
    _error = null;
    notifyListeners();
    await Future.wait([_loadDDays(), _loadTodos()]);
    if (_disposed) return;
    _loading = false;
    notifyListeners();
  }

  @override
  Future<void> selectDay(DateTime day) async {
    _selected = DateTime(day.year, day.month, day.day);
    _todos = const [];
    _error = null;
    notifyListeners();
    await _loadTodos();
  }

  @override
  Future<void> addDDay(String title, DateTime date, int color) =>
      _change(() => api.createDDay(title, date, color), then: _loadDDays);

  @override
  Future<void> removeDDay(DDay dDay) {
    _dDays = [
      for (final d in _dDays)
        if (d.id != dDay.id) d,
    ];
    return _change(() => api.deleteDDay(dDay.id), onFailure: _loadDDays);
  }

  @override
  Future<void> addTodo(String title) {
    final date = StudyDay.format(selectedDay);
    return _change(
      () => api.createTodo(title, date: date, resetHour: _resetHour),
      then: _loadTodos,
    );
  }

  @override
  Future<void> toggleTodo(Todo todo) {
    final current = _todos.where((t) => t.id == todo.id).firstOrNull;
    if (current == null) return Future.value();
    final done = !current.done;
    final version = _toggles[todo.id] = (_toggles[todo.id] ?? 0) + 1;
    _setDone(todo.id, done);
    return _change(
      () => api.setTodoDone(current, done: done),
      onFailure: () async {
        if (_toggles[todo.id] == version) _setDone(todo.id, current.done);
      },
    );
  }

  @override
  Future<void> removeTodo(Todo todo) {
    _todos = [
      for (final t in _todos)
        if (t.id != todo.id) t,
    ];
    return _change(() => api.deleteTodo(todo), onFailure: _loadTodos);
  }

  void _setDone(int id, bool done) {
    _todos = [
      for (final t in _todos)
        t.id == id
            ? Todo(
                id: t.id,
                title: t.title,
                date: t.date,
                done: done,
                subjectId: t.subjectId,
                raw: t.raw,
              )
            : t,
    ];
    notifyListeners();
  }

  /// Shows the change already made locally, then sends writes one at a time.
  Future<void> _change(
    Future<void> Function() write, {
    Future<void> Function()? then,
    Future<void> Function()? onFailure,
  }) {
    final userId = _userId;
    _error = null;
    notifyListeners();
    return _writes = _writes.then((_) async {
      if (_disposed || userId == null || userId != _userId) return;
      try {
        await auth.guard(write);
        await then?.call();
      } on YptException catch (e) {
        if (_disposed || userId != _userId) return;
        await onFailure?.call();
        _error = e.message;
      }
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> _loadDDays() async {
    final userId = _userId;
    try {
      final result = await auth.guard(api.dDays);
      if (_disposed || userId != _userId) return;
      _dDays = result;
    } on YptException catch (e) {
      if (_disposed || userId != _userId) return;
      _error = e.message;
    }
    notifyListeners();
  }

  Future<void> _loadTodos() async {
    final request = ++_todoRequest;
    final date = StudyDay.format(selectedDay);
    try {
      final result = await auth.guard(
        () => api.todos(date, resetHour: _resetHour),
      );
      if (_disposed || request != _todoRequest) return;
      _todos = result;
    } on YptException catch (e) {
      if (_disposed || request != _todoRequest) return;
      _error = e.message;
    }
    notifyListeners();
  }

  void _onAuth() {
    if (auth.userId == _userId) return;
    _userId = auth.userId;
    _todoRequest++;
    _loading = false;
    _error = null;
    _dDays = const [];
    _todos = const [];
    _selected = null;
    _toggles.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    auth.removeListener(_onAuth);
    super.dispose();
  }
}
