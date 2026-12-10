import 'package:flutter/material.dart';

import '../../data/reports/reportModels.dart';

class TaskStateReportView extends StatelessWidget {
  const TaskStateReportView({super.key, required this.report});
  final TaskStateReport report;

  @override
  Widget build(BuildContext context) {
    final statuses = report.statuses;
    final total = report.total;
    if (report.coverage == ReportCoverage.none ||
        statuses == null ||
        total == null) {
      return const Text('Sin cobertura al cierre del periodo.');
    }
    final partial = report.coverage == ReportCoverage.partial;
    final cutoff = report.observedUntil?.toUtc();
    final rows = {
      'Pendientes': statuses.pending,
      'En progreso': statuses.inProgress,
      'Terminadas': statuses.done,
    };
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
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : row.value / total,
            ),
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
