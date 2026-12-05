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
  testWidgets('request, retry resend, and reset with the latest attempt', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    var requests = 0;
    var resets = 0;
    final client = MockClient((request) async {
      final body = jsonDecode(request.body);
      expect(request.method, 'POST');
      if (request.url.path == '/api/v1/auth/forgot-password') {
        expect(body, {'email': 'person@example.test'});
        requests++;
        if (requests == 2) return http.Response('{}', 429);
        return http.Response(
          jsonEncode({
            'recovery_attempt_id': 'attempt-$requests',
            'expires_at': '2030-01-01T00:00:00Z',
            'message': 'Accepted',
          }),
          202,
        );
      }
      expect(request.url.path, '/api/v1/auth/reset-password');
      expect(body, {
        'recovery_attempt_id': 'attempt-3',
        'code': resets == 0 ? '12345678' : '01234567',
        'new_password': 'NewPass123!',
      });
      resets++;
      if (resets == 1)
        return http.Response('{"type":"/problems/invalid-recovery-code"}', 400);
      return http.Response('', 204);
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      SonimbusApp(
        authRepository: AuthRepository(
          AuthApiClient(
            baseUrl: Uri.parse('https://example.test'),
            client: client,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('¿Olvidaste tu contraseña?');
    await tap('Enviar código');
    expect(requests, 0);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, ' person@example.test ');
    await tap('Enviar código');
    expect(fields, findsNWidgets(3));
    await tap('Reenviar código');
    expect(
      find.text('Demasiados intentos. Inténtalo más tarde.'),
      findsOneWidget,
    );
    await tap('Reenviar código');
    await tester.enterText(fields.at(0), '123');
    await tap('Restablecer contraseña');
    expect(resets, 0);
    await tester.enterText(fields.at(0), '12345678');
    await tester.enterText(fields.at(1), 'NewPass123!');
    await tester.enterText(fields.at(2), 'other');
    await tap('Restablecer contraseña');
    expect(find.text('Las contraseñas no coinciden.'), findsOneWidget);
    expect(resets, 0);
    await tester.enterText(fields.at(2), 'NewPass123!');
    await tap('Restablecer contraseña');
    expect(find.text('El código es incorrecto o ha caducado.'), findsOneWidget);
    await tester.enterText(fields.at(0), '');
    await tester.enterText(fields.at(0), '0a12 34567-89');
    await tap('Restablecer contraseña');
    expect(resets, 2);
    expect(
      find.widgetWithText(ElevatedButton, 'Iniciar sesión'),
      findsOneWidget,
    );
  });
}
