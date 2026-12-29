import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/controllers.dart';
import '../clock.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../theme/theme.dart';
import '../widgets/common.dart';
import 'dday_dialog.dart';

class DDaySection extends StatelessWidget {
  const DDaySection({super.key});

  @override
  Widget build(BuildContext context) {
    final planner = context.watch<PlannerController>();
    final today = context.today();
    // Upcoming first, soonest first; then the past, most recent first.
    final days = [...planner.dDays]
      ..sort((a, b) {
        final x = daysBetween(today, a.date);
        final y = daysBetween(today, b.date);
        if ((x < 0) != (y < 0)) return x < 0 ? 1 : -1;
        return x < 0 ? y - x : x - y;
      });

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'D-days',
            trailing: IconButton(
              tooltip: 'Add D-day',
              onPressed: () => unawaited(showDDayDialog(context)),
              icon: const Icon(Icons.add),
            ),
          ),
          if (days.isEmpty && planner.loading)
            const LoadingView('Loading D-days')
          else if (days.isEmpty && planner.error != null)
            const MessageView(title: "D-days aren't loaded")
          else if (days.isEmpty)
            const MessageView(
              title: 'No D-days',
              detail: 'Count down to an exam or a deadline.',
            )
          else
            for (final d in days) _DDayRow(d, today: today),
        ],
      ),
    );
  }
}

class _DDayRow extends StatelessWidget {
  const _DDayRow(this.dDay, {required this.today});

  final DDay dDay;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final past = daysBetween(today, dDay.date) < 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(64),
            child: Text(
              formatDDay(today, dDay.date),
              style: context.text.titleMedium!.copyWith(
                color: past ? context.palette.muted : context.palette.ink,
                fontFeatures: tabular,
              ),
            ),
          ),
          // Space is kept without a colour so titles stay aligned.
          SizedBox(
            width: 16,
            child: dDay.color == null
                ? null
                : Align(
                    alignment: Alignment.centerLeft,
                    child: SubjectDot(dDay.color, size: 8),
                  ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(dDay.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(formatDate(dDay.date), style: context.text.bodySmall),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Delete ${dDay.title}',
            onPressed: () async {
              final planner = context.read<PlannerController>();
              final ok = await confirm(
                context,
                title: 'Delete D-day?',
                message: '“${dDay.title}” will be removed from your account.',
                action: 'Delete',
              );
              if (ok) await planner.removeDDay(dDay);
            },
            icon: const Icon(Icons.close, size: 16),
          ),
        ],
      ),
    );
  }
}
