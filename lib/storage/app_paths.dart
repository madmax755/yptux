import 'dart:io';

import 'package:path/path.dart' as p;

/// The XDG base directories this app writes to, each private to the user.
class AppPaths {
  const AppPaths({
    required this.config,
    required this.state,
    required this.data,
  });

  final Directory config;
  final Directory state;
  final Directory data;

  static Future<AppPaths> resolve({Map<String, String>? environment}) async {
    final env = environment ?? Platform.environment;

    Future<Directory> dir(String variable, String fallback) async {
      var base = env[variable] ?? '';
      // The XDG spec says relative values must be ignored.
      if (!p.isAbsolute(base)) {
        final home = env['HOME'] ?? '';
        if (!p.isAbsolute(home)) {
          throw StateError('Neither $variable nor HOME is set');
        }
        base = p.join(home, fallback);
      }
      final directory = Directory(p.join(base, 'yptux'));
      await directory.create(recursive: true);
      await Process.run('chmod', ['700', directory.path]);
      return directory;
    }

    return AppPaths(
      config: await dir('XDG_CONFIG_HOME', '.config'),
      state: await dir('XDG_STATE_HOME', '.local/state'),
      data: await dir('XDG_DATA_HOME', '.local/share'),
    );
  }
}
