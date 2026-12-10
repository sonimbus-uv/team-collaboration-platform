import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/reports/reportModels.dart';

class ParticipationReportView extends StatelessWidget {
  const ParticipationReportView({super.key, required this.report});

  final ParticipationReport report;
  static const _messages = 'Mensajes';
  static const _created = 'Tareas creadas';
  static const _changes = 'Cambios de estado';
  static const _withoutAuthor = 'Mensajes sin autor';

  @override
  Widget build(BuildContext context) {
    final totals = report.totals;
    if (totals == null) {
      return const Text(
        'Sin cobertura común de mensajes y tareas en este periodo.',
      );
    }
    final theme = Theme.of(context);
    final unattributed = report.unattributedMessages;
    final maximum = report.members.fold<int>(unattributed ?? 0, (peak, member) {
      final counts = member.counts;
      return math.max(
        peak,
        math.max(
          counts.messages,
          math.max(counts.tasksCreated, counts.taskStatusChanges),
        ),
      );
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(
          report.coverage == ReportCoverage.partial
              ? 'Cobertura parcial'
              : 'Cobertura completa',
        ),
        const SizedBox(height: 12),
        if (maximum == 0)
          const Text('Sin actividad en el intervalo observado.')
        else ...[
          Text('Actividad por participante', style: theme.textTheme.titleSmall),
          for (final member in report.members) ...[
            const SizedBox(height: 12),
            Text(member.userId, style: theme.textTheme.labelLarge),
            _bar(
              _messages,
              member.counts.messages,
              maximum,
              theme.colorScheme.primary,
            ),
            _bar(
              _created,
              member.counts.tasksCreated,
              maximum,
              theme.colorScheme.secondary,
            ),
            _bar(
              _changes,
              member.counts.taskStatusChanges,
              maximum,
              theme.colorScheme.tertiary,
            ),
          ],
          if (unattributed != null && unattributed > 0) ...[
            const SizedBox(height: 12),
            _bar(
              _withoutAuthor,
              unattributed,
              maximum,
              theme.colorScheme.primary,
            ),
          ],
        ],
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 16,
            horizontalMargin: 8,
            columns: const [
              DataColumn(label: Text('Participante')),
              DataColumn(label: Text(_messages), numeric: true),
              DataColumn(label: Text(_created), numeric: true),
              DataColumn(label: Text(_changes), numeric: true),
            ],
            rows: [
              for (final m in report.members)
                _row(
                  m.userId,
                  m.counts.messages,
                  m.counts.tasksCreated,
                  m.counts.taskStatusChanges,
                ),
              if (unattributed != null)
                _row(_withoutAuthor, unattributed, null, null),
              _row(
                'Total observado',
                totals.messages,
                totals.tasksCreated,
                totals.taskStatusChanges,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bar(String label, int count, int maximum, Color color) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label: $count'),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: count / maximum,
            color: color,
            minHeight: 6,
          ),
        ),
      ],
    ),
  );

  DataRow _row(String label, int messages, int? created, int? changes) =>
      DataRow(
        cells: [
          DataCell(Text(label)),
          DataCell(Text('$messages')),
          DataCell(Text(created?.toString() ?? '—')),
          DataCell(Text(changes?.toString() ?? '—')),
        ],
      );
}
