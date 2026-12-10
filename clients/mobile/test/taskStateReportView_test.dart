import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/reports/reportModels.dart';
import 'package:mobile/ui/reports/taskStateReportView.dart';

void main() {
  for (final coverage in ['full', 'partial', 'none']) {
    testWidgets('renders task counts at the $coverage cutoff', (tester) async {
      final total = switch (coverage) {
        'full' => 4,
        'partial' => 0,
        _ => null,
      };
      final report = TaskStateReport.fromJson({
        'start_date': '2026-12-01',
        'end_date': '2026-12-10',
        'time_zone': 'America/Mexico_City',
        'observed_until': total == null ? null : '2026-12-10T20:30:00Z',
        'coverage': coverage,
        'statuses': total == null
            ? null
            : {
                'pending': total == 4 ? 1 : 0,
                'in_progress': 0,
                'done': total == 4 ? 3 : 0,
              },
        'total': total,
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TaskStateReportView(report: report)),
        ),
      );
      if (total == null) {
        expect(find.textContaining('Sin cobertura'), findsOneWidget);
        expect(find.byType(DataTable), findsNothing);
      } else {
        expect(tester.widget<DataTable>(find.byType(DataTable)).rows.length, 3);
        expect(
          tester
              .widgetList<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .map((w) => w.value),
          total == 4 ? [0.25, 0, 0.75] : [0, 0, 0],
        );
        expect(
          find.text(
            total == 4
                ? 'Total al cierre del periodo: 4'
                : 'Total al corte observado: 0',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('20:30:00'), findsOneWidget);
      }
    });
  }
}
