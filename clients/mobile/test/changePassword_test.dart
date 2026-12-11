import 'package:mobile/data/core/userChannelRepository.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/main.dart';

class _Channel extends Fake implements UserChannelRepository {
  @override
  Stream<UserChannelEvent> get events => const Stream.empty();
  @override
  void setSession(AuthSession? session) {}
}

void main() {
  for (final finalStatus in [204, 401]) {
    testWidgets(
      'profile renews session and handles password change $finalStatus',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        var now = DateTime.utc(2030);
        var changes = 0;
        var refreshes = 0;
        final client = MockClient((req) async {
          if (req.method == 'GET') {
            return req.url.path.endsWith('/contact-email')
                ? http.Response(
                    '{"contact_email":null,"contact_email_verified":false,"pending_contact_email":null}',
                    200,
                  )
                : http.Response('{"display_name":"Ana","avatar_id":null}', 200);
          }
          final body = jsonDecode(req.body);
          if (req.url.path.endsWith('/change-password')) {
            expect(req.method, 'POST');
            expect(req.headers['authorization'], 'Bearer access1');
            expect(body, {
              'current_password': changes == 0 ? 'wrong' : 'Current123!',
              'new_password': 'Replacement123!',
            });
            changes++;
            if (changes == 1)
              return http.Response(
                '{"type":"/problems/invalid-current-password"}',
                400,
              );
            return http.Response('', finalStatus);
          }
          if (req.url.path.endsWith('/refresh')) {
            expect(body, {'refresh_token': 'refresh0'});
            refreshes++;
          }
          return http.Response(
            jsonEncode({
              'access_token': 'access$refreshes',
              'refresh_token': 'refresh$refreshes',
              'token_type': 'Bearer',
              'access_expires_in': 60,
              'session_expires_at': '2030-01-02T00:00:00Z',
              'sid': 'session',
              'account_id': 'account',
            }),
            200,
          );
        });
        addTearDown(client.close);
        final api = AuthApiClient(
          baseUrl: Uri.parse('https://example.test'),
          client: client,
        );
        final repo = AuthRepository(api, clock: () => now);
        await repo.login(email: 'a@example.test', password: 'Current123!');
        now = now.add(const Duration(minutes: 2));
        await tester.pumpWidget(
          SonimbusApp(authRepository: repo, userChannel: _Channel()),
        );
        final nav = tester.state<NavigatorState>(find.byType(Navigator));
        nav.pushNamed('/profile');
        await tester.pumpAndSettle();
        final changePassword = find.text('Cambiar contraseña');
        await tester.ensureVisible(changePassword);
        await tester.tap(changePassword);
        await tester.pumpAndSettle();
        final fields = find.byWidgetPredicate(
          (w) => w is TextField && w.obscureText,
        );
        final button = find.text('Actualizar contraseña');
        expect(fields, findsNWidgets(3));
        Future<void> submit() async {
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
        }

        await tester.enterText(fields.at(0), 'wrong');
        await tester.enterText(fields.at(1), 'Replacement123!');
        await tester.enterText(fields.at(2), 'different');
        await submit();
        final error = find.text('Las contraseñas no coinciden.').hitTestable();
        expect(error, findsOneWidget);
        expect(
          tester.getTopLeft(error).dy,
          lessThan(tester.getTopLeft(fields.first).dy),
        );
        expect(changes, 0);
        await tester.enterText(fields.at(2), 'Replacement123!');
        await submit();
        expect(
          find.text('La contraseña actual es incorrecta.'),
          findsOneWidget,
        );
        await tester.enterText(fields.at(0), 'Current123!');
        await submit();
        expect(changes, 2);
        expect(refreshes, 1);
        expect(
          find.widgetWithText(ElevatedButton, 'Iniciar sesión'),
          findsOneWidget,
        );
        expect(nav.canPop(), isFalse);
        expect(await repo.restoreSession(), isNull);
        expect(await AuthRepository(api).restoreSession(), isNull);
      },
    );
  }
}
