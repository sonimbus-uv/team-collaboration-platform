import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/reports/reportsApiClient.dart';
import 'package:mobile/data/reports/reportsRepository.dart';
import 'package:mobile/ui/reports/reports.dart';
import 'package:mobile/ui/theme/app-theme.dart';

import 'reportsApiClient_test.dart' show TestAuth;

// Small deterministic document fixtures for the simulated export service.
List<int> fixture(String format, String rows) {
  if (format == 'csv') return ascii.encode(rows.replaceAll(';', '\r\n'));
  final content = 'BT /F1 10 Tf 20 700 Td ($rows) Tj ET';
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
  ];
  final pdf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (final object in objects) {
    offsets.add(pdf.length);
    pdf.write('${offsets.length} 0 obj\n$object\nendobj\n');
  }
  final start = pdf.length;
  pdf.write('xref\n0 6\n0000000000 65535 f \n');
  for (final offset in offsets) {
    pdf.write("${offset.toString().padLeft(10, '0')} 00000 n \n");
  }
  pdf.write('trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n$start\n%%EOF\n');
  return ascii.encode(pdf.toString());
}

void main() {
  late List<Uri> requests;
  late List<http.Request> exchanges;
  late List<Completer<http.Response>> replies;
  late ReportsRepository repository;
  setUp(() {
    requests = [];
    exchanges = [];
    replies = [];
    final httpClient = MockClient((request) {
      requests.add(request.url);
      exchanges.add(request);
      final reply = Completer<http.Response>();
      replies.add(reply);
      return reply.future;
    });
    repository = ReportsRepository(
      ReportsApiClient(httpClient, Uri.https('gateway.test'), TestAuth()),
    );
  });

  Future<void> open(WidgetTester t, String group) => t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: ReportsScreen(
        key: ValueKey(group),
        groupId: group,
        repository: repository,
        checkAccess: (_) async => true,
      ),
    ),
  );
  Future<void> tap(WidgetTester t, String label) async {
    await t.ensureVisible(find.text(label).last);
    await t.tap(find.text(label).last);
    await t.pump();
  }

  http.Response success(
    Map<String, Object?> fields, {
    String snapshot = 'visible',
  }) => http.Response(
    jsonEncode({
      'start_date': '2026-12-01',
      'end_date': '2026-12-02',
      'time_zone': 'America/Mexico_City',
      ...fields,
    }),
    200,
    headers: {'x-report-snapshot': snapshot},
  );
  void noExport() {
    expect(find.byTooltip('Exportar reporte'), findsNothing);
    expect(find.byIcon(Icons.download), findsNothing);
    expect(
      find.textContaining(
        RegExp(r'exportar|\bPDF\b|\bCSV\b', caseSensitive: false),
      ),
      findsNothing,
    );
  }

  testWidgets(
    'each filter renders its result and offers PDF and CSV on Android',
    (t) async {
      await open(t, 'group-a');
      expect(requests, isEmpty);
      expect(find.byType(DataTable), findsNothing);
      noExport();
      final saves = <MethodCall>[];
      const channel = MethodChannel('sonimbus/files');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        saves.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      String current = 'Participación por miembro';
      for (final (label, path, fields, expected) in [
        (
          current,
          'participation',
          <String, Object?>{
            'coverage': 'partial',
            'observed_from': '2026-12-01T06:00:00Z',
            'observed_until': null,
            'members': [
              {
                'user_id': 'historical-user',
                'messages': 6,
                'tasks_created': 2,
                'task_status_changes': 1,
              },
            ],
            'unattributed_messages': 1,
            'totals': {
              'messages': 7,
              'tasks_created': 2,
              'task_status_changes': 1,
            },
          },
          'Mensajes: 6',
        ),
        (
          'Mensajes por periodo',
          'messages',
          <String, Object?>{
            'days': [
              {'date': '2026-12-01', 'coverage': 'full', 'count': 17},
            ],
            'total': 17,
            'collection_started_at': null,
          },
          'Total observado: 17',
        ),
        (
          'Tareas por estado',
          'tasks',
          <String, Object?>{
            'coverage': 'full',
            'observed_until': '2026-12-03T06:00:00Z',
            'statuses': {'pending': 1, 'in_progress': 3, 'done': 5},
            'total': 9,
          },
          'Total al cierre del periodo: 9',
        ),
      ]) {
        if (label != current) {
          final dropdown = find.byType(DropdownButtonFormField<ReportType>);
          await t.ensureVisible(dropdown);
          await t.tap(dropdown);
          await t.pumpAndSettle();
          await tap(t, label);
          await t.pumpAndSettle();
          current = label;
        }
        await tap(t, 'Consultar');
        expect(requests.last.path, '/api/v1/groups/group-a/reports/$path');
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        final snapshot = 'group-a-$path-v1';
        replies.last.complete(success(fields, snapshot: snapshot));
        await t.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
        // The live dataset changes after GET. Only the displayed snapshot can retrieve v1.
        final frozenRow = switch (path) {
          'participation' => 'historical-user,6,2,1;unattributed,1;total,7,2,1',
          'messages' => '2026-12-01,17;total,17',
          _ => 'pending,1;in_progress,3;done,5;total,9',
        };
        for (final format in ['csv', 'pdf']) {
          final export = find.byTooltip('Exportar reporte');
          await t.ensureVisible(export);
          await t.tap(export);
          await t.pumpAndSettle();
          await tap(t, format.toUpperCase());
          final request = exchanges.last;
          expect(request.method, 'POST');
          expect(
            request.url.path,
            '/api/v1/groups/group-a/reports/$path/export/$format',
          );
          expect(request.headers['Authorization'], 'Bearer current');
          final row = request.headers['X-Report-Snapshot'] == snapshot
              ? frozenRow
              : 'late revision';
          final bytes = fixture(format, row);
          replies.last.complete(http.Response.bytes(bytes, 200));
          await t.pumpAndSettle();
          expect(saves.last.method, 'save');
          expect(saves.last.arguments['bytes'], fixture(format, frozenRow));
          expect(
            saves.last.arguments['mimeType'],
            format == 'pdf' ? 'application/pdf' : 'text/csv',
          );
          expect(
            saves.last.arguments['filename'],
            'reporte-$path-2026-12-01-2026-12-02.$format',
          );
          expect(find.text(expected), findsOneWidget);
        }
      }
    },
  );

  testWidgets(
    'group switch discards a late result and retries only the active group',
    (t) async {
      await open(t, 'group-a');
      await tap(t, 'Consultar');
      await open(t, 'group-b');
      await tap(t, 'Consultar');
      replies[1].complete(http.Response('', 503));
      await t.pumpAndSettle();
      await tap(t, 'Reintentar');
      expect(requests[2], requests[1]);
      replies[2].complete(http.Response('', 403));
      await t.pumpAndSettle();
      replies[0].complete(
        success({
          'coverage': 'none',
          'observed_from': null,
          'observed_until': null,
          'members': [],
          'unattributed_messages': null,
          'totals': null,
        }),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Tu rol'), findsOneWidget);
      expect(find.textContaining('Sin cobertura común'), findsNothing);
      expect(find.text('Reintentar'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
