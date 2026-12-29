import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../shell/status_strip.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';
import 'google_dialog.dart';
import 'setting_rows.dart';
import 'shortcuts_dialog.dart';

const appVersion = '0.1.0';
const unofficialNotice =
    'Unofficial app. Not affiliated with or endorsed by YPT.';

/// Sync state, login, shortcuts and about.
class AccountGroups extends StatelessWidget {
  const AccountGroups({super.key, required this.secretBackendLabel});

  final String secretBackendLabel;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _SyncGroup(),
      _AccountGroup(secretBackendLabel),
      const SettingsGroup(
        'Keyboard shortcuts',
        children: [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: ShortcutList(),
          ),
        ],
      ),
      SettingsGroup(
        'About',
        children: [
          SettingRow(
            'yptux $appVersion',
            detail: '$unofficialNotice Free software under the GPL, version 3.',
            control: OutlinedButton(
              onPressed: () => showLicensePage(
                context: context,
                applicationName: 'yptux',
                applicationVersion: appVersion,
                applicationLegalese: unofficialNotice,
              ),
              child: const Text('Licences'),
            ),
          ),
        ],
      ),
    ],
  );
}

class _SyncGroup extends StatelessWidget {
  const _SyncGroup();

  Future<void> _discard(BuildContext context) async {
    final sync = context.read<SyncController>();
    final lost = formatShort(sync.stuckTotal);
    final ok = await confirm(
      context,
      title: 'Discard ${StatusStrip.sessions(sync.stuck)}?',
      message:
          'YPT has refused this $lost of study time and never recorded it. '
          'Discarding deletes the only copy, and it cannot be recovered.',
      action: 'Discard',
    );
    if (ok) await sync.discardStuck();
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncController>();
    final summary = sync.pending == 0 && sync.stuck == 0
        ? 'Everything is saved to YPT.'
        : '${StatusStrip.sessions(sync.pending)} waiting to sync.';

    return SettingsGroup(
      'Sync',
      children: [
        SettingRow(
          sync.online ? 'Online' : 'Offline',
          detail: summary,
          control: OutlinedButton(
            onPressed: sync.syncing ? null : () => unawaited(sync.syncNow()),
            child: Text(sync.syncing ? 'Syncing…' : 'Sync now'),
          ),
        ),
        if (sync.stuck > 0)
          SettingRow(
            '${StatusStrip.sessions(sync.stuck)} stuck',
            detail: 'YPT keeps refusing these. Try syncing again first.',
            control: OutlinedButton(
              onPressed: () => unawaited(_discard(context)),
              child: Text(
                'Discard',
                style: TextStyle(color: context.palette.danger),
              ),
            ),
          ),
      ],
    );
  }
}

class _AccountGroup extends StatelessWidget {
  const _AccountGroup(this.secretBackendLabel);

  final String secretBackendLabel;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final profile = auth.profile;
    return SettingsGroup(
      'Account',
      children: [
        SettingRow(
          profile?.nickname ?? 'Signed in',
          detail: profile?.email.isEmpty ?? true ? null : profile!.email,
          control: OutlinedButton(
            onPressed: () async {
              final ok = await confirm(
                context,
                title: 'Sign out?',
                message:
                    'A running timer is stopped and saved first. '
                    'The saved login is then removed from this computer.',
                action: 'Sign out',
              );
              if (ok) await auth.signOut();
            },
            child: const Text('Sign out'),
          ),
        ),
        SettingRow('Login stored in', detail: secretBackendLabel),
        SettingRow(
          'Google sign-in',
          detail: auth.googleConfigured
              ? 'Using your OAuth client.'
              : 'Not set up.',
          control: OutlinedButton(
            onPressed: () => unawaited(showGoogleDialog(context)),
            child: Text(auth.googleConfigured ? 'Replace' : 'Set up'),
          ),
        ),
      ],
    );
  }
}
