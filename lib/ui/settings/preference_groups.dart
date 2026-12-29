import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../theme/format.dart';
import 'setting_rows.dart';

/// Everything stored in [Settings].
class PreferenceGroups extends StatelessWidget {
  const PreferenceGroups({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsController>().value;
    final tray = context.select<WindowController, bool>((w) => w.trayAvailable);
    // Built on the controller's current value, not on the one last painted.
    void save(Settings Function(Settings) change) {
      final controller = context.read<SettingsController>();
      unawaited(controller.update(change(controller.value)));
    }

    Widget minutes(String label, int value, ValueChanged<int> onChanged) =>
        SettingRow(
          label,
          control: NumberStepper(
            name: label.toLowerCase(),
            value: value,
            label: '${value}m',
            min: 1,
            max: 180,
            onChanged: onChanged,
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          'General',
          children: [
            SettingRow(
              'Theme',
              control: SegmentedButton<ThemeChoice>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ThemeChoice.system,
                    label: Text('System'),
                  ),
                  ButtonSegment(value: ThemeChoice.light, label: Text('Light')),
                  ButtonSegment(value: ThemeChoice.dark, label: Text('Dark')),
                ],
                selected: {s.theme},
                onSelectionChanged: (v) =>
                    save((s) => s.copyWith(theme: v.single)),
              ),
            ),
            SettingRow(
              'Daily goal',
              control: NumberStepper(
                name: 'daily goal',
                value: s.dailyGoal.inMinutes,
                label: formatShort(s.dailyGoal),
                min: 0,
                max: 16 * 60,
                step: 15,
                onChanged: (v) =>
                    save((s) => s.copyWith(dailyGoal: Duration(minutes: v))),
              ),
            ),
            SettingRow(
              'New day starts at',
              detail: 'Study before this counts towards the day before.',
              control: NumberStepper(
                name: 'day start',
                value: s.dayResetHour,
                label: '${s.dayResetHour.toString().padLeft(2, '0')}:00',
                min: 0,
                max: 12,
                onChanged: (v) => save((s) => s.copyWith(dayResetHour: v)),
              ),
            ),
          ],
        ),
        SettingsGroup(
          'Behaviour',
          children: [
            SwitchRow(
              'Pause when the computer sleeps',
              value: s.pauseOnSleep,
              onChanged: (v) => save((s) => s.copyWith(pauseOnSleep: v)),
            ),
            SwitchRow(
              'Pause when the screen locks',
              value: s.pauseOnLock,
              onChanged: (v) => save((s) => s.copyWith(pauseOnLock: v)),
            ),
            SwitchRow(
              'Notifications',
              value: s.notifications,
              onChanged: (v) => save((s) => s.copyWith(notifications: v)),
            ),
            SwitchRow(
              'Close to tray',
              detail: tray
                  ? 'Closing the window keeps the timer running.'
                  : 'No system tray found. On GNOME, install the '
                        'AppIndicator extension.',
              value: tray && s.closeToTray,
              onChanged: tray
                  ? (v) => save((s) => s.copyWith(closeToTray: v))
                  : null,
            ),
          ],
        ),
        SettingsGroup(
          'Pomodoro',
          children: [
            minutes(
              'Focus',
              s.focusMinutes,
              (v) => save((s) => s.copyWith(focusMinutes: v)),
            ),
            minutes(
              'Short break',
              s.shortBreakMinutes,
              (v) => save((s) => s.copyWith(shortBreakMinutes: v)),
            ),
            minutes(
              'Long break',
              s.longBreakMinutes,
              (v) => save((s) => s.copyWith(longBreakMinutes: v)),
            ),
            SettingRow(
              'Rounds before a long break',
              control: NumberStepper(
                name: 'rounds',
                value: s.roundsBeforeLongBreak,
                label: '${s.roundsBeforeLongBreak}',
                min: 1,
                max: 12,
                onChanged: (v) =>
                    save((s) => s.copyWith(roundsBeforeLongBreak: v)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
