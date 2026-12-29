import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../clock.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../theme/theme.dart';
import '../widgets/live.dart';

/// One member in the live view.
class MemberRow extends StatelessWidget {
  const MemberRow(this.member, {super.key});

  final GroupMember member;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final since = member.isStudying ? member.activeSince : null;
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.hairline)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: member.isStudying ? p.accent : null,
                  border: member.isStudying ? null : Border.all(color: p.muted),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.name,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall,
                    ),
                    Text(
                      member.isStudying
                          ? member.subject ?? 'Studying'
                          : 'Not studying',
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (since != null)
                    EverySecond(
                      builder: (context) {
                        final live = context.now().difference(since);
                        return Text(
                          formatTimer(live.isNegative ? Duration.zero : live),
                          style: context.text.titleMedium!.copyWith(
                            fontFeatures: tabular,
                          ),
                        );
                      },
                    ),
                  Text(
                    '${formatShort(member.studied)} today',
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
