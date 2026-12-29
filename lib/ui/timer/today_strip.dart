import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../clock.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import '../widgets/timeline.dart';

/// Today's sessions on a 24-hour strip.
class TodayStrip extends StatelessWidget {
  const TodayStrip({super.key});

  @override
  Widget build(BuildContext context) {
    // Minute granularity is all a 24-hour strip can show.
    context.select<TimerController, (int, int, TimerPhase)>(
      (t) => (t.todaySessions.length, t.todayTotal.inMinutes, t.phase),
    );
    final resetHour = context.select<SettingsController, int>(
      (s) => s.value.dayResetHour,
    );
    final timer = context.read<TimerController>();
    final subjects = timer.todayBySubject;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          "Today's sessions",
          trailing: subjects.isEmpty
              ? Text('Nothing yet', style: context.text.bodySmall)
              : null,
        ),
        Timeline(
          date: context.today(),
          resetHour: resetHour,
          sessions: timer.todaySessions,
          now: context.now(),
        ),
        if (subjects.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              for (final s in subjects)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SubjectDot(s.color, size: 8),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        s.title,
                        style: context.text.bodySmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      formatShort(s.duration),
                      style: context.text.labelMedium!.copyWith(
                        color: context.palette.ink,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}
