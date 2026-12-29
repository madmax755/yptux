import 'dart:async';

import '../data/models.dart';
import '../data/ypt_api.dart';
import '../storage/json_store.dart';
import 'auth_controller.dart';
import 'controllers.dart';

class GroupsControllerImpl extends GroupsController {
  GroupsControllerImpl({
    required this.auth,
    required this.api,
    required this._store,
  }) {
    auth.addListener(_onAuth);
    _userId = auth.userId;
  }

  static const pollInterval = Duration(seconds: 30);

  final AuthControllerImpl auth;
  final YptApi api;
  final JsonStore _store;

  int? _userId;
  bool _loading = false;
  String? _error;
  List<StudyGroup> _groups = const [];
  StudyGroup? _selected;
  List<GroupMember> _members = const [];
  RankPeriod? _period;
  List<GroupMember> _ranking = const [];
  Timer? _poll;
  int _request = 0;
  bool _disposed = false;

  @override
  bool get loading => _loading;
  @override
  String? get error => _error;
  @override
  List<StudyGroup> get groups => _groups;
  @override
  StudyGroup? get selected => _selected;
  @override
  List<GroupMember> get members => _members;
  @override
  RankPeriod? get rankingPeriod => _period;
  @override
  List<GroupMember> get ranking => _ranking;

  @override
  Future<void> load() async {
    final userId = _userId;
    if (userId == null) return;
    _loading = true;
    notifyListeners();
    try {
      final groups = await auth.guard(api.groups);
      final wanted = _selected?.id ?? await _savedSelection();
      if (_disposed || userId != _userId) return;
      _groups = groups;
      _selected =
          groups.where((g) => g.id == wanted).firstOrNull ?? groups.firstOrNull;
      _error = null;
    } on YptException catch (e) {
      if (_disposed || userId != _userId) return;
      _error = e.message;
    }
    _loading = false;
    notifyListeners();
    await _fetch();
  }

  @override
  Future<void> select(StudyGroup group) async {
    if (group.id == _selected?.id) return;
    _selected = group;
    _members = const [];
    _ranking = const [];
    _error = null;
    notifyListeners();
    try {
      await _store.write({'selected': group.id});
    } catch (_) {
      // Only the remembered choice is lost.
    }
    await _fetch();
  }

  @override
  Future<void> showRanking(RankPeriod? period) async {
    _period = period;
    _ranking = const [];
    notifyListeners();
    await _fetch();
  }

  @override
  void setVisible(bool visible) {
    if (!visible) {
      _poll?.cancel();
      _poll = null;
    } else if (_poll == null) {
      _poll = Timer.periodic(pollInterval, (_) => _fetch());
      _fetch();
    }
  }

  /// Refreshes whichever list is showing, keeping the old one on failure.
  Future<void> _fetch() async {
    final group = _selected;
    final profile = auth.profile;
    if (group == null || profile == null) return;
    final request = ++_request;
    final period = _period;
    try {
      final result = await auth.guard(
        () => period == null
            ? api.groupMembers(group.id, countryId: profile.countryId)
            : api.groupRanking(
                group.id,
                period: period,
                countryId: profile.countryId,
              ),
      );
      if (_disposed || request != _request) return;
      if (period == null) {
        _members = [...result]
          ..sort((a, b) {
            if (a.isStudying != b.isStudying) return a.isStudying ? -1 : 1;
            return b.studied.compareTo(a.studied);
          });
      } else {
        _ranking = result;
      }
      _error = null;
    } on YptException catch (e) {
      if (_disposed || request != _request) return;
      _error = e.message;
    }
    notifyListeners();
  }

  Future<int?> _savedSelection() async {
    try {
      return (await _store.read())?['selected'] as int?;
    } catch (_) {
      return null;
    }
  }

  void _onAuth() {
    if (auth.userId == _userId) return;
    _userId = auth.userId;
    _request++;
    _loading = false;
    _error = null;
    _groups = const [];
    _selected = null;
    _members = const [];
    _ranking = const [];
    _period = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    auth.removeListener(_onAuth);
    super.dispose();
  }
}
