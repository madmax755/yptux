import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/controllers.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../theme/theme.dart';
import '../widgets/common.dart';
import '../widgets/live.dart';

enum _Action { edit, up, down, archive }

class SubjectTile extends StatelessWidget {
  const SubjectTile({
    super.key,
    required this.subject,
    required this.index,
    required this.onEdit,
    required this.onArchive,
    this.onMoveUp,
    this.onMoveDown,
  });

  final Subject subject;
  final int index;
  final VoidCallback onEdit;
  final VoidCallback onArchive;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final phase = context.select<TimerController, TimerPhase?>(
      (t) => t.active?.id == subject.id ? t.phase : null,
    );
    final current = phase != null && phase != TimerPhase.idle;
    final running = phase == TimerPhase.running;
    final p = context.palette;
    final timer = context.read<TimerController>();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: current ? p.raised : null,
        border: Border.all(color: current ? p.hairline : Colors.transparent),
        borderRadius: context.palette.radius,
      ),
      child: Row(
        children: [
          Expanded(
            child: ReorderableDragStartListener(
              index: index,
              child: Pressable(
                label: [
                  subject.title,
                  if (running) 'running',
                  if (current && !running) 'paused',
                ].join(', '),
                selected: current,
                onPressed: () {
                  if (!current) {
                    unawaited(timer.start(subject));
                  } else if (!running) {
                    unawaited(timer.resume());
                  }
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 42),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                    child: Row(
                      children: [
                        SubjectDot(subject.color),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            subject.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: current
                                ? context.text.titleSmall
                                : context.text.bodyMedium,
                          ),
                        ),
                        if (current) ...[
                          const SizedBox(width: 6),
                          Icon(
                            running ? Icons.play_arrow : Icons.pause,
                            size: 16,
                            color: p.accentText,
                          ),
                        ],
                        const SizedBox(width: 8),
                        _TodayTime(subject: subject),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          PopupMenuButton<_Action>(
            tooltip: 'Options for ${subject.title}',
            icon: const Icon(Icons.more_vert, size: 16),
            padding: EdgeInsets.zero,
            onSelected: (action) => switch (action) {
              _Action.edit => onEdit(),
              _Action.up => onMoveUp?.call(),
              _Action.down => onMoveDown?.call(),
              _Action.archive => onArchive(),
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: _Action.edit, child: Text('Edit')),
              PopupMenuItem(
                value: _Action.up,
                enabled: onMoveUp != null,
                child: const Text('Move up'),
              ),
              PopupMenuItem(
                value: _Action.down,
                enabled: onMoveDown != null,
                child: const Text('Move down'),
              ),
              const PopupMenuItem(
                value: _Action.archive,
                child: Text('Archive'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TodayTime extends StatelessWidget {
  const _TodayTime({required this.subject});

  final Subject subject;

  @override
  Widget build(BuildContext context) => Live<TimerController, int>(
    select: (t) => t.todayFor(subject).inMinutes,
    builder: (context, minutes) => Text(
      minutes == 0 ? '–' : formatShort(Duration(minutes: minutes)),
      style: context.text.bodySmall!.copyWith(fontFeatures: tabular),
    ),
  );
}

class ArchivedTile extends StatelessWidget {
  const ArchivedTile({super.key, required this.subject});

  final Subject subject;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 11),
    child: Row(
      children: [
        SubjectDot(subject.color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            subject.title,
            style: context.text.bodySmall,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton(
          onPressed: () => unawaited(
            context.read<TimerController>().setArchived(
              subject,
              archived: false,
            ),
          ),
          child: const Text('Restore'),
        ),
      ],
    ),
  );
}
