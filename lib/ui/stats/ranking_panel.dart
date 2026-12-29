import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import '../widgets/rank_row.dart';

/// Where you stand among people studying for the same thing.
class RankingPanel extends StatelessWidget {
  const RankingPanel({
    super.key,
    required this.period,
    required this.entries,
    required this.rank,
    required this.category,
    required this.loading,
    required this.onPeriod,
  });

  final RankPeriod period;
  final List<RankEntry> entries;
  final int? rank;
  final String category;
  final bool loading;
  final ValueChanged<RankPeriod> onPeriod;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Category ranking'),
        if (category.isNotEmpty) Text(category, style: context.text.bodySmall),
        const SizedBox(height: 8),
        SegmentedButton<RankPeriod>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: RankPeriod.day, label: Text('Day')),
            ButtonSegment(value: RankPeriod.week, label: Text('Week')),
            ButtonSegment(value: RankPeriod.month, label: Text('Month')),
          ],
          selected: {period},
          onSelectionChanged: (s) => onPeriod(s.single),
        ),
        const SizedBox(height: 8),
        if (rank != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text('You are #$rank', style: context.text.titleSmall),
          ),
        if (entries.isEmpty && loading)
          const LoadingView('Loading ranking')
        else if (entries.isEmpty)
          const MessageView(title: 'No ranking for this period yet')
        else
          for (final e in entries)
            RankRow(
              position: e.position,
              name: e.name,
              time: formatShort(e.studied),
              highlight: e.isMe,
            ),
      ],
    ),
  );
}
