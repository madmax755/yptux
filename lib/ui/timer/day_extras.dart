import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/controllers.dart';
import '../clock.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import '../widgets/live.dart';

/// Today's total against the daily goal.
class GoalProgress extends StatelessWidget {
  const GoalProgress({super.key});

  @override
  Widget build(BuildContext context) {
    final goal = context.select<SettingsController, Duration>(
      (s) => s.value.dailyGoal,
    );
    return Live<TimerController, int>(
      select: (t) => t.todayTotal.inMinutes,
      builder: (context, minutes) {
        final total = Duration(minutes: minutes);
        final fraction = goal == Duration.zero ? 0.0 : minutes / goal.inMinutes;
        return MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('Today ', style: context.text.bodySmall),
                  Text(formatShort(total), style: context.text.titleMedium),
                  Expanded(
                    child: Text(
                      goal == Duration.zero ? '' : ' of ${formatShort(goal)}',
                      style: context.text.bodySmall,
                    ),
                  ),
                  if (goal != Duration.zero)
                    Text(
                      fraction >= 1
                          ? 'Goal reached'
                          : '${(fraction * 100).floor()}%',
                      style: context.text.labelMedium,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Bar(fraction: fraction, color: context.palette.accent, height: 4),
            ],
          ),
        );
      },
    );
  }
}

class PomodoroRow extends StatelessWidget {
  const PomodoroRow({super.key});

  @override
  Widget build(BuildContext context) {
    final enabled = context.select<TimerController, bool>(
      (t) => t.pomodoroEnabled,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(
          children: [
            Semantics(
              label: 'Pomodoro',
              child: CompactSwitch(
                value: enabled,
                onChanged: (value) =>
                    context.read<TimerController>().pomodoroEnabled = value,
              ),
            ),
            const SizedBox(width: 10),
            const Text('Pomodoro'),
            if (enabled) ...const [
              SizedBox(width: 16),
              Expanded(child: _PomodoroState()),
              _SkipButton(),
            ],
          ],
        ),
      ),
    );
  }
}

class _PomodoroState extends StatelessWidget {
  const _PomodoroState();

  @override
  Widget build(BuildContext context) {
    final rounds = context.select<SettingsController, int>(
      (s) => s.value.roundsBeforeLongBreak,
    );
    return Live<TimerController, (PomodoroPhase, int, int)>(
      select: (t) =>
          (t.pomodoroPhase, t.pomodoroRemaining.inSeconds, t.pomodoroRound),
      builder: (context, value) {
        final (phase, seconds, done) = value;
        final name = switch (phase) {
          PomodoroPhase.focus => 'Focus',
          PomodoroPhase.shortBreak => 'Short break',
          PomodoroPhase.longBreak => 'Long break',
        };
        return Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$name ${formatCountdown(Duration(seconds: seconds))}',
                style: context.text.titleSmall!.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              TextSpan(
                text: '  $done of $rounds done',
                style: context.text.bodySmall,
              ),
            ],
          ),
          textAlign: TextAlign.end,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

class _SkipButton extends StatelessWidget {
  const _SkipButton();

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Skip to the next phase',
    onPressed: () =>
        unawaited(context.read<TimerController>().skipPomodoroPhase()),
    icon: const Icon(Icons.skip_next),
  );
}

/// The nearest D-day that has not passed.
class DDayLine extends StatelessWidget {
  const DDayLine({super.key});

  @override
  Widget build(BuildContext context) {
    final today = context.today();
    final next = context.select<PlannerController, DDay?>((p) {
      final ahead = [
        for (final d in p.dDays)
          if (daysBetween(today, d.date) >= 0) d,
      ]..sort((a, b) => a.date.compareTo(b.date));
      return ahead.firstOrNull;
    });
    if (next == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Text(
                formatDDay(today, next.date),
                style: context.text.titleSmall!.copyWith(
                  color: context.palette.accentText,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(next.title, overflow: TextOverflow.ellipsis),
              ),
              Text(formatDate(next.date), style: context.text.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}
