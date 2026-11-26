import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/auth-api-client.dart';
import 'package:mobile/data/auth/auth-repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime now;
  late List<String> requests;
  late int status;
  late AuthApiClient api;
  AuthRepository open() => AuthRepository(api, clock: () => now);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    now = DateTime.utc(2030);
    status = 200;
    requests = [];
    final client = MockClient((req) async {
      final body = jsonDecode(req.body);
      requests.add(
        req.url.path.endsWith('/login')
            ? 'login'
            : body['refresh_token'] as String,
      );
      if (req.url.path == '/api/v1/auth/logout') {
        expect(req.method, 'POST');
        expect(body.keys, ['refresh_token']);
        return http.Response('', status);
      }
      final n = requests.length;
      return http.Response(
        jsonEncode({
          'access_token': 'access$n',
          'refresh_token': 'refresh$n',
          'token_type': 'Bearer',
          'access_expires_in': 60,
          'session_expires_at': '2030-01-02T00:00:00Z',
          'sid': 'session',
          'account_id': 'account',
        }),
        status,
      );
    });
    addTearDown(client.close);
    api = AuthApiClient(
      baseUrl: Uri.parse('https://example.test'),
      client: client,
    );
  });

  test('restores after restart and serializes concurrent renewals', () async {
    final first = open();
    expect(await first.restoreSession(), isNull);
    await first.login(email: 'user@example.test', password: 'password');
    await first.restoreSession();
    final restarted = open();
    await restarted.restoreSession();
    now = now.add(const Duration(minutes: 1));
    final sessions = await Future.wait([
      restarted.restoreSession(),
      restarted.restoreSession(),
    ]);
    expect(requests, ['login', 'refresh1', 'refresh2']);
    expect(sessions.map((s) => s?.accessToken), ['access3', 'access3']);
  });

  test(
    'logout retries failed revocation and clears stored and cached sessions',
    () async {
      final repo = open();
      await repo.login(email: 'user@example.test', password: 'password');
      status = 503;
      await expectLater(repo.logout(), throwsA(isA<LoginException>()));
      status = 204;
      await repo.logout();
      expect(await repo.restoreSession(), isNull);
      expect(await open().restoreSession(), isNull);
      expect(requests, ['login', 'refresh1', 'refresh1']);
    },
  );

  for (final code in [401, 429, 500, 503]) {
    test('handles refresh status $code across restart', () async {
      await open().login(email: 'user@example.test', password: 'password');
      status = code;
      if (code == 401) {
        expect(await open().restoreSession(), isNull);
      } else {
        await expectLater(
          open().restoreSession(),
          throwsA(isA<LoginException>()),
        );
      }
      status = 200;
      final session = await open().restoreSession();
      expect(session != null, code == 429 || code == 503);
    });
  }
}
