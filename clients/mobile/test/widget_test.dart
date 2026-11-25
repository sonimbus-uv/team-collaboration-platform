import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/auth/auth-api-client.dart';
import 'package:mobile/data/auth/auth-repository.dart';
import 'package:mobile/main.dart';

class _Repository extends Fake implements AuthRepository {
  final response = Completer<AuthSession>();
  int calls = 0;
  @override
  Future<AuthSession> login({required String email, required String password}) {
    expect(email, 'user@example.com');
    expect(password, ' password ');
    calls++;
    return response.future;
  }
}

void main() {
  for (final accepted in [false, true]) {
    testWidgets('Login handles accepted=$accepted', (tester) async {
      final repository = _Repository();
      await tester.pumpWidget(SonimbusApp(authRepository: repository));
      final button = find.widgetWithText(ElevatedButton, 'Iniciar sesión');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(find.text('Todos los campos son obligatorios'), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField).first,
        ' user@example.com ',
      );
      await tester.enterText(find.byType(TextFormField).last, ' password ');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(
        tester
            .widget<ElevatedButton>(find.byType(ElevatedButton).first)
            .onPressed,
        isNull,
      );
      expect(repository.calls, 1);
      if (accepted) {
        repository.response.complete(
          AuthSession(
            accessToken: 'access',
            refreshToken: 'refresh',
            accessExpiresIn: const Duration(minutes: 1),
            sessionExpiresAt: DateTime.utc(2030),
            sessionId: 'session',
            accountId: 'account',
          ),
        );
      } else {
        repository.response.completeError(
          const LoginException(LoginFailure.invalidCredentials),
        );
      }
      await tester.pumpAndSettle();
      expect(
        find.byType(TextFormField),
        accepted ? findsNothing : findsNWidgets(2),
      );
      if (!accepted)
        expect(find.text('Correo o contraseña incorrectos'), findsOneWidget);
    });
  }
}
