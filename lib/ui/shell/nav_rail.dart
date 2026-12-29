import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../settings/shortcuts_dialog.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import 'pages.dart';

class NavRail extends StatelessWidget {
  const NavRail({super.key, required this.page, required this.onPage});

  final AppPage page;
  final ValueChanged<AppPage> onPage;

  @override
  Widget build(BuildContext context) {
    final running = context.select<TimerController, bool>(
      (t) => t.phase == TimerPhase.running,
    );
    return ColoredBox(
      color: context.palette.surface,
      child: FocusTraversalGroup(
        child: SizedBox(
          width: 72,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Column(
              children: [
                // Scrolls only if the window is shorter than the app allows,
                // as it briefly is while leaving the mini player.
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final (index, item) in AppPage.values.indexed)
                          _RailItem(
                            item: item,
                            shortcut: 'Ctrl+${index + 1}',
                            selected: item == page,
                            live: running && item == AppPage.timer,
                            onPressed: () => onPage(item),
                          ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Mini player (Ctrl+M)',
                  onPressed: () =>
                      unawaited(context.read<WindowController>().setMini(true)),
                  icon: const Icon(Icons.picture_in_picture_alt_outlined),
                ),
                IconButton(
                  tooltip: 'Keyboard shortcuts (F1)',
                  onPressed: () => unawaited(showShortcutsDialog(context)),
                  icon: const Icon(Icons.keyboard_outlined),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.item,
    required this.shortcut,
    required this.selected,
    required this.live,
    required this.onPressed,
  });

  final AppPage item;
  final String shortcut;
  final bool selected;
  final bool live;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = selected ? p.ink : p.muted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: '${item.label} ($shortcut)',
        excludeFromSemantics: true,
        child: Pressable(
          label: live ? '${item.label}, timer running' : item.label,
          selected: selected,
          onPressed: onPressed,
          child: Ink(
            width: 60,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: selected ? p.faint : null,
              borderRadius: const BorderRadius.all(Radius.circular(6)),
            ),
            child: Column(
              children: [
                Badge(
                  isLabelVisible: live,
                  smallSize: 7,
                  backgroundColor: p.accent,
                  child: Icon(item.icon, size: 20, color: color),
                ),
                const SizedBox(height: 4),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.15),
                  style: context.text.labelSmall!.copyWith(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
