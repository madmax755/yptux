import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/controllers.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import 'group_detail.dart';

class GroupsPage extends StatefulWidget {
  const GroupsPage({super.key});

  @override
  State<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends State<GroupsPage> {
  late final GroupsController _groups;

  @override
  void initState() {
    super.initState();
    _groups = context.read<GroupsController>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _groups.setVisible(true);
      _load();
    });
  }

  @override
  void dispose() {
    // The tree is locked while disposing, so listeners cannot be notified yet.
    final groups = _groups;
    scheduleMicrotask(() => groups.setVisible(false));
    super.dispose();
  }

  void _load() => unawaited(_groups.load());

  @override
  Widget build(BuildContext context) {
    final groups = context.watch<GroupsController>();
    final error = groups.error;
    if (groups.groups.isEmpty) {
      if (groups.loading) return const LoadingView('Loading groups');
      return MessageView(
        title: error == null
            ? "You're not in any group"
            : "Couldn't load groups",
        detail: error ?? 'Join a group in the YPT phone app, then refresh.',
        actionLabel: error == null ? 'Refresh' : 'Retry',
        onAction: _load,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final list = _GroupList(
          groups: groups.groups,
          selected: groups.selected,
          horizontal: !wide,
          onSelect: (g) => unawaited(groups.select(g)),
        );
        final detail = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: ErrorBanner(error, onRetry: _load),
              ),
            const Expanded(child: GroupDetail()),
          ],
        );
        if (!wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              list,
              const Divider(),
              Expanded(child: detail),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 240, child: list),
            const VerticalDivider(),
            Expanded(child: detail),
          ],
        );
      },
    );
  }
}

class _GroupList extends StatelessWidget {
  const _GroupList({
    required this.groups,
    required this.selected,
    required this.horizontal,
    required this.onSelect,
  });

  final List<StudyGroup> groups;
  final StudyGroup? selected;
  final bool horizontal;
  final ValueChanged<StudyGroup> onSelect;

  Widget _item(BuildContext context, StudyGroup g) {
    final active = g.id == selected?.id;
    return Pressable(
      selected: active,
      onPressed: () => onSelect(g),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: active ? context.palette.faint : null,
          borderRadius: const BorderRadius.all(Radius.circular(6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              g.name,
              maxLines: horizontal ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: active ? context.text.titleSmall : context.text.bodyMedium,
            ),
            Text(
              g.capacity > 0
                  ? '${g.memberCount} of ${g.capacity} members'
                  : '${g.memberCount} members',
              style: context.text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (horizontal) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            for (final g in groups)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: _item(context, g),
                ),
              ),
          ],
        ),
      );
    }
    return ColoredBox(
      color: context.palette.surface,
      child: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(10, 14, 10, 8),
            child: SectionHeader('Groups'),
          ),
          for (final g in groups)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: _item(context, g),
            ),
        ],
      ),
    );
  }
}
