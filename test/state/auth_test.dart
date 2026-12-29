import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/data/ypt_api.dart';
import 'package:yptux/state/controllers.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

void main() {
  fakeTest('signs in and stores the token only as a secret', (h) {
    h.secrets.values.clear();
    h.boot();
    expect(h.auth.phase, AuthPhase.signedOut);
    h.auth.signIn('a@example.com', 'pw');
    h.flush();

    expect(h.auth.phase, AuthPhase.signedIn);
    expect(h.secrets.values, {'token': 'token-7'});
    expect(h.api.token, 'token-7');
    expect(h.accountStore.text, isNot(contains('token-7')));
    expect(h.auth.profile!.nickname, 'Sam');
  });

  fakeTest('a refused sign-in shows why', (h) {
    h.secrets.values.clear();
    h.boot();
    h.api.failures['signIn'] = [rejectedError];
    h.auth.signIn('a@example.com', 'pw');
    h.flush();
    expect(h.auth.phase, AuthPhase.signedOut);
    expect(h.auth.error, 'no');
  });

  fakeTest('offline restore keeps the login and refreshes later', (h) {
    h.boot();
    h.api
      ..offline = true
      ..subjects = [maths];
    h.boot();

    expect(h.auth.phase, AuthPhase.signedIn);
    expect(h.timer.subjects, hasLength(2));
    expect(h.secrets.values, isNotEmpty);

    h.api.offline = false;
    h.elapse(seconds(15));
    expect(h.timer.subjects, hasLength(1));
    expect(h.auth.error, isNull);
  });

  fakeTest('offline restore without a cache stays signed in', (h) {
    h.api.offline = true;
    h.boot();
    expect(h.auth.phase, AuthPhase.signedIn);
    expect(h.auth.profile, isNull);
    h.api.offline = false;
    h.elapse(seconds(15));
    expect(h.auth.profile, isNotNull);
    expect(h.timer.subjects, hasLength(2));
  });

  fakeTest('an auth rejection on restore deletes the token', (h) {
    h.boot();
    h.api.failures['account'] = [authError];
    h.boot();
    expect(h.auth.phase, AuthPhase.signedOut);
    expect(h.secrets.values, isEmpty);
    expect(h.api.token, isNull);
  });

  for (final YptException error in [protocolError, rejectedError]) {
    fakeTest('a ${error.kind.name} error keeps the token', (h) {
      h.boot();
      h.api.failures['account'] = [error];
      h.boot();
      expect(h.auth.phase, AuthPhase.signedIn);
      expect(h.secrets.values, isNotEmpty);
    });
  }

  fakeTest('a token rejected at launch queues the running session', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(5));
    h.api.failures['account'] = [authError];
    final gate = h.api.gates['account'] = Completer<void>();
    h.boot();
    expect(h.timer.phase, TimerPhase.running);
    h.api.gates.clear();
    gate.complete();
    h.flush();
    expect(h.auth.phase, AuthPhase.signedOut);
    expect(h.timer.phase, TimerPhase.idle);

    h.auth.signIn('a@example.com', 'pw');
    h.flush();
    expect(h.serverTotal, minutes(5));
    expect(h.api.active, isNull);
  });

  fakeTest('a token rejected without cached data leaves the session', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(5));
    h.accountStore.text = null;
    h.api.failures['account'] = [authError];
    h.boot();
    expect(h.auth.phase, AuthPhase.signedOut);

    h.auth.signIn('a@example.com', 'pw');
    h.flush();
    expect(h.timer.phase, TimerPhase.running);
    expect(h.timer.elapsed, minutes(5));
  });

  fakeTest('sign out offline keeps the slice queued', (h) {
    h.boot();
    h.timer.start(maths);
    h.elapse(minutes(5));
    h.api.offline = true;
    h.auth.signOut();
    h.flush();
    expect(h.auth.phase, AuthPhase.signedOut);
    expect(h.queueStore.json!['slices'], hasLength(1));
  });

  fakeTest('knows whether Google is configured', (h) {
    h.boot();
    expect(h.auth.googleConfigured, false);
    h.auth.configureGoogle(clientId: ' id ', clientSecret: 'secret');
    h.flush();
    expect(h.auth.googleConfigured, true);
    expect(h.googleStore.json, {'clientId': 'id', 'clientSecret': 'secret'});
  });
}
