import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/auth-api-client.dart';
import 'package:mobile/data/auth/auth-repository.dart';
import 'package:mobile/ui/profile/contact-email.dart';

void main() {
  for (final scenario in ['verified', 'pending', 'already verified']) {
    testWidgets('contact email: $scenario', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      var verified = scenario == 'verified';
      var sends = 0, resends = 0, checks = 0;
      final client = MockClient((req) async {
        final route = req.url.path.replaceFirst('/api/v1/auth/', '');
        if (route == 'login')
          return http.Response(
            jsonEncode({
              'access_token': 'access',
              'refresh_token': 'refresh',
              'access_expires_in': 900,
              'session_expires_at': '2035-01-01T00:00:00Z',
              'sid': 's',
              'account_id': 'a',
              'token_type': 'Bearer',
            }),
            200,
          );
        expect(req.headers['authorization'], 'Bearer access');
        if (route == 'contact-email') {
          expect(req.method, 'GET');
          return http.Response(
            jsonEncode({
              'contact_email_verified': verified,
              'contact_email': verified ? 'person@example.test' : null,
              'pending_contact_email': verified ? null : 'person@example.test',
            }),
            200,
          );
        }
        expect(req.method, 'POST');
        final body = jsonDecode(req.body);
        switch (route) {
          case 'contact-email/verification-attempts':
            sends++;
            expect(body, {'email': 'person@example.test'});
            if (scenario == 'already verified') {
              verified = true;
              return http.Response('', 204);
            }
            return http.Response(
              '{"verification_attempt_id":"one","expires_at":"2035-01-01T00:00:00Z"}',
              202,
            );
          case 'contact-email/verification-resends':
            resends++;
            expect(body, {'verification_attempt_id': 'one'});
            return http.Response(
              '{"verification_attempt_id":"one","expires_at":"2035-01-01T00:00:00Z"}',
              202,
            );
          case 'contact-email/verify':
            checks++;
            expect(body['verification_attempt_id'], 'one');
            if (body['code'] != '01234567')
              return http.Response(
                '{"type":"/problems/invalid-verification-code"}',
                400,
              );
            verified = true;
            return http.Response('', 204);
          default:
            fail(route);
        }
      });
      addTearDown(client.close);
      final repo = AuthRepository(
        AuthApiClient(
          baseUrl: Uri.parse('https://example.test'),
          client: client,
        ),
      );
      await repo.login(email: 'user@example.test', password: 'password');
      await tester.pumpWidget(
        MaterialApp(home: ContactEmailScreen(repository: repo)),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      if (!verified) await tap('Enviar código');
      if (scenario == 'pending') {
        await tap('Reenviar código');
        await tester.enterText(find.byType(TextField), '123');
        await tap('Verificar correo');
        expect(checks, 0);
        await tester.enterText(find.byType(TextField), '11111111');
        await tap('Verificar correo');
        expect(
          find.text('El código es incorrecto o ha caducado.'),
          findsOneWidget,
        );
        await tester.enterText(find.byType(TextField), '01234567');
        await tap('Verificar correo');
      }
      expect(find.text('Verificado'), findsOneWidget);
      expect(find.text('person@example.test'), findsOneWidget);
      expect(find.text('Enviar código'), findsNothing);
      expect(sends, scenario == 'verified' ? 0 : 1);
      expect(resends, scenario == 'pending' ? 1 : 0);
      expect(checks, scenario == 'pending' ? 2 : 0);
    });
  }
}
