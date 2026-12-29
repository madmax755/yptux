/// Contracts for desktop integration. Everything here degrades gracefully: a
/// missing D-Bus service disables a feature, it never crashes or blocks launch.
library;

abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

abstract interface class Notifier {
  Future<void> show(String title, String body);
  Future<void> close();
}

/// Reports sleep and lock. For sleep a logind delay inhibitor is held, so the
/// [onSleep] future is awaited (max ~4 s) before the machine suspends.
abstract interface class SessionMonitor {
  Future<void> start({
    required Future<void> Function() onSleep,
    required void Function() onWake,
    required void Function() onLock,
  });
  Future<void> close();
}

/// [lock] comes from desktops whose lock screen reports to nobody else.
/// [run] is [toggle] that never pauses.
enum RemoteCommand { toggle, run, stop, show, mini, lock }

class TrayState {
  const TrayState({
    required this.title,
    required this.running,
    required this.paused,
  });

  /// Tooltip/menu header, e.g. "Maths 01:12".
  final String title;
  final bool running;
  final bool paused;
}

abstract interface class Tray {
  /// False when no StatusNotifierWatcher/host is on the bus (stock GNOME).
  Future<bool> start(void Function(TrayCommand command) onCommand);
  Future<void> update(TrayState state);
  Future<void> close();
}

enum TrayCommand { showWindow, toggle, stop, mini, quit }

/// Owns the well-known bus name `io.github.yptux.App`; gives single-instance
/// behaviour and the `yptuxctl` command for global shortcuts and status bars.
abstract interface class ControlService {
  /// False when another instance already owns the name (it was asked to show
  /// itself, and this process should exit). True also when there is no bus.
  Future<bool> start({
    required Future<void> Function(RemoteCommand command) onCommand,
    required Future<void> Function(int subjectId) onStart,
    required Map<String, Object> Function() status,
  });
  Future<void> close();
}
