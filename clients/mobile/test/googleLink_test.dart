import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/ViewModels/profile/profileViewModel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final scenario in ['fresh', 'stale', 'conflict', 'already linked', 'not allowed']) {
    test('profile Google connection: $scenario', () async {
      FlutterSecureStorage.setMockInitialValues({});
      var linked = scenario == 'already linked';
      var recent = scenario != 'stale';
      var exchanges = 0;
      var opens = 0;
      final client = MockClient((req) async {
        final action = req.url.path.replaceFirst('/api/v1/auth/', '');
        if (action != 'login' && action != 'google/exchange')
          expect(req.headers['authorization'], 'Bearer access');
        if (action == 'connections') {
          expect(req.method, 'GET');
          return http.Response(
            jsonEncode({
              'connections': linked
                  ? [
                      {
                        'provider': 'google',
                        'provider_email': 'test@example.com',
                        'linked_at': '2030-01-01T00:00:00Z',
                      },
                    ]
                  : [],
            }),
            200,
          );
        }
        final body = jsonDecode(req.body);
        switch (action) {
          case 'login':
            return http.Response(
              jsonEncode({
                'access_token': 'access',
                'refresh_token': 'refresh',
                'access_expires_in': 900,
                'session_expires_at': '2035-01-01T00:00:00Z',
                'sid': 'original',
                'account_id': 'original-account',
                'token_type': 'Bearer',
              }),
              200,
            );
          case 'reauthenticate':
            if (body['password'] != 'correct')
              return http.Response(
                '{"type":"/problems/invalid-credentials"}',
                401,
              );
            recent = true;
            return http.Response('', 204);
          case 'google/link-attempts':
            expect(
              body.keys,
              unorderedEquals(['redirect_target', 'code_challenge']),
            );
            expect(body['redirect_target'], 'mobile');
            if (!recent)
              return http.Response(
                '{"type":"/problems/reauthentication-required"}',
                401,
              );
            return http.Response(
              jsonEncode({
                'attempt_id': 'id',
                'attempt_secret': 'secret',
                'authorization_url': 'https://example.test/api/v1/auth/google/authorize?ticket=test',
              }),
              201,
            );
          case 'google/exchange':
            exchanges++;
            expect(req.headers['x-auth-attempt-secret'], 'secret');
            expect(body['completion_code'], 'completed');
            if (scenario == 'conflict')
              return http.Response(
                '{"type":"/problems/identity-already-linked"}',
                409,
              );
            if (scenario == 'not allowed')
              return http.Response(
                '{"type":"/problems/account-not-allowed"}',
                403,
              );
            linked = true;
            return http.Response('', 204);
          default:
            fail(action);
        }
      });
      addTearDown(client.close);
      final repo = AuthRepository(
        AuthApiClient(
          baseUrl: Uri.parse('https://example.test'),
          client: client,
        ),
        googleBrowser: (_) async {
          opens++;
          return 'sonimbus://auth/google?attempt_id=id&completion_code=completed';
        },
      );
      final session = await repo.login(
        email: 'person@example.test',
        password: 'current',
      );
      final vm = ProfileViewModel(repo);
      addTearDown(vm.dispose);
      await vm.loadConnections();
      expect(vm.connectionsLoaded, true);
      await vm.linkGoogle();
      if (scenario == 'stale') {
        expect(vm.needsPassword, true);
        expect(opens, 0);
        await vm.linkGoogle(password: 'wrong');
        expect(vm.connectionMessage, contains('incorrecta'));
        await vm.linkGoogle(password: 'correct');
      }
      expect(exchanges, scenario == 'already linked' ? 0 : 1);
      expect(opens, exchanges);
      if (scenario == 'conflict') {
        expect(vm.connection, isNull);
        expect(vm.connectionMessage, contains('otra cuenta'));
      } else if (scenario == 'not allowed') {
        expect(vm.connection, isNull);
        expect(vm.connectionMessage, contains('no está habilitada'));
      } else {
        expect(vm.connection?.email, 'test@example.com');
      }
      expect(await repo.restoreSession(), same(session));
    });
  }
}
