import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/auth-api-client.dart';

void main() {
  final origin = Uri.parse('https://example.test');
  Future<AuthSession> login(
    Future<http.Response> Function(http.Request) handler,
  ) {
    final client = MockClient(handler);
    addTearDown(client.close);
    return AuthApiClient(
      baseUrl: origin,
      client: client,
    ).login(email: 'test@example.test', password: 'password');
  }

  test('sends mobile credentials and reads session', () async {
    final session = await login((request) async {
      expect(request.method, 'POST');
      expect(request.url, origin.resolve('/api/v1/auth/login'));
      expect(jsonDecode(request.body), {
        'email': 'test@example.test',
        'password': 'password',
        'client_type': 'mobile',
      });
      return http.Response(
        jsonEncode({
          'token_type': 'Bearer',
          'access_token': 'access',
          'refresh_token': 'refresh',
          'access_expires_in': 900,
          'session_expires_at': '2030-01-01T00:00:00Z',
          'sid': '087137be-e8fe-41e8-843c-395940af4465',
          'account_id': '8bf62d74-dc56-4521-990d-b97502564f14',
        }),
        200,
      );
    });
    expect(session.refreshToken, 'refresh');
    expect(session.accessExpiresIn, const Duration(minutes: 15));
  });

  for (final entry in {
    401: LoginFailure.invalidCredentials,
    503: LoginFailure.server,
    200: LoginFailure.invalidResponse,
  }.entries) {
    test('handles HTTP ${entry.key} without a session', () async {
      await expectLater(
        login((_) async => http.Response('{}', entry.key)),
        throwsA(
          isA<LoginException>().having((e) => e.reason, 'reason', entry.value),
        ),
      );
    });
  }

  test('distinguishes connection failure', () async {
    await expectLater(
      login((_) async => throw http.ClientException('offline')),
      throwsA(
        isA<LoginException>().having(
          (e) => e.reason,
          'reason',
          LoginFailure.connection,
        ),
      ),
    );
  });
}
