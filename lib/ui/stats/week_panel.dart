import 'package:material_ui/material_ui.dart';

import '../theme/format.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import 'week_math.dart';

/// Streak, and this week's bars beside last week's.
class WeekPanel extends StatelessWidget {
  const WeekPanel({
    super.key,
    required this.weeks,
    required this.today,
    required this.streak,
  });

  final Weeks weeks;
  final DateTime today;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final elapsed = today.weekday;
    final current = Weeks.sum(weeks.current);
    final soFar = Weeks.sum(weeks.previous.take(elapsed));
    final delta = current - soFar;
    final change = delta.inMinutes == 0
        ? 'Level with this point last week'
        : '${formatShort(delta.abs())} '
              '${delta.isNegative ? 'behind' : 'ahead of'} this point last week';

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Figure('This week', formatShort(current))),
              Expanded(
                child: _Figure(
                  'Streak',
                  streak == 1 ? '1 day' : '$streak days',
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(change, style: context.text.bodySmall),
          const SizedBox(height: 16),
          SizedBox(
            height: 86,
            child: _Bars(weeks: weeks, todayIndex: elapsed - 1),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            children: [
              _Key(context.palette.accent, 'This week'),
              _Key(
                context.palette.hairline,
                'Last week ${formatShort(Weeks.sum(weeks.previous))}',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.text.labelMedium),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: context.text.displaySmall),
        ),
      ],
    ),
  );
}

class _Key extends StatelessWidget {
  const _Key(this.color, this.label);

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 8, height: 8, color: color),
      const SizedBox(width: 6),
      Text(label, style: context.text.labelSmall),
    ],
  );
}

class _Bars extends StatelessWidget {
  const _Bars({required this.weeks, required this.todayIndex});

  final Weeks weeks;
  final int todayIndex;

  @override
  Widget build(BuildContext context) {
    var peak = 60;
    for (final d in [...weeks.current, ...weeks.previous]) {
      if (d.inMinutes > peak) peak = d.inMinutes;
    }
    Widget bar(Duration d, Color color) => Expanded(
      child: FractionallySizedBox(
        heightFactor: (d.inMinutes / peak).clamp(0.01, 1),
        alignment: Alignment.bottomCenter,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
          ),
        ),
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Tooltip(
              message:
                  '${weekdayName(i + 1)}: ${formatShort(weeks.current[i])}, '
                  'last week ${formatShort(weeks.previous[i])}',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  children: [
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          bar(weeks.previous[i], context.palette.hairline),
                          const SizedBox(width: 2),
                          bar(weeks.current[i], context.palette.accent),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      weekdayName(i + 1).substring(0, 2),
                      style: i == todayIndex
                          ? context.text.labelSmall!.copyWith(
                              color: context.palette.ink,
                              fontWeight: FontWeight.w600,
                            )
                          : context.text.labelSmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
