import 'package:material_ui/material_ui.dart';

import '../theme/palette.dart';
import '../theme/theme.dart';

class RankRow extends StatelessWidget {
  const RankRow({
    super.key,
    required this.position,
    required this.name,
    required this.time,
    this.highlight = false,
  });

  final int position;
  final String name;
  final String time;

  /// The signed-in user's own row.
  final bool highlight;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: highlight ? context.palette.faint : null,
        borderRadius: context.palette.radius,
      ),
      child: Row(
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(32),
            child: Text(
              '$position',
              style: context.text.bodySmall!.copyWith(fontFeatures: tabular),
            ),
          ),
          Expanded(
            child: Text(
              highlight ? '$name (you)' : name,
              style: highlight ? context.text.titleSmall : null,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            time,
            style: context.text.labelLarge!.copyWith(fontFeatures: tabular),
          ),
        ],
      ),
    ),
  );
}
