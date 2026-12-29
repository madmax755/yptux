import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:yptux/data/models.dart';
import 'package:yptux/state/controllers.dart';
import 'package:yptux/ui/app.dart';

import 'demo.dart';
import 'fakes.dart';

class Harness {
  Harness({List<Subject> subjects = demoSubjects})
    : timer = FakeTimer(subjects: subjects);

  final auth = FakeAuth();
  final FakeTimer timer;
  final sync = FakeSync();
  final stats = FakeStats();
  final groups = FakeGroups();
  final planner = FakePlanner();
  final settings = FakeSettings();
  final window = FakeWindow();
  int quits = 0;

  final desktopTheme = ValueNotifier<DesktopTheme?>(null);

  Widget get app => MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthController>.value(value: auth),
      ChangeNotifierProvider<TimerController>.value(value: timer),
      ChangeNotifierProvider<SyncController>.value(value: sync),
      ChangeNotifierProvider<StatsController>.value(value: stats),
      ChangeNotifierProvider<GroupsController>.value(value: groups),
      ChangeNotifierProvider<PlannerController>.value(value: planner),
      ChangeNotifierProvider<SettingsController>.value(value: settings),
      ChangeNotifierProvider<WindowController>.value(value: window),
    ],
    child: YptuxApp(
      secretBackendLabel: 'Secret Service (GNOME Keyring)',
      onQuit: () => quits++,
      clock: () => demoNow,
      desktopTheme: desktopTheme,
    ),
  );

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1080, 720),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
  }
}

Future<void> pressControl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}
