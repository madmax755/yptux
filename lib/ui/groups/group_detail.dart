import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/controllers.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import '../widgets/rank_row.dart';
import 'member_row.dart';

class GroupDetail extends StatelessWidget {
  const GroupDetail({super.key});

  @override
  Widget build(BuildContext context) {
    final groups = context.watch<GroupsController>();
    final group = groups.selected;
    if (group == null) {
      return const MessageView(title: 'Choose a group to see who is studying');
    }
    final period = groups.rankingPeriod;
    final members = period == null ? groups.members : groups.ranking;
    final studying = groups.members.where((m) => m.isStudying).length;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            PageHeader(group.name),
            _Summary(group: group, studying: studying),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: -1, label: Text('Live')),
                  ButtonSegment(value: 0, label: Text('Day')),
                  ButtonSegment(value: 1, label: Text('Week')),
                  ButtonSegment(value: 2, label: Text('Month')),
                ],
                selected: {period?.index ?? -1},
                onSelectionChanged: (s) => unawaited(
                  groups.showRanking(
                    s.single < 0 ? null : RankPeriod.values[s.single],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (members.isEmpty && groups.loading)
              const LoadingView('Loading members')
            else if (members.isEmpty)
              MessageView(
                title: period == null
                    ? 'No members to show'
                    : 'No ranking for this period yet',
              )
            else if (period == null)
              for (final m in members) MemberRow(m)
            else
              for (final (i, m) in members.indexed)
                RankRow(
                  position: i + 1,
                  name: m.name,
                  time: formatShort(m.studied),
                  highlight:
                      m.userId == context.read<AuthController>().profile?.id,
                ),
          ],
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.group, required this.studying});

  final StudyGroup group;
  final int studying;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        [
          '$studying studying now',
          '${group.memberCount} members',
          if (group.goal != null) 'daily goal ${formatShort(group.goal!)}',
        ].join(' · '),
        style: context.text.bodySmall,
      ),
      if (group.notice?.isNotEmpty ?? false) ...[
        const SizedBox(height: 8),
        Text(group.notice!),
      ],
    ],
  );
}
