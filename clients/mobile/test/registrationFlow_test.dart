import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/main.dart';

void main() {
  testWidgets(
    'register, resend, reject an invalid code and verify before login',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final actions = <String>[];
      final client = MockClient((request) async {
        final action = request.url.pathSegments.last;
        actions.add(action);
        final body = jsonDecode(request.body);
        expect(request.method, 'POST');
        if (action == 'verify-email') {
          expect(body['registration_attempt_id'], 'second');
          return body['code'] == '01234567'
              ? http.Response('{"email_verified":true}', 200)
              : http.Response('{}', 400);
        }
        if (action == 'register') {
          expect(body, {
            'email': 'person@example.test',
            'password': 'TestPass123!',
          });
        } else {
          expect(action, 'resend-verification');
          expect(body, {'registration_attempt_id': 'first'});
        }
        return http.Response(
          jsonEncode({
            'registration_attempt_id': action == 'register'
                ? 'first'
                : 'second',
            'expires_at': '2030-01-01T00:00:00Z',
            'verification_email_sent': action != 'register',
          }),
          action == 'register' ? 201 : 202,
        );
      });
      addTearDown(client.close);
      final repo = AuthRepository(
        AuthApiClient(
          baseUrl: Uri.parse('https://example.test'),
          client: client,
        ),
      );
      await tester.pumpWidget(SonimbusApp(authRepository: repo));
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Crear cuenta');
      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(3));
      await tester.enterText(fields.at(0), 'person@example.test');
      await tester.enterText(fields.at(1), 'TestPass123!');
      await tester.enterText(fields.at(2), 'wrong');
      await tap('Crear cuenta');
      expect(find.text('Las contraseñas no coinciden.'), findsOneWidget);
      expect(actions, isEmpty);
      await tester.enterText(fields.at(2), 'TestPass123!');
      await tap('Crear cuenta');
      expect(
        find.text('No se pudo enviar el código. Solicita un reenvío.'),
        findsOneWidget,
      );
      await tap('Reenviar correo');
      await tester.enterText(find.byType(TextField), '11111111');
      await tap('Verificar cuenta');
      expect(
        find.text('El código es incorrecto o ha caducado.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), '');
      await tester.enterText(find.byType(TextField), '0a12 34567-89');
      await tap('Verificar cuenta');
      expect(
        find.widgetWithText(ElevatedButton, 'Iniciar sesión'),
        findsOneWidget,
      );
      expect(actions, [
        'register',
        'resend-verification',
        'verify-email',
        'verify-email',
      ]);
    },
  );
}
