import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/ypt_api.dart';
import '../platform/platform_services.dart';
import '../storage/codecs.dart';
import '../storage/json_store.dart';
import 'controllers.dart';
import 'google_oauth.dart';

class AuthControllerImpl extends AuthController {
  AuthControllerImpl({
    required this.api,
    required this._secrets,
    required JsonStore accountCache,
    required this._googleConfig,
    GoogleOAuth? google,
    Map<String, String>? environment,
  }) : _cache = accountCache,
       _google = google ?? GoogleOAuth(),
       _env = environment ?? Platform.environment;

  static const _tokenKey = 'token';
  static const _firstRetry = Duration(seconds: 15);
  static const _lastRetry = Duration(minutes: 5);

  final YptApi api;
  final SecretStore _secrets;
  final JsonStore _cache;
  final JsonStore _googleConfig;
  final GoogleOAuth _google;
  final Map<String, String> _env;

  /// Whether YPT answered the latest call.
  final ValueNotifier<bool> online = ValueNotifier(true);

  /// Set by the timer, so a running session is closed before the token goes.
  Future<void> Function()? beforeSignOut;

  AuthPhase _phase = AuthPhase.restoring;
  AccountSnapshot? _account;
  String? _error;
  ({String id, String secret})? _googleClient;
  Timer? _retry;
  Duration _retryDelay = _firstRetry;

  /// Changes whenever the login does, so late answers can be recognised.
  int _epoch = 0;
  bool _disposed = false;

  @override
  AuthPhase get phase => _phase;
  @override
  Profile? get profile => _account?.profile;
  @override
  String? get error => _error;
  @override
  bool get googleConfigured => _googleClient != null;

  AccountSnapshot? get account => _account;

  /// The account that new and queued study time belongs to.
  int? get userId => _phase == AuthPhase.signedIn ? _account?.profile.id : null;

  /// Every authenticated call goes through here: an auth rejection expires the
  /// login, and reachability is tracked.
  Future<T> guard<T>(Future<T> Function() call) async {
    final epoch = _epoch;
    try {
      final result = await call();
      if (epoch == _epoch && !_disposed) online.value = true;
      return result;
    } on YptException catch (e) {
      if (epoch == _epoch && !_disposed) {
        online.value = !e.isNetwork;
        if (e.isAuth) await _expire();
      }
      rethrow;
    }
  }

  @override
  Future<void> restore() async {
    await _loadGoogleClient();
    final String? token;
    try {
      token = await _secrets.read(_tokenKey);
    } catch (_) {
      _set(AuthPhase.signedOut, error: 'Could not read the saved login.');
      return;
    }
    if (token == null || token.isEmpty) {
      _set(AuthPhase.signedOut);
      return;
    }
    api.token = token;
    try {
      final json = await _cache.read();
      if (json != null) _account = decodeAccount(json);
    } catch (_) {
      // Unreadable cache: fetched again below.
    }
    // With cached data there is no reason to wait for the network.
    if (_account != null) _set(AuthPhase.signedIn);
    await refreshAccount();
    if (_phase == AuthPhase.restoring) _set(AuthPhase.signedIn, error: _error);
  }

  /// Keeps the cached account on any failure other than an auth rejection, and
  /// retries until one refresh has succeeded.
  Future<void> refreshAccount() async {
    final epoch = _epoch;
    _retry?.cancel();
    try {
      final fresh = await guard(api.account);
      if (epoch != _epoch || _disposed) return;
      _account = fresh;
      _error = null;
      _retryDelay = _firstRetry;
      _set(AuthPhase.signedIn);
      await _saveAccount();
    } on YptException catch (e) {
      if (epoch != _epoch || e.isAuth || _disposed) return;
      _error = e.message;
      _retry = Timer(_retryDelay, refreshAccount);
      final next = _retryDelay * 2;
      _retryDelay = next > _lastRetry ? _lastRetry : next;
      notifyListeners();
    }
  }

  Future<void> updateSubjects(List<Subject> subjects) async {
    final current = _account;
    if (current == null) return;
    _account = AccountSnapshot(
      profile: current.profile,
      subjects: subjects,
      today: current.today,
    );
    notifyListeners();
    await _saveAccount();
  }

  @override
  Future<void> signIn(String email, String password) =>
      _signIn(() => api.signIn(email, password));

  @override
  Future<void> signInWithGoogle() async {
    final client = _googleClient;
    if (client == null) {
      _set(_phase, error: 'Google sign-in is not set up yet.');
      return;
    }
    await _signIn(() async {
      final identity = await _google.authorize(
        clientId: client.id,
        clientSecret: client.secret,
      );
      return api.signInWithGoogle(
        subjectId: identity.subjectId,
        email: identity.email,
        accessToken: identity.accessToken,
      );
    });
  }

  @override
  void cancelGoogle() => _google.cancel();

  @override
  Future<void> configureGoogle({
    required String clientId,
    required String clientSecret,
  }) async {
    await _googleConfig.write({
      'clientId': clientId.trim(),
      'clientSecret': clientSecret.trim(),
    });
    await _loadGoogleClient();
    notifyListeners();
  }

  @override
  Future<void> signOut() async {
    await beforeSignOut?.call();
    await _forget();
  }

  Future<void> _signIn(Future<AuthResult> Function() attempt) async {
    if (_phase == AuthPhase.signingIn) return;
    final epoch = ++_epoch;
    _retry?.cancel();
    _set(AuthPhase.signingIn);
    try {
      final result = await attempt();
      if (epoch != _epoch || _disposed) return;
      api.token = result.token;
      _account = result.account;
      online.value = true;
      try {
        await _secrets.write(_tokenKey, result.token);
      } catch (_) {
        _error = 'The login could not be saved and will be lost on quit.';
      }
      await _saveAccount();
      _set(AuthPhase.signedIn, error: _error);
    } on YptException catch (e) {
      if (epoch == _epoch) _set(AuthPhase.signedOut, error: e.message);
    } on OAuthException catch (e) {
      if (epoch == _epoch) {
        _set(AuthPhase.signedOut, error: e.cancelled ? null : e.message);
      }
    } catch (_) {
      if (epoch == _epoch) {
        _set(AuthPhase.signedOut, error: 'Sign-in failed.');
      }
    }
  }

  Future<void> _expire() => _forget('Your session expired. Sign in again.');

  Future<void> _forget([String? reason]) async {
    _epoch++;
    _retry?.cancel();
    api.token = null;
    _account = null;
    _set(AuthPhase.signedOut, error: reason);
    try {
      await _secrets.delete(_tokenKey);
      await _cache.delete();
    } catch (_) {
      _set(_phase, error: 'The saved login could not be removed.');
    }
  }

  Future<void> _saveAccount() async {
    final current = _account;
    if (current == null) return;
    try {
      await _cache.write(encodeAccount(current));
    } catch (_) {
      // Only costs the offline start its cached data.
    }
  }

  Future<void> _loadGoogleClient() async {
    var id = _env['YPTUX_GOOGLE_CLIENT_ID'] ?? '';
    var secret = _env['YPTUX_GOOGLE_CLIENT_SECRET'] ?? '';
    if (id.isEmpty) {
      try {
        final stored = await _googleConfig.read();
        id = stored?['clientId'] as String? ?? '';
        secret = stored?['clientSecret'] as String? ?? '';
      } catch (_) {
        // Treated as not configured.
      }
    }
    _googleClient = id.isEmpty ? null : (id: id, secret: secret);
  }

  void _set(AuthPhase phase, {String? error}) {
    if (_disposed) return;
    _phase = phase;
    _error = error;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _google.cancel();
    online.dispose();
    super.dispose();
  }
}
