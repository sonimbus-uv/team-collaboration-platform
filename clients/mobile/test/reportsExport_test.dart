import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/reports/reportModels.dart';
import 'package:mobile/data/reports/reportsApiClient.dart';
import 'package:mobile/data/reports/reportsRepository.dart';
import 'package:mobile/ViewModels/reports/reportsViewModel.dart';

import 'reportsApiClient_test.dart' show TestAuth;

void main() {
  test('exports only the displayed snapshot and asks for a fresh query after rejection', () async {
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
    expect(await vm.exportVisible(ReportExportFormat.csv), [1, 2]);
    expect(await vm.exportVisible(ReportExportFormat.pdf), isNull);
    expect(vm.exportError, contains('Actualiza'));
    expect(vm.result, isNotNull);
    expect(await vm.exportVisible(ReportExportFormat.pdf), isNull);
    expect(posts, 2);
    await vm.query();
    expect(await vm.exportVisible(ReportExportFormat.pdf), [1, 2]);
    vm.selectType(ReportType.tasks);
    expect(await vm.exportVisible(ReportExportFormat.pdf), isNull);
    expect(posts, 3);
  });
}
