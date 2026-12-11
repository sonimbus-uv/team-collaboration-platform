import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:mobile/ViewModels/files/sharedFilesViewModel.dart';
import 'package:mobile/ViewModels/reports/reportsViewModel.dart';
import 'package:mobile/ViewModels/shell/mainMenuViewModel.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/data/files/channel_files_api.dart';
import 'package:mobile/data/groups/groupApiClient.dart';
import 'package:mobile/data/groups/groupRepository.dart';
import 'package:mobile/data/reports/reportsApiClient.dart';
import 'package:mobile/data/reports/reportsRepository.dart';

class _LoopbackHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpServer gateway;
  late http.Client client;
  late Uri origin;
  late AuthApiClient api;
  late AuthRepository auth;
  late GroupRepository groups;
  late ChannelFilesApi files;
  late ReportsRepository reports;
  late Map<String, int> failures;
  late List<SessionEndReason> ended;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    failures = {};
    ended = [];
    gateway = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin = Uri.http('127.0.0.1:${gateway.port}');
    // The Flutter test binding replaces the default HttpClient with HTTP 400.
    client = IOClient(_LoopbackHttpOverrides().createHttpClient(null));
    api = AuthApiClient(baseUrl: origin, client: client);
    auth = AuthRepository(api);
    groups = GroupRepository(auth, GroupApiClient(client, origin));
    files = ChannelFilesApi(auth, client, origin, origin);
    reports = ReportsRepository(ReportsApiClient(client, origin, auth));
    final subscription = auth.sessionEnded.listen(ended.add);
    gateway.listen((request) async {
      await request.drain<void>();
      final path = request.uri.path;
      final response = request.response;
      response.headers.contentType = ContentType.json;
      if (failures[path] case final int status) {
        response.statusCode = status;
        await response.close();
        return;
      }
      final data = switch (path) {
        '/health' => {'status': 'ok'},
        '/api/v1/auth/login' => {
          'access_token': 'access',
          'refresh_token': 'refresh',
          'token_type': 'Bearer',
          'access_expires_in': 900,
          'session_expires_at': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
          'sid': 'session',
          'account_id': 'account',
        },
        '/api/v1/groups' || '/api/v1/groups/group/channels' => {'data': []},
        '/api/v1/groups/group/files' => {
          'data': [
            {'file_id': 'file'},
          ],
        },
        '/api/v1/groups/group/reports/messages' => {
          'start_date': request.uri.queryParameters['start_date'],
          'end_date': request.uri.queryParameters['end_date'],
          'time_zone': 'America/Mexico_City',
          'collection_started_at': '2026-12-09T06:00:00Z',
          'days': [],
          'total': 0,
        },
        _ => null,
      };
      if (path == '/api/v1/files/file') {
        response.headers.contentType = ContentType.binary;
        response.write('contents');
      } else if (data != null) {
        response.write(jsonEncode(data));
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
    addTearDown(() async {
      await subscription.cancel();
      auth.dispose();
      client.close();
      await gateway.close(force: true);
    });
    await auth.login(email: 'persona@example.test', password: 'example');
  });

  Future<void> expectSignedOut() async {
    expect(await auth.restoreSession(), isNull);
    expect(ended, [SessionEndReason.authUnavailable]);
    expect(
      await const FlutterSecureStorage().read(key: api.sessionStorageKey),
      isNull,
    );
  }

  test(
    'Auth returns 502 while Core stays up and closes the local session',
    () async {
      failures['/health'] = 502;
      expect(await groups.groups(), isEmpty);
      await auth.checkAuthAvailability();
      await expectSignedOut();
      failures['/api/v1/auth/login'] = 502;
      await expectLater(
        auth.login(email: 'persona@example.test', password: 'example'),
        throwsA(isA<LoginException>()),
      );
      failures.clear();
      expect(await auth.restoreSession(), isNull);
      expect(
        await auth.login(email: 'persona@example.test', password: 'example'),
        isNotNull,
      );
    },
  );

  test('the gateway socket closes and the app requires sign-in', () async {
    await gateway.close(force: true);
    await auth.checkAuthAvailability();
    await expectSignedOut();
  });

  test('the periodic health check detects an outage while idle', () async {
    final monitored = AuthRepository(
      api,
      availabilityInterval: const Duration(milliseconds: 80),
    );
    addTearDown(monitored.dispose);
    await monitored.login(email: 'persona@example.test', password: 'example');
    failures['/health'] = 503;
    expect(
      await monitored.sessionEnded.first.timeout(const Duration(seconds: 3)),
      SessionEndReason.authUnavailable,
    );
    expect(await monitored.restoreSession(), isNull);
  });

  test('a 503 on an authenticated Auth action closes the session even when health responds', () async {
    failures['/api/v1/auth/profile'] = 503;
    await auth.checkAuthAvailability();
    expect(ended, isEmpty);
    await expectLater(auth.profile(), throwsA(isA<LoginException>()));
    await expectSignedOut();
  });

  test('Core failure offers a retry and keeps Auth signed in', () async {
    final menu = MainMenuViewModel(groups);
    addTearDown(menu.dispose);
    failures['/api/v1/groups'] = 502;
    expect(await menu.load(), isFalse);
    expect(menu.error, contains('grupos y canales'));
    await auth.checkAuthAvailability();
    expect(ended, isEmpty);
    expect(await auth.restoreSession(), isNotNull);
    failures.clear();
    expect(await menu.load(), isTrue);
    expect(menu.error, isNull);
  });

  test(
    'Files failure preserves the file list and permits downloading again',
    () async {
      failures['/api/v1/files/file'] = 503;
      final shared = SharedFilesViewModel(files, groupId: 'group');
      addTearDown(shared.dispose);
      await shared.load(reset: true);
      expect(shared.entries, hasLength(1));
      final failed = await shared.downloadFile('file');
      expect(failed.errorMessage, contains('servicio de archivos'));
      expect(shared.entries, hasLength(1));
      expect(shared.isDownloading('file'), isFalse);
      await auth.checkAuthAvailability();
      expect(ended, isEmpty);
      failures.clear();
      expect((await files.download('file')).bytes, utf8.encode('contents'));
    },
  );

  test(
    'Reports outage exposes retry and recovery without reauthentication',
    () async {
      final model = ReportsViewModel('group', (_) async => true, reports)
        ..selectType(ReportType.messages);
      addTearDown(model.dispose);
      failures['/api/v1/groups/group/reports/messages'] = 504;
      await model.query();
      expect(model.error, contains('servicio de reportes'));
      expect(model.canRetry, isTrue);
      expect(model.loading, isFalse);
      await auth.checkAuthAvailability();
      expect(ended, isEmpty);
      failures.clear();
      await model.query();
      expect(model.result, isNotNull);
      expect(model.error, isNull);
    },
  );
}
