import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/platform/status_file.dart';

void main() {
  late Directory dir;
  late Map<String, Object?> status;
  late StatusFile sut;

  Map<String, Object?> at(
    int second, {
    String state = 'running',
    int elapsed = 0,
    int today = 0,
    Map<String, Object?>? pomodoro,
  }) => {
    'at': second * 1000 + 400,
    'state': state,
    'active': 1,
    'elapsed': elapsed,
    'today': today,
    'pomodoro': pomodoro,
    'subjects': [
      {'id': 1, 'today': today},
      {'id': 2, 'today': 60},
    ],
  };

  Object? written() => (jsonDecode(sut.file.readAsStringSync()) as Map)['at'];

  setUp(() {
    dir = Directory.systemTemp.createTempSync('yptux-status');
    addTearDown(() => dir.deleteSync(recursive: true));
    sut = StatusFile.fromEnvironment(
      () => status,
      environment: {'XDG_RUNTIME_DIR': dir.path},
    )!;
  });

  test('is not rewritten for what follows from the clock', () {
    status = at(1000, elapsed: 100, today: 500);
    sut.flush();
    status = at(1060, elapsed: 160, today: 560);
    sut.flush();
    expect(written(), 1000400);
  });

  test('is rewritten when the timer jumps, pauses or resumes', () {
    status = at(1000, elapsed: 100, today: 500);
    sut.flush();
    status = at(1060, elapsed: 130, today: 530);
    sut.flush();
    expect(written(), 1060400);
    status = at(1070, state: 'paused', elapsed: 140, today: 540);
    sut.flush();
    expect(written(), 1070400);
    // Paused: nothing moves, so the same figures later are the same status.
    status = at(1200, state: 'paused', elapsed: 140, today: 540);
    sut.flush();
    expect(written(), 1070400);
    status = at(1210, elapsed: 140, today: 540);
    sut.flush();
    expect(written(), 1210400);
  });

  test('a break counts down on its own, a paused focus does not', () {
    Map<String, Object?> left(String phase, int seconds) => {
      'phase': phase,
      'remaining': seconds,
    };
    status = at(1000, state: 'paused', pomodoro: left('shortBreak', 300));
    sut.flush();
    status = at(1100, state: 'paused', pomodoro: left('shortBreak', 200));
    sut.flush();
    expect(written(), 1000400);
    status = at(1200, state: 'paused', pomodoro: left('focus', 700));
    sut.flush();
    status = at(1300, state: 'paused', pomodoro: left('focus', 700));
    sut.flush();
    expect(written(), 1200400);
  });

  test('goes away for good, and without a runtime directory never exists', () {
    status = at(1000);
    sut.flush();
    expect(sut.file.existsSync(), isTrue);
    sut.close();
    sut.flush();
    expect(dir.listSync(), isEmpty);
    expect(StatusFile.fromEnvironment(() => {}, environment: {}), isNull);
  });

  test('an unwritable directory is not an error', () {
    status = at(1000);
    StatusFile(File('${dir.path}/missing/yptux.json'), () => status)
      ..flush()
      ..close();
  });
}
