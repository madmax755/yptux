import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../settings/account_groups.dart';
import '../settings/google_dialog.dart';
import '../theme/palette.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _obscure = true;
  bool _viaGoogle = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _submit() {
    final auth = context.read<AuthController>();
    final email = _email.text.trim();
    if (auth.phase == AuthPhase.signingIn) return;
    if (email.isEmpty || _password.text.isEmpty) return;
    setState(() => _viaGoogle = false);
    TextInput.finishAutofillContext();
    unawaited(_signIn(auth, email));
  }

  /// The fields are disabled while signing in, which drops focus. After a
  /// failure, put it back with the password selected, ready to be retyped.
  Future<void> _signIn(AuthController auth, String email) async {
    await auth.signIn(email, _password.text);
    if (!mounted || auth.phase != AuthPhase.signedOut) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _passwordFocus.requestFocus();
      _password.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _password.text.length,
      );
    });
  }

  void _google() {
    final auth = context.read<AuthController>();
    if (!auth.googleConfigured) {
      unawaited(showGoogleDialog(context));
      return;
    }
    setState(() => _viaGoogle = true);
    unawaited(auth.signInWithGoogle());
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final busy = auth.phase == AuthPhase.signingIn;
    final waiting = busy && _viaGoogle;
    final error = auth.error;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Wordmark(),
                  const SizedBox(height: 4),
                  Text(
                    'Sign in with your YPT account.',
                    style: context.text.bodySmall,
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _email,
                    autofocus: true,
                    enabled: !busy,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'Email'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _password,
                    focusNode: _passwordFocus,
                    enabled: !busy,
                    obscureText: _obscure,
                    autofillHints: const [AutofillHints.password],
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: 'Password',
                      suffixIcon: IconButton(
                        tooltip: _obscure ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: context.text.bodyMedium!.copyWith(
                          color: context.palette.danger,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : _submit,
                    child: Text(busy && !waiting ? 'Signing in…' : 'Sign in'),
                  ),
                  const SizedBox(height: 8),
                  if (waiting) ...[
                    const LinearProgressIndicator(
                      semanticsLabel: 'Waiting for the browser',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Finish signing in in your browser.',
                      textAlign: TextAlign.center,
                      style: context.text.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: auth.cancelGoogle,
                      child: const Text('Cancel'),
                    ),
                  ] else
                    OutlinedButton(
                      onPressed: busy ? null : _google,
                      child: const Text('Continue with Google'),
                    ),
                  const SizedBox(height: 24),
                  Text(
                    unofficialNotice,
                    textAlign: TextAlign.center,
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    label: 'yptux',
    excludeSemantics: true,
    child: Row(
      children: [
        Container(width: 6, height: 26, color: context.palette.accent),
        const SizedBox(width: 10),
        Text('yptux', style: context.text.displaySmall),
      ],
    ),
  );
}
