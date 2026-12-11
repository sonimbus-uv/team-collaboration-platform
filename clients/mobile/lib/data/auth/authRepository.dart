import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../utilities/app_errors.dart';
import 'authApiClient.dart';
import 'googleSignIn.dart';
import 'registrationAttempt.dart';

enum SessionEndReason { ended, authUnavailable }

/// Share one instance across the app so refresh-token rotation is serialized.
class AuthRepository {
  AuthRepository(
    this._api, {
    FlutterSecureStorage storage = const FlutterSecureStorage(),
    DateTime Function()? clock,
    GoogleBrowser googleBrowser = openGoogleBrowser,
    this.availabilityInterval,
  }) : _google = GoogleSignInFlow(_api, googleBrowser),
       _storage = storage,
       _now = clock ?? DateTime.now;

  static const _legacyKey = 'sonimbus.auth.refresh.v1';
  final AuthApiClient _api;
  late final _key = _api.sessionStorageKey;
  late final _pendingKey = '$_key.pending';
  final GoogleSignInFlow _google;
  final FlutterSecureStorage _storage;
  final DateTime Function() _now;
  final Duration? availabilityInterval;
  Future<void> _pending = Future.value();
  late final _ended = StreamController<SessionEndReason>.broadcast(
    onListen: () {
      if (_session case final session?) _watchDeadline(session);
    },
    onCancel: () => _deadline?.cancel(),
  );
  final _changes = StreamController<AuthSession?>.broadcast(sync: true);
  Stream<AuthSession?> get sessionChanges => _changes.stream;

  Stream<SessionEndReason> get sessionEnded => _ended.stream;
  Timer? _deadline;
  Timer? _availabilityTimer;
  bool _checkingAvailability = false;
  AuthSession? _session;

  // Only rotate the credential that was actually rejected. Another request
  // may already have refreshed it or the user may have switched accounts.
  Future<void> checkRejectedToken(String token) => _serialize(() async {
    if (_session?.accessToken != token) return;
    _accessExpiresAt = _now();
    await _restoreSession();
  });

  void dispose() {
    _deadline?.cancel();
    _availabilityTimer?.cancel();
    _changes.close();
    _ended.close();
  }

  DateTime? _accessExpiresAt;

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<AuthSession> login({
    required String email,
    required String password,
  }) => _serialize(() async {
    final started = _now();
    final session = await _api.login(email: email, password: password);
    return _save(session, started);
  });

  Future<AuthSession> loginWithGoogle() => _serialize(() async {
    final session = await _google.signIn();
    return _save(session, _now());
  });

  Future<T> _withSession<T>(Future<T> Function(String token) action) =>
      _serialize(() async {
        final session = await _restoreSession();
        if (session == null)
          throw const LoginException(
            LoginFailure.invalidCredentials,
            statusCode: 401,
            problem: '/problems/invalid-access-token',
          );
        try {
          return await action(session.accessToken);
        } on LoginException catch (error) {
          if (error.unavailable) {
            await _clearSession(SessionEndReason.authUnavailable);
          } else if (error.statusCode == 401 &&
              error.problem == '/problems/invalid-access-token') {
            await _clearSession();
          }
          rethrow;
        }
      });

  Future<AuthProfile> profile() => _withSession(_api.profile);

  Future<AuthProfile> updateProfile(String name, String? avatar) =>
      _withSession((token) => _api.updateProfile(token, name, avatar));

  Future<ContactEmail> contactEmail() => _withSession(_api.contactEmail);
  Future<String?> requestContactCode(String email) =>
      _withSession((token) => _api.requestContactCode(token, email));
  Future<String> resendContactCode(String id) =>
      _withSession((token) => _api.resendContactCode(token, id));
  Future<void> verifyContact(String id, String code) =>
      _withSession((token) => _api.verifyContact(token, id, code));

  Future<({String? email})?> googleConnection() =>
      _withSession(_api.googleConnection);

  Future<void> linkGoogle({String? password}) => _withSession((token) async {
    if (password != null) await _api.reauthenticate(token, password);
    await _google.link(token);
  });

  Future<RegistrationAttempt> register(String email, String password) async {
    final attempt = await _api.register(email, password);
    await _rememberAttempt(attempt);
    return attempt;
  }

  Future<RegistrationAttempt> resendVerification(
    RegistrationAttempt attempt,
  ) async {
    final renewed = await _api.resendVerification(attempt);
    await _rememberAttempt(renewed);
    return renewed;
  }

  Future<void> verifyEmail(String id, String code) async {
    await _api.verifyEmail(id, code);
    if ((await _storedAttempt())?.id == id) await _forgetAttempt();
  }

  /// Auth answers a login for an unverified account with the same generic 401
  /// as a wrong password, so the only way back into verification is the
  /// attempt this device started and has not seen expire.
  Future<RegistrationAttempt?> pendingVerification(String email) async {
    final stored = await _storedAttempt();
    if (stored == null) return null;
    if (!_now().isBefore(stored.expiresAt)) {
      await _forgetAttempt();
      return null;
    }
    return stored.email.toLowerCase() == email.trim().toLowerCase()
        ? stored
        : null;
  }

  Future<RegistrationAttempt?> _storedAttempt() async {
    try {
      final raw = await _storage.read(key: _pendingKey);
      return raw == null ? null : RegistrationAttempt.fromJson(jsonDecode(raw));
    } on Exception {
      return null;
    }
  }

  Future<void> _rememberAttempt(RegistrationAttempt attempt) async {
    try {
      await _storage.write(
        key: _pendingKey,
        value: jsonEncode(attempt.toJson()),
      );
    } on Exception {
      return;
    }
  }

  Future<void> _forgetAttempt() async {
    try {
      await _storage.delete(key: _pendingKey);
    } on Exception {
      return;
    }
  }

  Future<String> requestRecovery(String email) => _api.requestRecovery(email);
  Future<void> resetPassword(String attemptId, String code, String password) =>
      _api.resetPassword(attemptId, code, password);

  Future<void> logout() => _serialize(() async {
    final token = _session?.refreshToken ?? await _storage.read(key: _key);
    if (token != null) {
      try {
        await _api.logout(token);
      } on LoginException catch (error) {
        if (error.statusCode != 401) rethrow;
      }
    }
    await _clearSession();
  });

  Future<void> _clearSession([
    SessionEndReason reason = SessionEndReason.ended,
  ]) async {
    _session = null;
    _accessExpiresAt = null;
    _deadline?.cancel();
    _availabilityTimer?.cancel();
    _availabilityTimer = null;
    if (!_changes.isClosed) _changes.add(null);
    try {
      await _storage.delete(key: _key);
    } finally {
      if (!_ended.isClosed) _ended.add(reason);
    }
  }

  Future<void> changePassword(String current, String replacement) =>
      _serialize(() async {
        final session = await _restoreSession();
        if (session == null)
          throw const LoginException(
            LoginFailure.invalidCredentials,
            statusCode: 401,
          );
        try {
          await _api.changePassword(session.accessToken, current, replacement);
        } on LoginException catch (error) {
          if (error.unavailable) {
            await _clearSession(SessionEndReason.authUnavailable);
          } else if (error.statusCode == 401) {
            await _clearSession();
          }
          rethrow;
        }
        await _clearSession();
      });

  /// Called on startup and before making authenticated requests.
  Future<AuthSession?> restoreSession() => _serialize(_restoreSession);

  Future<AuthSession?> _restoreSession() async {
    final current = _session;
    final now = _now();
    if (current != null &&
        now.isBefore(current.sessionExpiresAt) &&
        now.isBefore(_accessExpiresAt!)) {
      return current;
    }
    _session = null;
    if (current != null && !now.isBefore(current.sessionExpiresAt)) {
      await _clearSession();
      return null;
    }
    final token = await _storage.read(key: _key);
    if (token == null) {
      // Older entries did not record which Auth server issued them.
      await _storage.delete(key: _legacyKey);
      return null;
    }
    // Consume before sending: after a crash or timeout rotation may have committed.
    await _storage.delete(key: _key);
    try {
      final session = await _api.refresh(token);
      return await _save(session, now);
    } on LoginException catch (error) {
      if (error.statusCode == 401) {
        await _clearSession();
        return null;
      }
      if (error.statusCode == 429 ||
          (error.statusCode == 503 &&
              error.problem == '/problems/refresh-not-committed')) {
        await _storage.write(key: _key, value: token);
      } else {
        await _clearSession(
          error.unavailable
              ? SessionEndReason.authUnavailable
              : SessionEndReason.ended,
        );
      }
      rethrow;
    }
  }

  Future<AuthSession> _save(AuthSession session, DateTime started) async {
    await _storage.write(key: _key, value: session.refreshToken);
    _accessExpiresAt = started.add(session.accessExpiresIn);
    _session = session;
    if (!_changes.isClosed) _changes.add(session);
    _watchDeadline(session);
    final interval = availabilityInterval;
    if (interval != null && !_ended.isClosed) {
      _availabilityTimer ??= Timer.periodic(
        interval,
        (_) => checkAuthAvailability(),
      );
    }
    return session;
  }

  Future<void> checkAuthAvailability() async {
    final session = _session;
    if (session == null || _checkingAvailability || _ended.isClosed) return;
    _checkingAvailability = true;
    try {
      await _api.checkAvailability();
    } on LoginException catch (failure) {
      if (failure.unavailable) {
        try {
          await _serialize(() async {
            if (identical(_session, session) && !_ended.isClosed) {
              await _clearSession(SessionEndReason.authUnavailable);
            }
          });
        } catch (cleanupFailure, stack) {
          AppErrors.record('auth.health-clear-session', cleanupFailure, stack);
        }
      }
    } catch (failure, stack) {
      AppErrors.record('auth.health', failure, stack);
    } finally {
      _checkingAvailability = false;
    }
  }

  void _watchDeadline(AuthSession session) {
    _deadline?.cancel();
    if (!_ended.hasListener || _ended.isClosed) return;
    _deadline = Timer(session.sessionExpiresAt.difference(_now()), () {
      unawaited(
        _serialize(() async {
          if (_session == null || identical(_session, session))
            await _clearSession();
        }),
      );
    });
  }
}
