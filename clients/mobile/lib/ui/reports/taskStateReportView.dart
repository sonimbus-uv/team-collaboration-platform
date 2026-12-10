import 'package:flutter/material.dart';

import '../../ViewModels/reports/reportPresentation.dart';
import '../../data/reports/reportModels.dart';

class TaskStateReportView extends StatelessWidget {
  const TaskStateReportView({super.key, required this.report});
  final TaskStateReport report;

  @override
  Widget build(BuildContext context) {
    final rows = report.stateCounts;
    final total = report.total;
    if (rows == null) {
      return const Text('Sin cobertura al cierre del periodo.');
    }
    final partial = report.coverage == ReportCoverage.partial;
    final cutoff = report.observedUntil?.toUtc();
    final scale = report.chartScale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(partial ? 'Cobertura parcial' : 'Cobertura completa'),
        if (cutoff != null)
          Text('Corte exclusivo (UTC): ${cutoff.toIso8601String()}'),
        const SizedBox(height: 12),
        if (total == 0) const Text('Sin tareas vigentes al corte.'),
        for (final row in rows.entries) ...[
          Text('${row.key}: ${row.value}'),
          ExcludeSemantics(
            child: LinearProgressIndicator(value: scale.fraction(row.value)),
          ),
          const SizedBox(height: 8),
        ],
        DataTable(
          columns: const [
            DataColumn(label: Text('Estado')),
            DataColumn(label: Text('Tareas'), numeric: true),
          ],
          rows: [
            for (final row in rows.entries)
              DataRow(
                cells: [
                  DataCell(Text(row.key)),
                  DataCell(Text('${row.value}')),
                ],
              ),
          ],
        ),
        Text(
          partial
              ? 'Total al corte observado: $total'
              : 'Total al cierre del periodo: $total',
        ),
      ],
    );
  }
}
