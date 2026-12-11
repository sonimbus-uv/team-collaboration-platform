import '../../utilities/app_errors.dart';

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'registrationAttempt.dart';

typedef AuthProfile = ({String? displayName, String? avatarId});

typedef ContactEmail = ({String? email, bool verified, String? pending});

enum LoginFailure { invalidCredentials, connection, invalidResponse, server }

class LoginException implements Exception {
  const LoginException(this.reason, {this.statusCode, this.problem});

  final LoginFailure reason;
  final int? statusCode;
  final String? problem;

  bool get unavailable =>
      reason == LoginFailure.connection ||
      (statusCode != null && statusCode! >= 500);
}

class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.accessExpiresIn,
    required this.sessionExpiresAt,
    required this.sessionId,
    required this.accountId,
  });

  final String accessToken;
  final String refreshToken;
  final Duration accessExpiresIn;
  final DateTime sessionExpiresAt;
  final String sessionId;
  final String accountId;

  factory AuthSession.fromJson(Object? json) {
    if (json
        case {
          'access_token': String access,
          'refresh_token': String refresh,
          'token_type': 'Bearer',
          'access_expires_in': int seconds,
          'session_expires_at': String expiry,
          'sid': String sid,
          'account_id': String account,
        }
        when access.isNotEmpty &&
            refresh.isNotEmpty &&
            sid.isNotEmpty &&
            account.isNotEmpty &&
            seconds > 0 &&
            seconds <= 900) {
      return AuthSession(
        accessToken: access,
        refreshToken: refresh,
        accessExpiresIn: Duration(seconds: seconds),
        sessionExpiresAt: DateTime.parse(expiry),
        sessionId: sid,
        accountId: account,
      );
    }
    throw const FormatException('Invalid session response');
  }
}

class AuthApiClient {
  AuthApiClient({required Uri baseUrl, required http.Client client})
    : _baseUrl = baseUrl,
      _client = client;

  final Uri _baseUrl;
  final http.Client _client;

  Future<void> checkAvailability() async {
    await _checked(
      _client.get(_baseUrl.resolve('/health')),
      200,
      timeout: const Duration(seconds: 5),
    );
  }

  String get sessionStorageKey =>
      'sonimbus.auth.refresh.v2.${base64Url.encode(utf8.encode(_baseUrl.origin))}';

  Future<AuthSession> login({
    required String email,
    required String password,
  }) => _request('login', {
    'email': email,
    'password': password,
    'client_type': 'mobile',
  });

  Future<({String id, String secret, Uri url})> startGoogleSignIn(
    String challenge, {
    String? linkAccessToken,
  }) async {
    final response = await _post(
      linkAccessToken == null ? 'google/attempts' : 'google/link-attempts',
      {
        if (linkAccessToken == null) 'client_type': 'mobile',
        'redirect_target': 'mobile',
        'code_challenge': challenge,
      },
      201,
      accessToken: linkAccessToken,
    );
    if (_json(response) case {
      'attempt_id': String id,
      'attempt_secret': String secret,
      'authorization_url': String location,
    }) {
      final url = Uri.tryParse(location);
      const configured = String.fromEnvironment('AUTH_GOOGLE_ORIGIN');
      final origin = configured.isNotEmpty
          ? Uri.parse(configured)
          : (_baseUrl.scheme == 'https'
                ? _baseUrl
                : Uri.parse('https://localhost:8443'));
      if (id.isNotEmpty &&
          secret.isNotEmpty &&
          url != null &&
          url.scheme == 'https' &&
          url.userInfo.isEmpty &&
          !url.hasFragment &&
          url.origin == origin.origin &&
          url.path == '/api/v1/auth/google/authorize') {
        return (id: id, secret: secret, url: url);
      }
    }
    throw const LoginException(LoginFailure.invalidResponse);
  }

  Future<AuthSession> exchangeGoogleSignIn(
    String id,
    String secret,
    String completion,
    String verifier,
  ) async {
    final response = await _post(
      'google/exchange',
      {
        'attempt_id': id,
        'completion_code': completion,
        'code_verifier': verifier,
      },
      200,
      attemptSecret: secret,
    );
    try {
      return AuthSession.fromJson(_json(response));
    } on FormatException catch (failure, stack) {
      _invalidResponse(failure, stack);
    }
  }

  Future<void> exchangeGoogleLink(
    String id,
    String secret,
    String completion,
    String verifier,
  ) async {
    await _post(
      'google/exchange',
      {
        'attempt_id': id,
        'completion_code': completion,
        'code_verifier': verifier,
      },
      204,
      attemptSecret: secret,
    );
  }

  Future<void> reauthenticate(String token, String password) async {
    await _post(
      'reauthenticate',
      {'password': password},
      204,
      accessToken: token,
    );
  }

  Future<ContactEmail> contactEmail(String token) async {
    final response = await _checked(
      _client.get(
        _baseUrl.resolve('/api/v1/auth/contact-email'),
        headers: {'Authorization': 'Bearer $token'},
      ),
      200,
    );
    if (_json(response)
        case {
          'contact_email': String? email,
          'contact_email_verified': bool verified,
          'pending_contact_email': String? pending,
        }
        when !verified || email != null) {
      return (email: email, verified: verified, pending: pending);
    }
    throw const LoginException(LoginFailure.invalidResponse);
  }

  String _contactAttempt(http.Response response) {
    if (_json(response) case {'verification_attempt_id': String id}
        when id.isNotEmpty)
      return id;
    throw const LoginException(LoginFailure.invalidResponse);
  }

  Future<String?> requestContactCode(String token, String email) async {
    final response = await _post(
      'contact-email/verification-attempts',
      {'email': email},
      202,
      accessToken: token,
      alternateStatus: 204,
    );
    return response.statusCode == 204 ? null : _contactAttempt(response);
  }

  Future<String> resendContactCode(String token, String id) async =>
      _contactAttempt(
        await _post(
          'contact-email/verification-resends',
          {'verification_attempt_id': id},
          202,
          accessToken: token,
        ),
      );
  Future<void> verifyContact(String token, String id, String code) async {
    await _post(
      'contact-email/verify',
      {'verification_attempt_id': id, 'code': code},
      204,
      accessToken: token,
    );
  }

  Future<({String? email})?> googleConnection(String token) async {
    final response = await _checked(
      _client.get(
        _baseUrl.resolve('/api/v1/auth/connections'),
        headers: {'Authorization': 'Bearer $token'},
      ),
      200,
    );
    if (_json(response) case {'connections': List entries}) {
      for (final entry in entries) {
        if (entry case {'provider': 'google', 'provider_email': String? email})
          return (email: email);
        if (entry is! Map ||
            entry['provider'] is! String ||
            entry['provider'] == 'google')
          throw const LoginException(LoginFailure.invalidResponse);
      }
      return null;
    }
    throw const LoginException(LoginFailure.invalidResponse);
  }

  Future<AuthSession> refresh(String token) =>
      _request('refresh', {'refresh_token': token});

  Future<AuthSession> _request(
    String action,
    Map<String, String> payload,
  ) async {
    final response = await _post(action, payload, 200);
    try {
      return AuthSession.fromJson(jsonDecode(utf8.decode(response.bodyBytes)));
    } on FormatException catch (failure, stack) {
      _invalidResponse(failure, stack);
    }
  }

  Future<RegistrationAttempt> register(String email, String password) async =>
      _attempt(
        await _post('register', {'email': email, 'password': password}, 201),
        email,
      );

  Future<RegistrationAttempt> resendVerification(
    RegistrationAttempt attempt,
  ) async => _attempt(
    await _post('resend-verification', {
      'registration_attempt_id': attempt.id,
    }, 202),
    attempt.email,
  );

  Never _invalidResponse(FormatException failure, StackTrace stack) {
    AppErrors.record('auth.decode', failure, stack);
    Error.throwWithStackTrace(
      const LoginException(LoginFailure.invalidResponse),
      stack,
    );
  }

  Object? _json(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException catch (failure, stack) {
      _invalidResponse(failure, stack);
    }
  }

  RegistrationAttempt _attempt(http.Response response, String email) {
    if (_json(response) case {
      'registration_attempt_id': String id,
      'expires_at': String expiry,
      'verification_email_sent': bool sent,
    }) {
      final expiresAt = DateTime.tryParse(expiry);
      if (id.isNotEmpty && expiresAt != null)
        return RegistrationAttempt(id, email, expiresAt, sent);
    }
    throw const LoginException(LoginFailure.invalidResponse);
  }

  Future<void> verifyEmail(String id, String code) async {
    final response = await _post('verify-email', {
      'registration_attempt_id': id,
      'code': code,
    }, 200);
    if (_json(response) case {'email_verified': true}) return;
    throw const LoginException(LoginFailure.invalidResponse);
  }

  Future<String> requestRecovery(String email) async {
    final response = await _post('forgot-password', {'email': email}, 202);
    if (_json(response) case {'recovery_attempt_id': String id}
        when id.isNotEmpty)
      return id;
    throw const LoginException(LoginFailure.invalidResponse);
  }

  Future<void> resetPassword(
    String attemptId,
    String code,
    String password,
  ) async {
    await _post('reset-password', {
      'recovery_attempt_id': attemptId,
      'code': code,
      'new_password': password,
    }, 204);
  }

  Future<void> changePassword(
    String accessToken,
    String current,
    String replacement,
  ) async {
    await _post(
      'change-password',
      {'current_password': current, 'new_password': replacement},
      204,
      accessToken: accessToken,
    );
  }

  Future<void> logout(String token) async {
    await _post('logout', {'refresh_token': token}, 204);
  }

  Future<AuthProfile> profile(String token) async {
    final response = await _checked(
      _client.get(
        _baseUrl.resolve('/api/v1/auth/profile'),
        headers: {'Authorization': 'Bearer $token'},
      ),
      200,
    );
    return _profile(response);
  }

  Future<AuthProfile> updateProfile(
    String token,
    String name,
    String? avatar,
  ) async {
    final response = await _checked(
      _client.put(
        _baseUrl.resolve('/api/v1/auth/profile'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'display_name': name, 'avatar_id': avatar}),
      ),
      200,
    );
    return _profile(response);
  }

  AuthProfile _profile(http.Response response) => switch (_json(response)) {
    {'display_name': String? name, 'avatar_id': String? avatar} => (
      displayName: name,
      avatarId: avatar,
    ),
    _ => throw const LoginException(LoginFailure.invalidResponse),
  };

  Future<http.Response> _post(
    String action,
    Map<String, String> payload,
    int expectedStatus, {
    String? accessToken,
    String? attemptSecret,
    int? alternateStatus,
  }) async {
    return _checked(
      _client.post(
        _baseUrl.resolve('/api/v1/auth/$action'),
        headers: {
          'Content-Type': 'application/json',
          if (attemptSecret != null) 'X-Auth-Attempt-Secret': attemptSecret,
          if (accessToken != null) 'Authorization': 'Bearer $accessToken',
        },
        body: jsonEncode(payload),
      ),
      expectedStatus,
      alternateStatus: alternateStatus,
    );
  }

  Future<http.Response> _checked(
    Future<http.Response> request,
    int expectedStatus, {
    int? alternateStatus,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final http.Response response;
    try {
      response = await request.timeout(timeout);
    } on http.ClientException catch (failure, stack) {
      AppErrors.record('auth.http', failure, stack);
      throw const LoginException(LoginFailure.connection);
    } on TimeoutException catch (failure, stack) {
      AppErrors.record('auth.http', failure, stack);
      throw const LoginException(LoginFailure.connection);
    }
    if (response.statusCode != expectedStatus &&
        response.statusCode != alternateStatus) {
      String? problem;
      try {
        if (jsonDecode(utf8.decode(response.bodyBytes)) case {
          'type': String type,
        })
          problem = type;
      } on FormatException {
        // The gateway may return a response without a JSON problem document.
      }
      if (response.statusCode >= 500) {
        AppErrors.record(
          'auth.http-response',
          LoginException(LoginFailure.server, statusCode: response.statusCode),
          StackTrace.current,
        );
      }
      throw LoginException(
        response.statusCode == 401
            ? LoginFailure.invalidCredentials
            : LoginFailure.server,
        statusCode: response.statusCode,
        problem: problem,
      );
    }
    return response;
  }
}
