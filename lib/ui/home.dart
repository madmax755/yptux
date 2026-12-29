import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/controllers.dart';
import 'login/login_page.dart';
import 'mini/mini_player.dart';
import 'settings/shortcuts_dialog.dart';
import 'shell/pages.dart';
import 'shell/shell.dart';
import 'widgets/common.dart';

/// Chooses between login, mini player and the full window, and owns the
/// keyboard shortcuts and the current page.
class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.secretBackendLabel,
    required this.onQuit,
  });

  final String secretBackendLabel;
  final VoidCallback onQuit;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  AppPage _page = AppPage.timer;
  late final TimerController _timer;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _timer = context.read<TimerController>()..addListener(_showNotice);
    _showNotice();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _timer.removeListener(_showNotice);
    super.dispose();
  }

  void _showNotice() {
    if (_timer.notice == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notice = mounted ? _timer.notice : null;
      if (notice == null) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(notice)));
      _timer.clearNotice();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _go(AppPage page) {
    setState(() => _page = page);
    final window = context.read<WindowController>();
    if (window.mini) unawaited(window.setMini(false));
  }

  void _refresh() {
    unawaited(_timer.refresh());
    unawaited(switch (_page) {
      AppPage.stats => context.read<StatsController>().load(),
      AppPage.groups => context.read<GroupsController>().load(),
      AppPage.timer || AppPage.plan => context.read<PlannerController>().load(),
      AppPage.settings => context.read<SyncController>().syncNow(),
    });
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final keys = HardwareKeyboard.instance;
    final control = keys.isControlPressed;
    if (keys.isAltPressed || keys.isMetaPressed) return false;
    final key = event.logicalKey;

    if (control && key == LogicalKeyboardKey.keyQ) {
      widget.onQuit();
      return true;
    }
    if (context.read<AuthController>().phase != AuthPhase.signedIn) {
      return false;
    }
    // Dialogs and menus keep their own keys.
    if (ModalRoute.of(context)?.isCurrent == false) return false;

    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return false;
    }

    if (control) return _onControlKey(key);

    if (key == LogicalKeyboardKey.f1 || event.character == '?') {
      unawaited(showShortcutsDialog(context));
    } else if (key == LogicalKeyboardKey.space) {
      // A focused button or switch takes Space for itself.
      if (focused != null &&
          Actions.maybeFind<ActivateIntent>(focused) != null) {
        return false;
      }
      unawaited(_timer.toggle());
    } else if (key == LogicalKeyboardKey.keyS) {
      if (_timer.phase != TimerPhase.idle) unawaited(_timer.stop());
    } else {
      final index = _digits.indexOf(key);
      if (index < 0 || index >= _timer.subjects.length) return false;
      unawaited(_timer.start(_timer.subjects[index]));
    }
    return true;
  }

  bool _onControlKey(LogicalKeyboardKey key) {
    final index = _digits.indexOf(key);
    if (index >= 0 && index < AppPage.values.length) {
      _go(AppPage.values[index]);
    } else if (key == LogicalKeyboardKey.comma) {
      _go(AppPage.settings);
    } else if (key == LogicalKeyboardKey.keyM) {
      final window = context.read<WindowController>();
      unawaited(window.setMini(!window.mini));
    } else if (key == LogicalKeyboardKey.keyR) {
      _refresh();
    } else {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final phase = context.select<AuthController, AuthPhase>((a) => a.phase);
    switch (phase) {
      case AuthPhase.restoring:
        return const Scaffold(body: LoadingView('Restoring your session'));
      case AuthPhase.signedOut || AuthPhase.signingIn:
        return const LoginPage();
      case AuthPhase.signedIn:
        if (context.select<WindowController, bool>((w) => w.mini)) {
          return const MiniPlayer();
        }
        return Shell(
          page: _page,
          onPage: _go,
          secretBackendLabel: widget.secretBackendLabel,
        );
    }
  }
}
