import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import '../widgets/timeline.dart';

/// Subjects and timeline for the selected day.
class DayPanel extends StatelessWidget {
  const DayPanel({
    super.key,
    required this.date,
    required this.day,
    required this.loading,
    required this.resetHour,
  });

  final DateTime date;
  final DayLog? day;
  final bool loading;
  final int resetHour;

  @override
  Widget build(BuildContext context) {
    final day = this.day;
    final subjects = day?.subjects ?? const <SubjectTotal>[];
    final longest = subjects.isEmpty
        ? 1
        : subjects.first.duration.inSeconds.clamp(1, 1 << 31);

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            formatDate(date),
            trailing: day == null
                ? null
                : Text(formatShort(day.total), style: context.text.titleMedium),
          ),
          const SizedBox(height: 8),
          if (day == null && loading)
            const LoadingView('Loading day')
          else if (subjects.isEmpty)
            const MessageView(title: 'No study time on this day')
          else ...[
            for (final s in subjects)
              _SubjectBar(s, fraction: s.duration.inSeconds / longest),
            const SizedBox(height: 16),
            Timeline(date: date, resetHour: resetHour, sessions: day!.sessions),
          ],
        ],
      ),
    );
  }
}

class _SubjectBar extends StatelessWidget {
  const _SubjectBar(this.subject, {required this.fraction});

  final SubjectTotal subject;
  final double fraction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SubjectDot(subject.color, size: 8),
              const SizedBox(width: 8),
              Expanded(
                child: Text(subject.title, overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 8),
              Text(
                formatShort(subject.duration),
                style: context.text.labelLarge,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Bar(
            fraction: fraction,
            color: subject.color == null
                ? context.palette.muted
                : Color(subject.color!),
            height: 4,
          ),
        ],
      ),
    ),
  );
}
