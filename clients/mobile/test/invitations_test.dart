import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/data/files/channel_files_api.dart';

class Session extends Fake implements AuthSession {
  @override
  String get accessToken => 'test-access';
}

class Repository extends Fake implements AuthRepository {
  @override
  Future<AuthSession?> restoreSession() async => Session();
}

void main() {
  final origin = Uri.parse('https://localhost:8443');
  ChannelFilesApi api(Future<http.Response> Function(http.Request) respond) =>
      ChannelFilesApi(
        Repository(),
        MockClient((request) {
          expect(request.headers['Authorization'], 'Bearer test-access');
          return respond(request);
        }),
        origin,
        origin,
      );

  test(
    'create, list, revoke and leave use the Core membership routes',
    () async {
      final requests = <http.Request>[];
      final client = api((request) async {
        requests.add(request);
        return switch (request.method) {
          'POST' => http.Response('{"data":{"id":"i","code":"aBc"}}', 201),
          'GET' => http.Response('{"data":[]}', 200),
          _ => http.Response('', 204),
        };
      });
      expect((await client.createInvitation('g', 86400, null))['code'], 'aBc');
      expect(await client.invitations('g'), isEmpty);
      await client.revokeInvitation('g', 'i');
      await client.leaveGroup('g');
      expect(requests.map((r) => '${r.method} ${r.url.path}'), [
        'POST /api/v1/groups/g/invitations',
        'GET /api/v1/groups/g/invitations',
        'DELETE /api/v1/groups/g/invitations/i',
        'DELETE /api/v1/groups/g/members/me',
      ]);
      expect(jsonDecode(requests.first.body), {
        'expires_in': 86400,
        'max_uses': null,
      });
    },
  );

  for (final status in [200, 201]) {
    test('join accepts HTTP $status and sends the code only in JSON', () async {
      final client = api((request) async {
        expect(request.url, origin.resolve('/api/v1/invitations/join'));
        expect(request.method, 'POST');
        expect(jsonDecode(request.body), {'code': 'aBc'});
        return http.Response('{"data":{"id":"g"}}', status);
      });
      expect((await client.joinGroup('aBc'))['id'], 'g');
    });
  }

  test('revoked code and last administrator have distinct errors', () async {
    final client = api((r) async {
      final joining = r.method == 'POST';
      return http.Response(
        jsonEncode({
          'type': joining
              ? '/problems/invitation-invalid'
              : '/problems/last-admin',
        }),
        joining ? 422 : 409,
        headers: {'content-type': 'application/problem+json'},
      );
    });
    await expectLater(
      client.joinGroup('old'),
      throwsA(
        isA<FilesFailure>().having(
          (e) => e.message,
          'detail',
          contains('revocado'),
        ),
      ),
    );
    await expectLater(
      client.leaveGroup('g'),
      throwsA(
        isA<FilesFailure>().having(
          (e) => e.message,
          'detail',
          contains('administrador'),
        ),
      ),
    );
  });
}
