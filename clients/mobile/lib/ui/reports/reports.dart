import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../../ViewModels/reports/reportsViewModel.dart';
import '../../data/reports/reportModels.dart';
import '../../data/reports/reportsRepository.dart';
import '../theme/app-theme-extension.dart';
import 'messageReportView.dart';
import 'taskStateReportView.dart';
import 'participationReportView.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({
    super.key,
    required this.groupId,
    required this.repository,
    required this.checkAccess,
  });

  final String groupId;
  final ReportsRepository repository;
  final Future<bool> Function(String groupId) checkAccess;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late final model = ReportsViewModel(
    widget.groupId,
    widget.checkAccess,
    widget.repository,
  )..addListener(_refresh);

  void _refresh() => setState(() {});

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context, bool isStart) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: isStart ? model.startDate : model.endDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (mounted && picked != null) {
      model.selectDate(picked, isStart: isStart);
    }
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  static const _labels = {
    ReportType.messages: 'Mensajes por periodo',
    ReportType.participation: 'Participación por miembro',
    ReportType.tasks: 'Tareas por estado',
  };

  Widget _resultView(GroupReport report) => switch (report) {
    MessageReport() => MessageReportView(report: report),
    TaskStateReport() => TaskStateReportView(report: report),
    ParticipationReport() => ParticipationReportView(report: report),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final appColors = theme.extension<AppThemeColors>()!;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: colorScheme.onSurface),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: appColors.divider),
        ),
        title: Text(
          'Reportes',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ================= Parámetros del reporte (CU-29) =================
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: appColors.highlight,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: appColors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tipo de reporte',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<ReportType>(
                    initialValue: model.selectedType,
                    dropdownColor: colorScheme.surface,
                    iconEnabledColor: colorScheme.onSurfaceVariant,
                    style: TextStyle(
                      fontSize: 14,
                      color: colorScheme.onSurface,
                    ),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: colorScheme.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    items: ReportType.values.map((type) {
                      return DropdownMenuItem<ReportType>(
                        value: type,
                        child: Text(_labels[type]!),
                      );
                    }).toList(),
                    onChanged: model.selectType,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _buildDateSelector(
                          label: 'Desde',
                          dateText: _formatDate(model.startDate),
                          onTap: () => _selectDate(context, true),
                          colorScheme: colorScheme,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildDateSelector(
                          label: 'Hasta',
                          dateText: _formatDate(model.endDate),
                          onTap: () => _selectDate(context, false),
                          colorScheme: colorScheme,
                        ),
                      ),
                    ],
                  ),
                  if (model.periodError case final message?) ...[
                    const SizedBox(height: 8),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        message,
                        style: TextStyle(color: colorScheme.error),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: model.canQuery ? model.query : null,
                      child: const Text(
                        'Consultar',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            if (model.loading)
              const LinearProgressIndicator()
            else if (model.error case final error?) ...[
              Semantics(liveRegion: true, child: Text(error)),
              if (model.canRetry)
                TextButton.icon(
                  onPressed: model.query,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
            ] else if (model.result case final report?) ...[
              Text(
                _labels[model.selectedType]!,
                style: theme.textTheme.titleMedium,
              ),
              Text(
                '${report.startDate} al ${report.endDate} · ${report.timeZone}',
              ),
              if (!kIsWeb &&
                  defaultTargetPlatform == TargetPlatform.android &&
                  report.snapshot != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: PopupMenuButton<ReportExportFormat>(
                    tooltip: 'Exportar reporte',
                    enabled: !model.exporting,
                    icon: const Icon(Icons.download),
                    onSelected: (format) async {
                      final saved = await model.saveVisible(format);
                      if (mounted && saved == true) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Reporte guardado.')),
                        );
                      }
                    },
                    itemBuilder: (_) => [
                      for (final format in ReportExportFormat.values)
                        PopupMenuItem(
                          value: format,
                          child: Text(format.name.toUpperCase()),
                        ),
                    ],
                  ),
                ),
              if (model.exporting) const LinearProgressIndicator(),
              _resultView(report),
              if (model.exportError case final message?) Text(message),
            ] else
              const Text(
                'Elige un tipo de reporte y un periodo, y pulsa Consultar.',
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDateSelector({
    required String label,
    required String dateText,
    required VoidCallback onTap,
    required ColorScheme colorScheme,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          button: true,
          label: 'Seleccionar fecha $label: $dateText',
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colorScheme.outline),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    dateText,
                    style: TextStyle(
                      fontSize: 14,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Icon(
                    Icons.calendar_today,
                    size: 16,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
