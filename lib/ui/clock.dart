import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/study_day.dart';
import '../state/controllers.dart';

/// The UI's source of "now", replaceable so tests are deterministic.
typedef Clock = DateTime Function();

extension ClockContext on BuildContext {
  DateTime now() => read<Clock>()();

  /// Local midnight of the current study day.
  DateTime today() => StudyDay.dateOf(
    now(),
    resetHour: read<SettingsController>().value.dayResetHour,
  );
}
