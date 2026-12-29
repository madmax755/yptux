import 'dart:convert';
import 'dart:io';

/// One JSON document. An interface so controllers can be tested without disk
/// I/O, which cannot complete under a fake clock.
abstract interface class JsonStore {
  /// Null when nothing usable is stored.
  Future<Map<String, dynamic>?> read();
  Future<void> write(Map<String, dynamic> json);
  Future<void> delete();
}

/// Atomically replaced, owner-only file. Operations run in call order.
class FileJsonStore implements JsonStore {
  FileJsonStore(this.file);

  final File file;
  Future<void> _tail = Future.value();
  int _serial = 0;

  @override
  Future<Map<String, dynamic>?> read() => _queued(() async {
    if (!await file.exists()) return null;
    // A file that cannot be read throws and stays where it is.
    final bytes = await file.readAsBytes();
    try {
      final json = jsonDecode(utf8.decode(bytes));
      if (json is Map<String, dynamic>) return json;
    } on FormatException {
      // Set aside below.
    }
    await file.rename('${file.path}.corrupt');
    return null;
  });

  @override
  Future<void> write(Map<String, dynamic> json) {
    // Encoded now, so later changes to the caller's objects cannot leak in.
    final text = jsonEncode(json);
    return _queued(() async {
      final temp = File('${file.path}.$pid.${_serial++}.tmp');
      try {
        await temp.create(exclusive: true);
        // dart:io has no chmod. The file is still empty here, and the 0700
        // directory keeps others out should this be unavailable.
        await Process.run('chmod', ['600', temp.path]);
        await temp.writeAsString(text, flush: true);
        await temp.rename(file.path);
      } finally {
        if (await temp.exists()) await temp.delete();
      }
    });
  }

  @override
  Future<void> delete() => _queued(() async {
    if (await file.exists()) await file.delete();
  });

  Future<T> _queued<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}
