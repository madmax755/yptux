import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../state/controllers.dart';

/// Everything a status bar needs to draw the timer without asking again.
///
/// Durations are seconds as of `at` (epoch milliseconds). While `state` is
/// `running` the reader adds the time since then to `elapsed`, `today` and the
/// active subject's `today`.
Map<String, Object?> desktopStatus({
  required AuthController auth,
  required TimerController timer,
  required SyncController sync,
  required SettingsController settings,
  required DateTime now,
}) {
  final active = timer.active;
  return {
    'version': 1,
    'pid': pid,
    'at': now.millisecondsSinceEpoch,
    'signedIn': switch (auth.phase) {
      AuthPhase.signedIn => true,
      AuthPhase.restoring => null,
      _ => false,
    },
    'state': timer.phase.name,
    'active': active?.id,
    'subject': active?.title ?? '',
    'color': active == null ? null : _hex(active.color),
    'last': timer.lastUsed?.id,
    'elapsed': timer.elapsed.inSeconds,
    'today': timer.todayTotal.inSeconds,
    'goal': settings.value.dailyGoal.inSeconds,
    'elsewhere': timer.startedElsewhere,
    'online': sync.online,
    'pending': sync.pending,
    'stuck': sync.stuck,
    'pauseOnLock': settings.value.pauseOnLock,
    'pomodoro': timer.pomodoroEnabled
        ? {
            'phase': timer.pomodoroPhase.name,
            'remaining': timer.pomodoroRemaining.inSeconds,
          }
        : null,
    'subjects': [
      for (final subject in timer.subjects)
        {
          'id': subject.id,
          'title': subject.title,
          'color': _hex(subject.color),
          'today': timer.todayFor(subject).inSeconds,
        },
    ],
  };
}

String _hex(int argb) =>
    '#${(argb & 0xffffff).toRadixString(16).padLeft(6, '0')}';

/// Keeps `$XDG_RUNTIME_DIR/yptux.json` current for desktop widgets, which watch
/// the file instead of polling. Written only when something changed that the
/// reader cannot work out from the clock, and removed on exit.
class StatusFile {
  StatusFile(this.file, this.read);

  static StatusFile? fromEnvironment(
    Map<String, Object?> Function() read, {
    Map<String, String>? environment,
  }) {
    final base = (environment ?? Platform.environment)['XDG_RUNTIME_DIR'] ?? '';
    if (!p.isAbsolute(base)) return null;
    return StatusFile(File(p.join(base, 'yptux.json')), read);
  }

  final File file;
  final Map<String, Object?> Function() read;
  String? _written;
  bool _scheduled = false;
  bool _closed = false;

  /// Several controllers change together; one write covers them.
  void changed() {
    if (_scheduled || _closed) return;
    _scheduled = true;
    Timer(const Duration(milliseconds: 50), () {
      _scheduled = false;
      flush();
    });
  }

  void flush() {
    if (_closed) return;
    final status = read();
    final key = jsonEncode(_withoutClock(status));
    if (key == _written) return;
    final next = File('${file.path}.new');
    try {
      next
        ..writeAsStringSync(jsonEncode(status))
        // Readers must never see half a file.
        ..renameSync(file.path);
      _written = key;
    } on FileSystemException {
      // No status bar then; the timer does not depend on it.
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    try {
      file.deleteSync();
    } on FileSystemException {
      // Never written, or already gone.
    }
  }

  /// The status with everything that merely follows the clock turned into the
  /// moment it counts from, so an unchanged timer gives an equal value.
  static Map<String, Object?> _withoutClock(Map<String, Object?> status) {
    final at = status['at']! as int;
    final running = status['state'] == 'running';
    // Whole seconds were cut off, so the origin wobbles by up to one.
    Object? origin(Object? seconds) => running && seconds is int
        ? ((at / 1000 - seconds) / 2).round()
        : seconds;
    final pomodoro = status['pomodoro'] as Map<String, Object?>?;
    final ticking =
        pomodoro != null && (running || pomodoro['phase'] != 'focus');
    return {
      ...status,
      'at': null,
      'elapsed': origin(status['elapsed']),
      'today': origin(status['today']),
      if (ticking)
        'pomodoro': {
          'phase': pomodoro['phase'],
          'ends': ((at / 1000 + (pomodoro['remaining']! as int)) / 2).round(),
        },
      'subjects': [
        for (final subject in status['subjects']! as List<Map<String, Object?>>)
          {
            ...subject,
            if (subject['id'] == status['active'])
              'today': origin(subject['today']),
          },
      ],
    };
  }
}
