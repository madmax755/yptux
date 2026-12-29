import 'package:material_ui/material_ui.dart';

import '../theme/palette.dart';
import '../theme/theme.dart';
import '../widgets/common.dart';

/// A titled, bordered list of rows separated by hairlines.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup(this.title, {super.key, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, child) in children.indexed) ...[
                if (i > 0) const Divider(),
                child,
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// Label and explanation on the left, control on the right.
class SettingRow extends StatelessWidget {
  const SettingRow(this.label, {super.key, this.detail, this.control});

  final String label;
  final String? detail;
  final Widget? control;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label),
                if (detail != null)
                  Text(detail!, style: context.text.bodySmall),
              ],
            ),
          ),
          if (control != null) ...[const SizedBox(width: 12), control!],
        ],
      ),
    ),
  );
}

class SwitchRow extends StatelessWidget {
  const SwitchRow(
    this.label, {
    super.key,
    required this.value,
    required this.onChanged,
    this.detail,
  });

  final String label;
  final String? detail;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      // The switch is the keyboard target; this only widens the click area.
      canRequestFocus: false,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: SettingRow(
        label,
        detail: detail,
        control: CompactSwitch(value: value, onChanged: onChanged),
      ),
    ),
  );
}

/// Minus, value, plus.
class NumberStepper extends StatelessWidget {
  const NumberStepper({
    super.key,
    required this.name,
    required this.value,
    required this.label,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
  });

  /// What is being changed, for the button labels.
  final String name;
  final int value;
  final String label;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Decrease $name',
        onPressed: value > min
            ? () => onChanged((value - step).clamp(min, max))
            : null,
        icon: const Icon(Icons.remove),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 64),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: context.text.labelLarge!.copyWith(fontFeatures: tabular),
        ),
      ),
      IconButton(
        tooltip: 'Increase $name',
        onPressed: value < max
            ? () => onChanged((value + step).clamp(min, max))
            : null,
        icon: const Icon(Icons.add),
      ),
    ],
  );
}
