import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yptux/state/controllers.dart';

import 'support/harness.dart';

Finder _field(String label) => find.widgetWithText(TextField, label);

void main() {
  Harness signedOut() => Harness()..auth.phase = AuthPhase.signedOut;

  testWidgets('Enter submits and the error is shown', (tester) async {
    final h = signedOut();
    await h.pump(tester);
    await tester.enterText(_field('Email'), 'robin@example.org');
    await tester.enterText(_field('Password'), 'not-it');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(h.auth.calls, ['signIn robin@example.org']);
    expect(find.text('Wrong email or password.'), findsOneWidget);
  });

  testWidgets('the password can be revealed', (tester) async {
    final h = signedOut();
    await h.pump(tester);
    bool obscured() => tester.widget<TextField>(_field('Password')).obscureText;
    expect(obscured(), isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pumpAndSettle();
    expect(obscured(), isFalse);
  });

  testWidgets('Google without a client explains setup', (tester) async {
    final h = signedOut();
    await h.pump(tester);
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Desktop app'), findsOneWidget);

    await tester.enterText(_field('Client ID'), 'abc');
    await tester.enterText(_field('Client secret'), 'xyz');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(h.auth.calls, ['configureGoogle abc']);
  });

  testWidgets('waiting for the browser can be cancelled', (tester) async {
    final h = signedOut()..auth.googleConfigured = true;
    await h.pump(tester);
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    expect(find.text('Finish signing in in your browser.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(h.auth.calls, ['google', 'cancelGoogle']);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('restoring shows progress', (tester) async {
    final h = Harness()..auth.phase = AuthPhase.restoring;
    await tester.pumpWidget(h.app);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
