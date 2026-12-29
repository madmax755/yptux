import '../storage/json_store.dart';
import 'controllers.dart';

class SettingsControllerImpl extends SettingsController {
  SettingsControllerImpl({required this._store});

  final JsonStore _store;
  Settings _value = const Settings();

  @override
  Settings get value => _value;

  /// Call before the other controllers: they read the day reset hour.
  Future<void> load() async {
    try {
      final j = await _store.read();
      if (j != null) {
        _value = _decode(j);
        notifyListeners();
      }
    } catch (_) {
      // Keep the defaults.
    }
  }

  @override
  Future<void> update(Settings next) async {
    _value = next;
    notifyListeners();
    await _store.write({
      'theme': next.theme.name,
      'dayResetHour': next.dayResetHour,
      'dailyGoalMinutes': next.dailyGoal.inMinutes,
      'pauseOnSleep': next.pauseOnSleep,
      'pauseOnLock': next.pauseOnLock,
      'notifications': next.notifications,
      'closeToTray': next.closeToTray,
      'focusMinutes': next.focusMinutes,
      'shortBreakMinutes': next.shortBreakMinutes,
      'longBreakMinutes': next.longBreakMinutes,
      'roundsBeforeLongBreak': next.roundsBeforeLongBreak,
    });
  }

  // Hand-edited files must not produce zero-length phases or a bad hour.
  static Settings _decode(Map<String, dynamic> j) {
    const d = Settings();
    int number(String key, int fallback, {int min = 1, int max = 1440}) {
      final v = j[key];
      return v is int && v >= min && v <= max ? v : fallback;
    }

    bool flag(String key, bool fallback) {
      final v = j[key];
      return v is bool ? v : fallback;
    }

    return Settings(
      theme: ThemeChoice.values.asNameMap()[j['theme']] ?? d.theme,
      dayResetHour: number('dayResetHour', d.dayResetHour, min: 0, max: 23),
      dailyGoal: Duration(
        minutes: number('dailyGoalMinutes', d.dailyGoal.inMinutes, min: 0),
      ),
      pauseOnSleep: flag('pauseOnSleep', d.pauseOnSleep),
      pauseOnLock: flag('pauseOnLock', d.pauseOnLock),
      notifications: flag('notifications', d.notifications),
      closeToTray: flag('closeToTray', d.closeToTray),
      focusMinutes: number('focusMinutes', d.focusMinutes),
      shortBreakMinutes: number('shortBreakMinutes', d.shortBreakMinutes),
      longBreakMinutes: number('longBreakMinutes', d.longBreakMinutes),
      roundsBeforeLongBreak: number(
        'roundsBeforeLongBreak',
        d.roundsBeforeLongBreak,
      ),
    );
  }
}
