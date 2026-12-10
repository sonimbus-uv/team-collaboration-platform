import 'package:flutter/material.dart';

import '../../ViewModels/reports/reportPresentation.dart';
import '../../data/reports/reportModels.dart';

class MessageReportView extends StatelessWidget {
  const MessageReportView({super.key, required this.report});

  final MessageReport report;

  static const _coverage = {
    ReportCoverage.full: 'Completa',
    ReportCoverage.partial: 'Parcial',
    ReportCoverage.none: 'Sin cobertura',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scale = report.chartScale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text('Mensajes por día', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [for (final day in report.days) _bar(day, scale, theme)],
          ),
        ),
        if (report.hasPartialDays) const Text('* Cobertura parcial'),
        if (report.total == 0)
          const Text('Sin mensajes en el intervalo observado.'),
        const SizedBox(height: 16),
        Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          border: TableBorder(
            horizontalInside: BorderSide(color: theme.dividerColor),
          ),
          children: [
            _row('Fecha', 'Mensajes', 'Cobertura', theme.textTheme.labelLarge),
            for (final day in report.days)
              _row(
                day.date,
                day.count?.toString() ?? '—',
                _coverage[day.coverage]!,
                theme.textTheme.bodyMedium,
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Total observado: ${report.total ?? 'Sin cobertura'}',
          style: theme.textTheme.titleSmall,
        ),
      ],
    );
  }

  Widget _bar(ReportDay day, ReportScale scale, ThemeData theme) {
    final count = day.count;
    final parts = day.date.split('-');
    final partial = day.coverage == ReportCoverage.partial;
    return Semantics(
      label:
          '${day.date}, ${_coverage[day.coverage]}${count == null ? '' : ', $count mensajes'}',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            children: [
              Text('${count ?? '—'}${partial ? '*' : ''}'),
              SizedBox(
                height: 90,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: 18,
                    height: 90.0 * scale.fraction(count),
                    color: partial
                        ? theme.colorScheme.tertiary
                        : theme.colorScheme.primary,
                  ),
                ),
              ),
              Text('${parts[2]}/${parts[1]}'),
            ],
          ),
        ),
      ),
    );
  }

  TableRow _row(String date, String count, String coverage, TextStyle? style) =>
      TableRow(
        children: [
          for (final value in [date, count, coverage])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Text(value, style: style),
            ),
        ],
      );
}
