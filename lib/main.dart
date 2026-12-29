import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import 'data/http_ypt_api.dart';
import 'platform/control_service.dart';
import 'platform/notifier.dart';
import 'platform/omarchy_theme.dart';
import 'platform/platform_services.dart';
import 'platform/secret_store.dart';
import 'platform/session_monitor.dart';
import 'platform/status_file.dart';
import 'platform/tray.dart';
import 'platform/window_controller.dart';
import 'state/auth_controller.dart';
import 'state/controllers.dart';
import 'state/groups_controller.dart';
import 'state/planner_controller.dart';
import 'state/settings_controller.dart';
import 'state/stats_controller.dart';
import 'state/sync_controller.dart';
import 'state/timer_controller.dart';
import 'storage/app_paths.dart';
import 'storage/json_store.dart';
import 'ui/app.dart';
import 'ui/theme/format.dart';

/// Long enough for a stop to reach YPT; the slice is on disk well before.
const _quitBudget = Duration(seconds: 3);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final paths = await AppPaths.resolve();
  JsonStore store(Directory directory, String name) =>
      FileJsonStore(File(p.join(directory.path, name)));

  final tray = StatusNotifierTray();
  final window = WindowControllerImpl(
    stateFile: File(p.join(paths.state.path, 'window.json')),
    trayAvailable: tray.available,
  );

  // Before anything on disk is read: two instances must never share a queue.
  final ready = Completer<_App>();
  _App? running;
  final control = DbusControlService();
  final first = await control.start(
    onCommand: (command) async {
      final app = await ready.future;
      await switch (command) {
        RemoteCommand.toggle => app.startOr(app.timer.toggle),
        RemoteCommand.run => app.startOr(app.timer.run),
        RemoteCommand.stop => app.timer.stop(),
        RemoteCommand.show => window.show(),
        RemoteCommand.mini => app.toggleMini(),
        RemoteCommand.lock => app.timer.handleLock(),
      };
    },
    onStart: (id) async => (await ready.future).startSubject(id),
    status: () => running == null ? {} : controlStatus(running.timer),
  );
  if (!first) exit(0);

  await window.init();
  final desktopTheme = OmarchyTheme.fromEnvironment();
  await desktopTheme.start();
  final settings = SettingsControllerImpl(
    store: store(paths.config, 'settings.json'),
  );
  await settings.load();
  final secrets = await openSecretStore(
    Directory(p.join(paths.data.path, 'secrets')),
  );

  final base = Platform.environment['YPTUX_API_BASE'];
  final api = HttpYptApi(baseUri: base == null ? null : Uri.parse(base));
  final auth = AuthControllerImpl(
    api: api,
    secrets: secrets,
    accountCache: store(paths.data, 'account.json'),
    googleConfig: store(paths.config, 'google.json'),
  );
  final sync = SyncControllerImpl(
    auth: auth,
    api: api,
    store: store(paths.state, 'queue.json'),
    settings: settings,
  );
  final timer = TimerControllerImpl(
    auth: auth,
    sync: sync,
    api: api,
    sessionStore: store(paths.state, 'session.json'),
    settings: settings,
  );

  final app = _App(
    auth: auth,
    sync: sync,
    timer: timer,
    settings: settings,
    window: window,
    tray: tray,
  );
  running = app;
  await app.start();
  ready.complete(app);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<TimerController>.value(value: timer),
        ChangeNotifierProvider<SyncController>.value(value: sync),
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<WindowController>.value(value: window),
        ChangeNotifierProvider<StatsController>(
          create: (_) => StatsControllerImpl(
            auth: auth,
            api: api,
            timer: timer,
            settings: settings,
          ),
        ),
        ChangeNotifierProvider<GroupsController>(
          create: (_) => GroupsControllerImpl(
            auth: auth,
            api: api,
            store: store(paths.state, 'groups.json'),
          ),
        ),
        ChangeNotifierProvider<PlannerController>(
          create: (_) =>
              PlannerControllerImpl(auth: auth, api: api, settings: settings),
        ),
      ],
      child: YptuxApp(
        secretBackendLabel: switch (secrets.backend) {
          SecretBackend.keyring => 'System keyring',
          SecretBackend.file => 'Private file, readable only by you',
        },
        onQuit: app.quit,
        desktopTheme: desktopTheme,
      ),
    ),
  );
  unawaited(auth.restore());
}

/// Connects the timer to the desktop: tray, notifications, sleep, closing.
class _App {
  _App({
    required this.auth,
    required this.sync,
    required this.timer,
    required this.settings,
    required this.window,
    required this.tray,
  });

  final AuthControllerImpl auth;
  final SyncControllerImpl sync;
  final TimerControllerImpl timer;
  final SettingsControllerImpl settings;
  final WindowControllerImpl window;
  final StatusNotifierTray tray;
  final _notifier = DesktopNotifier();
  late final _status = StatusFile.fromEnvironment(
    () => desktopStatus(
      auth: auth,
      timer: timer,
      sync: sync,
      settings: settings,
      now: DateTime.now(),
    ),
  );
  bool _quitting = false;

  Future<void> start() async {
    timer
      ..onPomodoroPhase = _announce
      ..addListener(_updateTray);
    if (_status case final status?) {
      for (final source in [auth, sync, timer, settings]) {
        source.addListener(status.changed);
      }
    }
    window.onCloseRequested = () {
      final toTray = settings.value.closeToTray && window.trayAvailable;
      unawaited(toTray ? window.hide() : quit());
    };
    await tray.start(
      (command) => unawaited(switch (command) {
        TrayCommand.showWindow => window.show(),
        TrayCommand.toggle => timer.toggle(),
        TrayCommand.stop => timer.stop(),
        TrayCommand.mini => toggleMini(),
        TrayCommand.quit => quit(),
      }),
    );
    _updateTray();
    await DbusSessionMonitor().start(
      onSleep: timer.handleSleep,
      onWake: timer.handleWake,
      onLock: () => unawaited(timer.handleLock()),
    );
    // Logging out or shutting down.
    ProcessSignal.sigterm.watch().listen((_) => quit());
  }

  /// Runs a remote start once a saved login is back. With no login or nothing
  /// to start yet, the window is where the user can go on.
  Future<void> startOr(Future<void> Function() action) async {
    final restored = Completer<void>();
    void check() {
      if (auth.phase != AuthPhase.restoring && !restored.isCompleted) {
        restored.complete();
      }
    }

    auth.addListener(check);
    check();
    await restored.future;
    auth.removeListener(check);
    if (auth.phase == AuthPhase.signedIn) await action();
    if (timer.phase == TimerPhase.idle) await window.show();
  }

  /// Starts or switches to a subject; the running one keeps running.
  Future<void> startSubject(int id) => startOr(() async {
    final subject = timer.subjects.where((s) => s.id == id).firstOrNull;
    if (subject != null) await timer.start(subject);
  });

  Future<void> toggleMini() async {
    await window.setMini(!window.mini);
    await window.show();
  }

  /// Quitting ends the session; closing to the tray keeps it going.
  Future<void> quit() async {
    if (_quitting) return;
    _quitting = true;
    // Gone at once, even if telling YPT takes a moment.
    await window.hide();
    await timer.stop().timeout(_quitBudget, onTimeout: () {});
    _status?.close();
    await window.quit();
  }

  void _updateTray() {
    final subject = timer.active?.title;
    unawaited(
      tray.update(
        TrayState(
          title: subject == null
              ? 'Today ${formatShort(timer.todayTotal)}'
              : '$subject ${formatShort(timer.elapsed)}',
          running: timer.phase == TimerPhase.running,
          paused: timer.phase == TimerPhase.paused,
        ),
      ),
    );
  }

  void _announce(PomodoroPhase next) {
    if (!settings.value.notifications) return;
    final s = settings.value;
    final (title, body) = switch (next) {
      PomodoroPhase.focus => (
        'Back to it',
        'Focus for ${s.focusMinutes} minutes.',
      ),
      PomodoroPhase.shortBreak => (
        'Take a break',
        '${s.shortBreakMinutes} minutes. The timer is paused.',
      ),
      PomodoroPhase.longBreak => (
        'Take a long break',
        '${s.longBreakMinutes} minutes. The timer is paused.',
      ),
    };
    unawaited(_notifier.show(title, body));
  }
}
