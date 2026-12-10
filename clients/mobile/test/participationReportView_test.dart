import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/reports/reportModels.dart';
import 'package:mobile/ui/reports/participationReportView.dart';

void main() {
  const historical = '8aa90c4b-d168-4337-81eb-81378637239c';
  Map<String, int> counts(int messages, int created, int changes) => {
    'messages': messages,
    'tasks_created': created,
    'task_status_changes': changes,
  };
  Future<void> show(
    WidgetTester tester, {
    required Map<String, int>? totals,
    required int? unattributed,
    List<Map<String, dynamic>> members = const [],
    String coverage = 'full',
  }) async {
    final report = ParticipationReport.fromJson({
      'start_date': '2026-12-01',
      'end_date': '2026-12-08',
      'time_zone': 'America/Mexico_City',
      'coverage': coverage,
      'observed_from': null,
      'observed_until': null,
      'members': members,
      'unattributed_messages': unattributed,
      'totals': totals,
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ParticipationReportView(report: report),
          ),
        ),
      ),
    );
  }

  List<List<String>> rows(WidgetTester tester) => tester
      .widget<DataTable>(find.byType(DataTable))
      .rows
      .map((r) => r.cells.map((c) => (c.child as Text).data!).toList())
      .toList();

  testWidgets(
    'plots all reported actors and keeps unattributed messages within server totals',
    (tester) async {
      await show(
        tester,
        coverage: 'partial',
        members: [
          {'user_id': historical, ...counts(2, 0, 1)},
          {'user_id': 'another-user', ...counts(0, 1, 0)},
        ],
        unattributed: 4,
        totals: counts(6, 1, 1),
      );
      expect(find.text('Cobertura parcial'), findsOneWidget);
      expect(find.text(historical), findsNWidgets(2));
      expect(
        tester
            .widgetList<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .map((w) => w.value),
        [0.5, 0, 0.25, 0, 0.25, 0, 1],
      );
      expect(rows(tester), [
        [historical, '2', '0', '1'],
        ['another-user', '0', '1', '0'],
        ['Mensajes sin autor', '4', '—', '—'],
        ['Total observado', '6', '1', '1'],
      ]);
    },
  );
  testWidgets('shows activity when all messages have no author', (
    tester,
  ) async {
    await show(tester, unattributed: 3, totals: counts(3, 0, 0));
    expect(find.text('Mensajes sin autor: 3'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(rows(tester).last, ['Total observado', '3', '0', '0']);
  });
  testWidgets('distinguishes observed zeros from no common coverage', (
    tester,
  ) async {
    await show(tester, unattributed: 0, totals: counts(0, 0, 0));
    expect(
      find.text('Sin actividad en el intervalo observado.'),
      findsOneWidget,
    );
    expect(rows(tester).last, ['Total observado', '0', '0', '0']);
    await show(tester, coverage: 'none', unattributed: null, totals: null);
    expect(find.textContaining('Sin cobertura común'), findsOneWidget);
    expect(find.byType(DataTable), findsNothing);
  });
}
