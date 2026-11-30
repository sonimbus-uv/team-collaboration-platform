import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/auth-api-client.dart';
import 'package:mobile/data/auth/auth-repository.dart';
import 'package:mobile/ViewModels/auth/loginViewModel.dart';
import 'package:mobile/ViewModels/auth/registerViewModel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final scenario in [
    'login',
    'register',
    'cancelled',
    'mismatch',
    'conflict',
    'origin',
  ]) {
    test('Google flow: $scenario', () async {
      FlutterSecureStorage.setMockInitialValues({});
      String? challenge;
      int exchanges = 0, opens = 0;
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        final data = jsonDecode(req.body);
        if (req.url.path.endsWith('/attempts')) {
          challenge = data['code_challenge'];
          expect(data, {
            'code_challenge': challenge,
            'client_type': 'mobile',
            'redirect_target': 'mobile',
          });
          return http.Response(
            jsonEncode({
              'attempt_id': 'attempt',
              'attempt_secret': 'secret',
              'authorization_url':
                  'https://${scenario == "origin" ? "other.test" : "example.test"}/api/v1/auth/google/authorize?ticket=t',
              'expires_at': '2030-01-01T00:00:00Z',
            }),
            201,
          );
        }
        exchanges++;
        expect(req.url.path, '/api/v1/auth/google/exchange');
        expect(req.headers['x-auth-attempt-secret'], 'secret');
        final verifier = data['code_verifier'] as String;
        expect(
          base64Url
              .encode(sha256.convert(ascii.encode(verifier)).bytes)
              .replaceAll('=', ''),
          challenge,
        );
        expect(data, {
          'attempt_id': 'attempt',
          'completion_code': 'completed',
          'code_verifier': verifier,
        });
        if (scenario == 'conflict')
          return http.Response(
            '{"type":"/problems/account-link-required"}',
            409,
          );
        return http.Response(
          jsonEncode({
            'token_type': 'Bearer',
            'access_token': 'access',
            'refresh_token': 'refresh',
            'sid': 's',
            'account_id': 'a',
            'access_expires_in': 60,
            'session_expires_at': '2035-01-01T00:00:00Z',
          }),
          200,
        );
      });
      addTearDown(client.close);
      final repo = AuthRepository(
        AuthApiClient(
          baseUrl: Uri.parse('https://example.test'),
          client: client,
        ),
        googleBrowser: (url) async {
          opens++;
          expect(url.queryParameters['ticket'], 't');
          if (scenario == 'cancelled')
            return 'sonimbus://auth/google?attempt_id=attempt&error=cancelled';
          return 'sonimbus://auth/google?attempt_id=${scenario == "mismatch" ? "wrong" : "attempt"}&completion_code=completed';
        },
      );
      final login = LoginViewModel(repo);
      final register = RegisterViewModel(repo);
      addTearDown(login.dispose);
      addTearDown(register.dispose);
      final ok = scenario == 'register'
          ? await register.loginWithGoogle()
          : await login.loginWithGoogle();
      expect(ok, scenario == 'login' || scenario == 'register');
      expect(opens, scenario == 'origin' ? 0 : 1);
      expect(exchanges, ok || scenario == 'conflict' ? 1 : 0);
      if (scenario == 'conflict')
        expect(login.errorMessage, contains('método habitual'));
      expect(
        (await repo.restoreSession())?.accessToken,
        ok ? 'access' : isNull,
      );
    });
  }
}
