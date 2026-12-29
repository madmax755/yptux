import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yptux/state/google_oauth.dart';

void main() {
  Future<String> get(Uri url) async {
    final response = await http.get(url);
    return '${response.statusCode} ${response.body}';
  }

  Uri redirect(Uri auth, Map<String, String> query) =>
      Uri.parse(auth.queryParameters['redirect_uri']!)
          .replace(path: '/', queryParameters: query);

  final claims = base64Url.encode(
    utf8.encode(jsonEncode({'sub': '123', 'email': 'a@example.com'})),
  );

  test('completes a PKCE round trip over loopback', () async {
    late Uri auth;
    late Map<String, String> form;
    final pages = <String>[];
    final oauth = GoogleOAuth(
      client: MockClient((request) async {
        form = request.bodyFields;
        return http.Response(
          jsonEncode({'id_token': 'h.$claims.s', 'access_token': 'at'}),
          200,
        );
      }),
      openBrowser: (url) async {
        auth = url;
        pages
          ..add(await get(redirect(url, {'code': 'bad', 'state': 'forged'})))
          ..add(
            await get(
              redirect(url, {
                'code': 'good',
                'state': url.queryParameters['state']!,
              }),
            ),
          );
      },
    );

    final identity = await oauth.authorize(clientId: 'id', clientSecret: 's');

    expect(identity.subjectId, '123');
    expect(identity.email, 'a@example.com');
    expect(identity.accessToken, 'at');
    expect(auth.queryParameters['code_challenge_method'], 'S256');
    expect(
      auth.queryParameters['code_challenge'],
      base64Url
          .encode(sha256.convert(ascii.encode(form['code_verifier']!)).bytes)
          .replaceAll('=', ''),
    );
    expect(Uri.parse(form['redirect_uri']!).host, '127.0.0.1');
    expect(form['code'], 'good');
    expect(pages.first, startsWith('404'));
    expect(pages.last, contains('You can close this tab.'));
  });

  Matcher oauthError({bool cancelled = false}) => throwsA(
    isA<OAuthException>().having((e) => e.cancelled, 'cancelled', cancelled),
  );

  test('can be cancelled', () async {
    late GoogleOAuth oauth;
    oauth = GoogleOAuth(openBrowser: (_) async => oauth.cancel());
    await expectLater(
      oauth.authorize(clientId: 'id', clientSecret: 's'),
      oauthError(cancelled: true),
    );
  });

  test('times out and closes the port', () async {
    late Uri auth;
    final oauth = GoogleOAuth(
      openBrowser: (url) async => auth = url,
      timeout: const Duration(milliseconds: 50),
    );
    await expectLater(
      oauth.authorize(clientId: 'id', clientSecret: 's'),
      oauthError(),
    );
    await expectLater(get(redirect(auth, {})), throwsException);
  });

  test('reports a refusal and a failed exchange', () async {
    Future<void> answer(Uri url, Map<String, String> query) async {
      await get(
        redirect(url, {...query, 'state': url.queryParameters['state']!}),
      );
    }

    await expectLater(
      GoogleOAuth(openBrowser: (url) => answer(url, {'error': 'access_denied'}))
          .authorize(clientId: 'id', clientSecret: 's'),
      oauthError(),
    );
    await expectLater(
      GoogleOAuth(
        client: MockClient((_) async => http.Response('{}', 400)),
        openBrowser: (url) => answer(url, {'code': 'c'}),
      ).authorize(clientId: 'id', clientSecret: 's'),
      oauthError(),
    );
  });
}
