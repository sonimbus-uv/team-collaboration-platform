import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/reports/reportsApiClient.dart';
import 'package:mobile/data/reports/reportsRepository.dart';
import 'package:mobile/ui/reports/reports.dart';
import 'package:mobile/ui/theme/app-theme.dart';

import 'reportsApiClient_test.dart' show TestAuth;

void main() {
  late List<Uri> requests;
  late List<Completer<http.Response>> replies;
  late ReportsRepository repository;
  setUp(() {
    requests = [];
    replies = [];
    final httpClient = MockClient((request) {
      requests.add(request.url);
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

  http.Response success(Map<String, Object?> fields) => http.Response(
    jsonEncode({
      'start_date': '2026-12-01',
      'end_date': '2026-12-02',
      'time_zone': 'America/Mexico_City',
      ...fields,
    }),
    200,
    headers: {'x-report-snapshot': 'visible'},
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
      String current = 'Participación por miembro';
      for (final (label, path, fields, expected) in [
        (
          current,
          'participation',
          <String, Object?>{
            'coverage': 'none',
            'observed_from': null,
            'observed_until': null,
            'members': [],
            'unattributed_messages': null,
            'totals': null,
          },
          'Sin cobertura común de mensajes y tareas en este periodo.',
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
        replies.last.complete(success(fields));
        await t.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
        final export = find.byTooltip('Exportar reporte');
        await t.ensureVisible(export);
        await t.tap(export);
        await t.pumpAndSettle();
        expect(find.text('CSV'), findsOneWidget);
        expect(find.text('PDF'), findsOneWidget);
        Navigator.of(t.element(find.text('CSV'))).pop();
        await t.pumpAndSettle();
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
