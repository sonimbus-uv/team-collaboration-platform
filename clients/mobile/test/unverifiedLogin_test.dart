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
  late List<String> actions;
  late AuthRepository repo;

  void open() {
    FlutterSecureStorage.setMockInitialValues({});
    actions = [];
    final client = MockClient((request) async {
      final action = request.url.pathSegments.last;
      actions.add(action);
      final body = jsonDecode(request.body);
      switch (action) {
        case 'login':
          return http.Response('{"type":"/problems/invalid-credentials"}', 401);
        case 'verify-email':
          return body['code'] == '01234567'
              ? http.Response('{"email_verified":true}', 200)
              : http.Response('{}', 400);
        default:
          return http.Response(
            jsonEncode({
              'registration_attempt_id': action == 'register'
                  ? 'first'
                  : 'second',
              'expires_at': '2999-01-01T00:00:00Z',
              'verification_email_sent': action != 'register',
            }),
            action == 'register' ? 201 : 202,
          );
      }
    });
    addTearDown(client.close);
    repo = AuthRepository(
      AuthApiClient(baseUrl: Uri.parse('https://example.test'), client: client),
    );
  }

  Future<void> failLogin(WidgetTester tester, String email) async {
    await tester.pumpWidget(SonimbusApp(authRepository: repo));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), email);
    await tester.enterText(find.byType(TextFormField).at(1), 'WrongPass1!');
    final submit = find.widgetWithText(ElevatedButton, 'Iniciar sesión');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'a rejected login offers verification and resumes the stored attempt',
    (tester) async {
      open();
      await repo.register('person@example.test', 'TestPass123!');
      await failLogin(tester, 'Person@Example.test');

      final link = find.byKey(const Key('verify-account-link'));
      expect(link, findsOneWidget);
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();

      expect(find.text('Verificar cuenta'), findsWidgets);
      await tester.enterText(find.byType(TextField), '01234567');
      await tester.tap(find.text('Verificar cuenta').last);
      await tester.pumpAndSettle();

      expect(
        find.text('Cuenta verificada. Ya puedes iniciar sesión.'),
        findsOneWidget,
      );
      expect(actions, ['register', 'login', 'verify-email']);
      expect(await repo.pendingVerification('person@example.test'), isNull);
    },
  );

  testWidgets(
    'without a stored attempt the link opens registration with the email',
    (tester) async {
      open();
      await failLogin(tester, 'other@example.test');

      final link = find.byKey(const Key('verify-account-link'));
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();

      expect(find.text('other@example.test'), findsOneWidget);
      expect(actions, ['login']);
    },
  );

  test('an expired attempt is discarded', () async {
    var now = DateTime.utc(2030);
    final expiring = AuthRepository(
      AuthApiClient(
        baseUrl: Uri.parse('https://example.test'),
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'registration_attempt_id': 'a',
              'expires_at': '2030-01-01T00:10:00Z',
              'verification_email_sent': true,
            }),
            201,
          ),
        ),
      ),
      clock: () => now,
    );
    await expiring.register('person@example.test', 'TestPass123!');
    expect(
      await expiring.pendingVerification('person@example.test'),
      isNotNull,
    );
    expect(await expiring.pendingVerification('else@example.test'), isNull);
    now = now.add(const Duration(minutes: 11));
    expect(await expiring.pendingVerification('person@example.test'), isNull);
  });
}
