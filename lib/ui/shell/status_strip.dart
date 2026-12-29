import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../theme/palette.dart';

/// Shown only when something has not reached YPT.
class StatusStrip extends StatelessWidget {
  const StatusStrip({super.key, required this.onReview});

  final VoidCallback onReview;

  static String sessions(int n) => n == 1 ? '1 session' : '$n sessions';

  @override
  Widget build(BuildContext context) {
    final (online, pending, stuck, syncing) = context
        .select<SyncController, (bool, int, int, bool)>(
          (s) => (s.online, s.pending, s.stuck, s.syncing),
        );
    if (online && pending == 0 && stuck == 0) return const SizedBox.shrink();

    final message = [
      if (!online) 'Offline.',
      if (stuck > 0) "${sessions(stuck)} couldn't be synced.",
      if (pending > 0) '${sessions(pending)} waiting to sync.',
      if (!online && pending == 0 && stuck == 0)
        'Study time is kept here until you reconnect.',
    ].join(' ');
    final p = context.palette;

    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.surface,
          border: Border(bottom: BorderSide(color: p.hairline)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 32),
            child: Row(
              children: [
                Icon(
                  stuck > 0
                      ? Icons.sync_problem
                      : online
                      ? Icons.sync
                      : Icons.cloud_off_outlined,
                  size: 16,
                  color: stuck > 0 ? p.danger : p.muted,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(message)),
                if (stuck > 0)
                  TextButton(onPressed: onReview, child: const Text('Review'))
                else if (pending > 0)
                  TextButton(
                    onPressed: syncing
                        ? null
                        : () => unawaited(
                            context.read<SyncController>().syncNow(),
                          ),
                    child: Text(syncing ? 'Syncing…' : 'Sync now'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
