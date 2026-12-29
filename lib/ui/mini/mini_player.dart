import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../../state/controllers.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import '../widgets/live.dart';

/// The compact window, about 340x132. Drag anywhere to move it.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    // Not DragToMoveArea: its double tap would maximise the mini window and
    // delay every button press.
    body: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => unawaited(windowManager.startDragging()),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border.all(color: context.palette.hairline),
        ),
        child: const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Title(),
              Expanded(child: _Body()),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Title extends StatelessWidget {
  const _Title();

  @override
  Widget build(BuildContext context) {
    final (title, color) = context.select<TimerController, (String?, int?)>((
      t,
    ) {
      final s = t.active ?? t.lastUsed;
      return (s?.title, s?.color);
    });
    return Row(
      children: [
        SubjectDot(color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title ?? 'No subject',
            style: context.text.titleSmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        IconButton(
          tooltip: 'Expand (Ctrl+M)',
          onPressed: () =>
              unawaited(context.read<WindowController>().setMini(false)),
          icon: const Icon(Icons.open_in_full, size: 16),
        ),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body();

  @override
  Widget build(BuildContext context) {
    final (phase, canStart) = context
        .select<TimerController, (TimerPhase, bool)>(
          (t) => (t.phase, t.lastUsed != null),
        );
    final timer = context.read<TimerController>();
    final (tooltip, icon) = switch (phase) {
      TimerPhase.running => ('Pause (Space)', Icons.pause),
      TimerPhase.paused => ('Resume (Space)', Icons.play_arrow),
      TimerPhase.idle => ('Start (Space)', Icons.play_arrow),
    };
    return Row(
      children: [
        Expanded(
          child: Live<TimerController, int>(
            select: (t) => t.elapsed.inSeconds,
            builder: (context, seconds) {
              final elapsed = Duration(seconds: seconds);
              return Semantics(
                label: 'Elapsed time ${formatSpoken(elapsed)}',
                excludeSemantics: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatTimer(elapsed),
                    textScaler: TextScaler.noScaling,
                    style: context.text.displayLarge!.copyWith(
                      fontSize: 48,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: phase == TimerPhase.running
                          ? context.palette.ink
                          : context.palette.muted,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          tooltip: tooltip,
          style: IconButton.styleFrom(
            backgroundColor: context.palette.accent,
            foregroundColor: context.palette.onAccent,
            minimumSize: const Size(44, 44),
          ),
          onPressed: phase == TimerPhase.idle && !canStart
              ? null
              : () => unawaited(timer.toggle()),
          icon: Icon(icon, size: 22),
        ),
        const SizedBox(width: 6),
        IconButton.outlined(
          tooltip: 'Stop (S)',
          style: IconButton.styleFrom(
            side: BorderSide(color: context.palette.hairline),
            minimumSize: const Size(44, 44),
          ),
          onPressed: phase == TimerPhase.idle
              ? null
              : () => unawaited(timer.stop()),
          icon: const Icon(Icons.stop, size: 22),
        ),
      ],
    );
  }
}
