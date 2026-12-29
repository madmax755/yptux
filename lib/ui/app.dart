import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/controllers.dart';
import 'clock.dart';
import 'home.dart';
import 'theme/theme.dart';

/// The application widget. Expects these providers above it, each typed by the
/// abstract class: AuthController, TimerController, SyncController,
/// StatsController, GroupsController, PlannerController, SettingsController
/// and WindowController.
class YptuxApp extends StatefulWidget {
  const YptuxApp({
    super.key,
    required this.secretBackendLabel,
    this.onQuit,
    this.clock = DateTime.now,
  });

  /// Where the login is stored, shown in settings.
  final String secretBackendLabel;

  /// Ctrl+Q. Falls back to asking the platform to close the app.
  final VoidCallback? onQuit;
  final Clock clock;

  @override
  State<YptuxApp> createState() => _YptuxAppState();
}

class _YptuxAppState extends State<YptuxApp> {
  static bool _licencesAdded = false;

  @override
  void initState() {
    super.initState();
    if (_licencesAdded) return;
    _licencesAdded = true;
    LicenseRegistry.addLicense(_fontLicences);
  }

  static Stream<LicenseEntry> _fontLicences() async* {
    final text = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['Inter typeface'], text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.select<SettingsController, ThemeChoice>(
      (s) => s.value.theme,
    );
    final reduceMotion = View.of(context)
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    return Provider<Clock>.value(
      value: widget.clock,
      child: MaterialApp(
        title: 'yptux',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: switch (theme) {
          ThemeChoice.system => ThemeMode.system,
          ThemeChoice.light => ThemeMode.light,
          ThemeChoice.dark => ThemeMode.dark,
        },
        themeAnimationDuration: reduceMotion
            ? Duration.zero
            : kThemeAnimationDuration,
        home: Home(
          secretBackendLabel: widget.secretBackendLabel,
          onQuit: widget.onQuit ?? SystemNavigator.pop,
        ),
      ),
    );
  }
}
