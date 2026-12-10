import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/reports/reportModels.dart';
import 'package:mobile/data/reports/reportsApiClient.dart';
import 'package:mobile/data/reports/reportsRepository.dart';
import 'package:mobile/ViewModels/reports/reportsViewModel.dart';

import 'reportsApiClient_test.dart' show TestAuth;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('sonimbus/files');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  for (final expired in [true, false]) {
    test(expired ? 'expired visible copy never reaches HTTP or storage' : 'revoked permission prevents saving and preserves the visible report', () async {
      var posts = 0;
      var saves = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        saves++;
        return true;
      });
      final client = MockClient((req) async {
        posts++;
        expect(req.method, 'POST');
        return http.Response('{"type":"/problems/report-forbidden"}', 403);
      });
      final vm = ReportsViewModel(
        'g',
        (_) async => true,
        ReportsRepository(
          ReportsApiClient(client, Uri.https('gateway.test'), TestAuth()),
        ),
      );
      addTearDown(vm.dispose);
      final visible = MessageReport.fromJson(
        {
          'start_date': '2026-12-10',
          'end_date': '2026-12-10',
          'time_zone': 'UTC',
          'days': [],
          'total': null,
          'collection_started_at': null,
        },
        (
          groupId: 'g',
          kind: 'messages',
          token: 'previously-authorized',
          expiresAt: DateTime.now().add(Duration(minutes: expired ? -1 : 15)),
        ),
      );
      vm.result = visible;
      expect(await vm.saveVisible(ReportExportFormat.pdf), isNull);
      expect(vm.result, same(visible));
      expect(vm.exportError, contains(expired ? 'Actualiza' : 'permiso'));
      expect(posts, expired ? 0 : 1);
      expect(saves, 0);
    });
  }
  test('exports only the displayed snapshot and asks for a fresh query after rejection', () async {
    var saves = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      saves++;
      final csv = saves == 1;
      expect(call.method, 'save');
      expect(call.arguments['bytes'], [1, 2]);
      expect(call.arguments['mimeType'], csv ? 'text/csv' : 'application/pdf');
      expect(call.arguments['filename'], endsWith(csv ? '.csv' : '.pdf'));
      if (saves == 2) return null; // Android picker cancelled.
      if (saves == 3) throw PlatformException(code: 'file-io');
      return true;
    });
    var posts = 0, gets = 0;
    final client = MockClient((req) async {
      if (req.method == 'GET') {
        gets++;
        return http.Response(
          jsonEncode({
            'start_date': '2026-12-10',
            'end_date': '2026-12-10',
            'time_zone': 'UTC',
            'days': [],
            'total': null,
            'collection_started_at': null,
          }),
          200,
          headers: {'x-report-snapshot': 'copy-$gets'},
        );
      }
      posts++;
      expect(
        req.url.path,
        '/api/v1/groups/g/reports/messages/export/${posts == 1 ? 'csv' : 'pdf'}',
      );
      expect(req.headers['X-Report-Snapshot'], 'copy-$gets');
      expect(req.headers['Authorization'], 'Bearer current');
      return posts == 2
          ? http.Response('{"type":"/problems/invalid-report-snapshot"}', 400)
          : http.Response.bytes([1, 2], 200);
    });
    final vm = ReportsViewModel(
      'g',
      (_) async => true,
      ReportsRepository(
        ReportsApiClient(client, Uri.https('gateway.test'), TestAuth()),
      ),
    );
    addTearDown(vm.dispose);
    vm.selectType(ReportType.messages);
    await vm.query();
    expect(await vm.saveVisible(ReportExportFormat.csv), isTrue);
    expect(await vm.saveVisible(ReportExportFormat.pdf), isNull);
    expect(vm.exportError, contains('Actualiza'));
    expect(vm.result, isNotNull);
    expect(await vm.saveVisible(ReportExportFormat.pdf), isNull);
    expect(posts, 2);
    await vm.query();
    final visible = vm.result;
    expect(await vm.saveVisible(ReportExportFormat.pdf), isFalse);
    expect(vm.result, same(visible));
    expect(vm.exportError, isNull);
    expect(await vm.saveVisible(ReportExportFormat.pdf), isNull);
    expect(vm.result, same(visible));
    expect(vm.exportError, contains('guardar'));
    expect(await vm.saveVisible(ReportExportFormat.pdf), isTrue);
    vm.selectType(ReportType.tasks);
    expect(await vm.saveVisible(ReportExportFormat.pdf), isNull);
    expect(posts, 5);
  });
}
