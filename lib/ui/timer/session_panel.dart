import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/controllers.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import '../widgets/live.dart';
import 'day_extras.dart';

/// The current session: what is running, for how long, and what to do next.
class SessionPanel extends StatelessWidget {
  const SessionPanel({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading(),
        const SizedBox(height: 4),
        _Clock(size: (constraints.maxWidth * 0.2).clamp(72, 176)),
        const _Status(),
        const SizedBox(height: 20),
        const _Controls(),
        const SizedBox(height: 32),
        const GoalProgress(),
        const SizedBox(height: 16),
        const Divider(),
        const PomodoroRow(),
        const DDayLine(),
      ],
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading();

  @override
  Widget build(BuildContext context) {
    final (title, color, elsewhere) = context
        .select<TimerController, (String?, int?, bool)>((t) {
          final Subject? s = t.active ?? t.lastUsed;
          return (s?.title, s?.color, t.startedElsewhere);
        });
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null) ...[
              SubjectDot(color, size: 12),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                title ?? 'No subject selected',
                style: context.text.titleLarge,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        if (elsewhere) const _Badge('Running on another device'),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      border: Border.all(color: context.palette.accent),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      label,
      style: context.text.labelMedium!.copyWith(
        color: context.palette.accentText,
      ),
    ),
  );
}

class _Clock extends StatelessWidget {
  const _Clock({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) =>
      Live<TimerController, (int, TimerPhase)>(
        select: (t) => (t.elapsed.inSeconds, t.phase),
        builder: (context, value) {
          final (seconds, phase) = value;
          final elapsed = Duration(seconds: seconds);
          return Semantics(
            label: 'Elapsed time ${formatSpoken(elapsed)}',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatTimer(elapsed),
                key: const Key('elapsed'),
                textScaler: TextScaler.noScaling,
                style: context.text.displayLarge!.copyWith(
                  fontSize: size,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: phase == TimerPhase.running
                      ? context.palette.ink
                      : context.palette.muted,
                ),
              ),
            ),
          );
        },
      );
}

class _Status extends StatelessWidget {
  const _Status();

  @override
  Widget build(BuildContext context) => Live<TimerController, String>(
    select: (t) => switch (t.phase) {
      TimerPhase.running => 'Studying',
      TimerPhase.paused => 'Paused for ${formatShort(t.pausedFor)}',
      TimerPhase.idle when t.lastUsed != null => 'Ready when you are',
      TimerPhase.idle when t.subjects.isEmpty => 'Add a subject to start',
      TimerPhase.idle => 'Pick a subject to start',
    },
    builder: (context, status) => Text(status, style: context.text.bodySmall),
  );
}

class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) {
    final (phase, canStart) = context
        .select<TimerController, (TimerPhase, bool)>(
          (t) => (t.phase, t.lastUsed != null),
        );
    final timer = context.read<TimerController>();
    final (label, icon) = switch (phase) {
      TimerPhase.running => ('Pause', Icons.pause),
      TimerPhase.paused => ('Resume', Icons.play_arrow),
      TimerPhase.idle => ('Start', Icons.play_arrow),
    };
    const size = WidgetStatePropertyAll(Size(132, 44));
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          style: const ButtonStyle(minimumSize: size),
          onPressed: phase == TimerPhase.idle && !canStart
              ? null
              : () => unawaited(timer.toggle()),
          icon: Icon(icon, size: 18),
          label: Text(label),
        ),
        OutlinedButton.icon(
          style: const ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(96, 44)),
          ),
          onPressed: phase == TimerPhase.idle
              ? null
              : () => unawaited(timer.stop()),
          icon: const Icon(Icons.stop, size: 18),
          label: const Text('Stop'),
        ),
      ],
    );
  }
}
