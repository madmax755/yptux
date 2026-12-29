import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';

/// Collects the user's own Google OAuth client.
Future<void> showGoogleDialog(BuildContext context) {
  final auth = context.read<AuthController>();
  return showDialog<void>(
    context: context,
    builder: (context) => _GoogleDialog(auth),
  );
}

class _GoogleDialog extends StatefulWidget {
  const _GoogleDialog(this.auth);

  final AuthController auth;

  @override
  State<_GoogleDialog> createState() => _GoogleDialogState();
}

class _GoogleDialogState extends State<_GoogleDialog> {
  static const _steps = [
    'Open console.cloud.google.com and pick or create a project.',
    'Under APIs and services, Credentials, choose Create credentials, then '
        'OAuth client ID.',
    'Pick the application type Desktop app.',
    'Paste the two values here.',
  ];

  final _id = TextEditingController();
  final _secret = TextEditingController();

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  void _save() {
    final id = _id.text.trim();
    final secret = _secret.text.trim();
    if (id.isEmpty || secret.isEmpty) return;
    unawaited(widget.auth.configureGoogle(clientId: id, clientSecret: secret));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Set up Google sign-in'),
    scrollable: true,
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'yptux ships without a Google client, so you create your own.',
          ),
          const SizedBox(height: 8),
          for (final (i, step) in _steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 20, child: Text('${i + 1}.')),
                  Expanded(child: Text(step)),
                ],
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _id,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Client ID'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _secret,
            obscureText: true,
            onSubmitted: (_) => _save(),
            decoration: const InputDecoration(labelText: 'Client secret'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}
