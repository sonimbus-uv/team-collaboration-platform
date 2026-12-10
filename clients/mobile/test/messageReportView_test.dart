import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/reports/reportModels.dart';
import 'package:mobile/ui/reports/messageReportView.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    List<Map<String, dynamic>> days,
    int? total,
  ) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: MessageReportView(
            report: MessageReport.fromJson({
              'start_date': days.first['date'],
              'end_date': days.last['date'],
              'time_zone': 'America/Mexico_City',
              'collection_started_at': null,
              'days': days,
              'total': total,
            }),
          ),
        ),
      ),
    ),
  );

  testWidgets('plots observed counts and labels partial and uncovered days', (
    tester,
  ) async {
    await show(tester, [
      {'date': '2026-12-01', 'coverage': 'none', 'count': null},
      {'date': '2026-12-02', 'coverage': 'full', 'count': 0},
      {'date': '2026-12-03', 'coverage': 'partial', 'count': 5},
      {'date': '2026-12-04', 'coverage': 'full', 'count': 10},
    ], 15);
    expect(find.text('—'), findsNWidgets(2));
    expect(find.text('0'), findsNWidgets(2));
    expect(find.text('5*'), findsOneWidget);
    expect(find.text('Parcial'), findsOneWidget);
    expect(find.text('Sin cobertura'), findsOneWidget);
    expect(find.text('Total observado: 15'), findsOneWidget);
    final heights = tester
        .widgetList<Container>(
          find.descendant(
            of: find.byType(MessageReportView),
            matching: find.byType(Container),
          ),
        )
        .map((bar) => bar.constraints!.maxHeight);
    expect(heights, [0, 0, 45, 90]);
  });

  testWidgets('distinguishes an uncovered period from an observed zero', (
    tester,
  ) async {
    await show(tester, [
      {'date': '2026-12-01', 'coverage': 'none', 'count': null},
    ], null);
    expect(find.text('Total observado: Sin cobertura'), findsOneWidget);
    await show(tester, [
      {'date': '2026-12-01', 'coverage': 'full', 'count': 0},
    ], 0);
    expect(find.text('Total observado: 0'), findsOneWidget);
    expect(
      find.text('Sin mensajes en el intervalo observado.'),
      findsOneWidget,
    );
  });

  testWidgets('shows all 31 days and scrolls the chart to the final day', (
    tester,
  ) async {
    await show(
      tester,
      List.generate(
        31,
        (i) => {
          'date': '2026-12-${(i + 1).toString().padLeft(2, '0')}',
          'coverage': 'full',
          'count': 1,
        },
      ),
      31,
    );
    final chart = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
    );
    await tester.drag(chart, const Offset(-2000, 0));
    await tester.pumpAndSettle();
    expect(find.text('31/12').hitTestable(), findsOneWidget);
    expect(tester.widget<Table>(find.byType(Table)).children.length, 32);
    expect(tester.takeException(), isNull);
  });
}
