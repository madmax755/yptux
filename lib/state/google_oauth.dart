import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

class GoogleIdentity {
  const GoogleIdentity({
    required this.subjectId,
    required this.email,
    required this.accessToken,
  });

  final String subjectId;
  final String email;
  final String accessToken;
}

/// [message] is safe to show.
class OAuthException implements Exception {
  const OAuthException(this.message, {this.cancelled = false});

  final String message;
  final bool cancelled;

  @override
  String toString() => 'OAuthException($message)';
}

/// The installed-app flow: PKCE with a loopback redirect.
class GoogleOAuth {
  GoogleOAuth({
    http.Client? client,
    Future<void> Function(Uri url)? openBrowser,
    this.timeout = const Duration(minutes: 3),
  }) : _client = client ?? http.Client(),
       _openBrowser = openBrowser ?? _xdgOpen;

  final http.Client _client;
  final Future<void> Function(Uri) _openBrowser;
  final Duration timeout;
  Completer<String>? _code;

  Future<GoogleIdentity> authorize({
    required String clientId,
    required String clientSecret,
  }) async {
    cancel();
    final code = _code = Completer<String>();
    // The listener below is only attached once the browser has been opened.
    code.future.ignore();
    final verifier = _random();
    final state = _random();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${server.port}';
    server.listen((request) => _answer(request, state, code));
    try {
      await _openBrowser(
        Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
          'client_id': clientId,
          'redirect_uri': redirect,
          'response_type': 'code',
          'scope': 'openid email profile',
          'code_challenge': base64Url
              .encode(sha256.convert(ascii.encode(verifier)).bytes)
              .replaceAll('=', ''),
          'code_challenge_method': 'S256',
          'state': state,
          'prompt': 'select_account',
        }),
      );
      final received = await code.future.timeout(
        timeout,
        onTimeout: () =>
            throw const OAuthException('Google sign-in timed out.'),
      );
      return await _exchange({
        'client_id': clientId,
        'client_secret': clientSecret,
        'code': received,
        'code_verifier': verifier,
        'grant_type': 'authorization_code',
        'redirect_uri': redirect,
      });
    } finally {
      await server.close();
    }
  }

  void cancel() {
    final code = _code;
    if (code != null && !code.isCompleted) {
      code.completeError(
        const OAuthException('Google sign-in was cancelled.', cancelled: true),
      );
    }
  }

  Future<void> _answer(
    HttpRequest request,
    String state,
    Completer<String> code,
  ) async {
    final query = request.uri.queryParameters;
    // Anything on this machine can reach the port, so a request without our
    // state is turned away without ending the wait.
    final ours = request.uri.path == '/' && query['state'] == state;
    request.response
      ..statusCode = ours ? HttpStatus.ok : HttpStatus.notFound
      ..headers.contentType = ContentType.html
      ..write(
        '<!DOCTYPE html><meta charset="utf-8"><title>yptux</title>'
        '<p>You can close this tab.</p>',
      );
    await request.response.close();
    if (!ours || code.isCompleted) return;
    final value = query['code'];
    if (value != null && value.isNotEmpty) {
      code.complete(value);
    } else {
      code.completeError(const OAuthException('Google sign-in was refused.'));
    }
  }

  Future<GoogleIdentity> _exchange(Map<String, String> form) async {
    const failed = OAuthException('Google did not accept the sign-in.');
    try {
      final response = await _client
          .post(Uri.https('oauth2.googleapis.com', '/token'), body: form)
          .timeout(const Duration(seconds: 30));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200) throw failed;
      final payload = (body['id_token'] as String).split('.')[1];
      final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(payload))),
      ) as Map<String, dynamic>;
      return GoogleIdentity(
        subjectId: claims['sub'] as String,
        email: claims['email'] as String,
        accessToken: body['access_token'] as String,
      );
    } on OAuthException {
      rethrow;
    } catch (_) {
      // The details could quote the request, which holds secrets.
      throw failed;
    }
  }

  static String _random() {
    final random = Random.secure();
    return base64Url
        .encode(List.generate(48, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  static Future<void> _xdgOpen(Uri url) async {
    try {
      await Process.start('xdg-open', [
        url.toString(),
      ], mode: ProcessStartMode.detached);
    } on ProcessException {
      throw const OAuthException('Could not open a web browser.');
    }
  }
}
