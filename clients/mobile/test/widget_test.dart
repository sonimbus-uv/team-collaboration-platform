import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/main.dart';

class _Repository extends Fake implements AuthRepository {
  final response = Completer<AuthSession>();
  int calls = 0;
  int logoutCalls = 0;
  final ended = StreamController<void>.broadcast();
  @override
  Stream<AuthSession?> get sessionChanges => const Stream.empty();
  @override
  Stream<void> get sessionEnded => ended.stream;
  AuthSession? restored;

  @override
  Future<AuthSession?> restoreSession() async => restored;

  @override
  Future<AuthProfile> profile() async => (displayName: 'Ana', avatarId: 'sun');

  @override
  Future<void> logout() async {
    logoutCalls++;
    ended.add(null);
  }

  @override
  Future<AuthSession> login({required String email, required String password}) {
    expect(email, 'user@example.com');
    expect(password, ' password ');
    calls++;
    return response.future;
  }
}

void main() {
  testWidgets('opens the main screen when a saved session is restored', (tester) async {
    final repository = _Repository()..restored = AuthSession(
      accessToken: 'access',
      refreshToken: 'refresh',
      accessExpiresIn: const Duration(minutes: 1),
      sessionExpiresAt: DateTime.utc(2030),
      sessionId: 'session',
      accountId: 'account',
    );
    await tester.pumpWidget(SonimbusApp(authRepository: repository));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ElevatedButton, 'Iniciar sesión'), findsNothing);
    expect(repository.calls, 0);
  });

  testWidgets('confirmed logout removes protected routes', (tester) async {
    final repository = _Repository();
    await tester.pumpWidget(SonimbusApp(authRepository: repository));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/main-menu');
    await tester.pumpAndSettle();
    navigator.pushNamed('/profile');
    await tester.pumpAndSettle();
    final logout = find.text('Cerrar sesión');
    await tester.ensureVisible(logout);
    await tester.tap(logout);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(repository.logoutCalls, 0);
    await tester.tap(logout);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: logout),
    );
    await tester.pumpAndSettle();
    expect(repository.logoutCalls, 1);
    expect(
      find.widgetWithText(ElevatedButton, 'Iniciar sesión'),
      findsOneWidget,
    );
    expect(navigator.canPop(), isFalse);
  });

  for (final accepted in [false, true]) {
    testWidgets('Login handles accepted=$accepted', (tester) async {
      final repository = _Repository();
      await tester.pumpWidget(SonimbusApp(authRepository: repository));
      await tester.pumpAndSettle();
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
