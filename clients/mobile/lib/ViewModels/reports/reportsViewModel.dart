import '../../utilities/app_errors.dart';

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

import '../../data/reports/reportModels.dart';
import '../../data/reports/reportsRepository.dart';
import '../../data/reports/reportsApiClient.dart';
import '../../data/groups/groupApiClient.dart';

class ReportsViewModel extends ChangeNotifier {
  ReportsViewModel(this.groupId, this._checkAccess, this._repository) {
    startDate = DateTime(endDate.year, endDate.month, endDate.day - 14);
  }

  final String groupId;
  final Future<bool> Function(String) _checkAccess;
  final ReportsRepository _repository;
  ReportType selectedType = ReportType.participation;
  DateTime endDate = DateTime.now();
  late DateTime startDate;
  GroupReport? result;
  bool loading = false;
  String? error;
  bool canRetry = false;
  String? exportError;
  bool exporting = false;
  bool _copyRejected = false;

  Future<bool?> saveVisible(ReportExportFormat format) async {
    if (exporting || result == null) return null;
    final report = result!;
    final copy = report.snapshot;
    if (_copyRejected ||
        copy == null ||
        !DateTime.now().isBefore(copy.expiresAt)) {
      exportError = 'Actualiza la consulta para exportar este reporte.';
      notifyListeners();
      return null;
    }
    final revision = _revision;
    exporting = true;
    exportError = null;
    notifyListeners();
    try {
      final bytes = await _repository.export(copy, format);
      if (revision != _revision) return null;
      final filename =
          'reporte-${copy.kind}-${report.startDate}-${report.endDate}.${format.name}';
      final saved = await _repository.saveDocument(bytes, filename, format);
      return revision == _revision ? saved : null;
    } on ReportsHttpException catch (e, stack) {
      final reference = e.statusCode >= 500
          ? AppErrors.record('reports.export', e, stack)
          : null;
      if (revision == _revision) {
        _copyRejected = e.problem == '/problems/invalid-report-snapshot';
        if (e.statusCode == 401 || e.statusCode == 403) {
          exportError = 'Ya no tienes permiso para exportar este reporte.';
        } else if (reference != null) {
          exportError =
              'El servicio de reportes no está disponible. Intenta exportar de nuevo. Ref. $reference';
        } else {
          exportError = _copyRejected
              ? 'Actualiza la consulta para exportar este reporte.'
              : 'No se pudo exportar el reporte.';
        }
      }
    } catch (failure, stack) {
      final message = AppErrors.message(
        'reports.export',
        failure,
        stack,
        'No se pudo guardar el reporte.',
      );
      if (revision == _revision) exportError = message;
    } finally {
      if (revision == _revision) {
        exporting = false;
        notifyListeners();
      }
    }
    return null;
  }

  int _revision = 0;

  String? get periodError {
    // Compare calendar dates independently of clock time and daylight saving.
    final start = DateTime.utc(startDate.year, startDate.month, startDate.day);
    final end = DateTime.utc(endDate.year, endDate.month, endDate.day);
    final days = end.difference(start).inDays + 1;
    if (days < 1)
      return 'La fecha final debe ser igual o posterior a la inicial.';
    if (days > 31)
      return 'El periodo admite hasta 31 días, contando ambas fechas.';
    return null;
  }

  bool get canQuery => !loading && periodError == null;

  void selectType(ReportType? type) {
    if (type == null || type == selectedType) return;
    selectedType = type;
    _filtersChanged();
  }

  void selectDate(DateTime date, {required bool isStart}) {
    if (date == (isStart ? startDate : endDate)) return;
    if (isStart) {
      startDate = date;
    } else {
      endDate = date;
    }
    _filtersChanged();
  }

  void _filtersChanged() {
    _revision++;
    result = null;
    loading = false;
    error = null;
    canRetry = false;
    exporting = false;
    exportError = null;
    _copyRejected = false;
    notifyListeners();
  }

  Future<void> query() async {
    if (!canQuery) return;
    final revision = ++_revision;
    loading = true;
    result = null;
    error = null;
    canRetry = false;
    exporting = false;
    exportError = null;
    _copyRejected = false;
    notifyListeners();
    try {
      final allowed = await _checkAccess(groupId);
      if (revision != _revision) return;
      if (!allowed) {
        error = 'Tu rol no permite consultar estos reportes.';
        return;
      }
      final report = await _repository.query(
        selectedType,
        groupId,
        startDate,
        endDate,
      );
      if (revision == _revision) result = report;
    } on GroupFailure catch (failure) {
      if (revision == _revision) {
        canRetry = failure.retryable;
        error = failure.message;
      }
    } on ReportsHttpException catch (e, stack) {
      final reference = e.statusCode >= 500
          ? AppErrors.record('reports.query', e, stack)
          : null;
      if (revision == _revision) {
        canRetry =
            e.statusCode >= 500 || e.statusCode == 429 || e.statusCode == 408;
        error = switch (e.statusCode) {
          401 => 'No se pudo autorizar la consulta con la sesión actual.',
          403 => 'Tu rol no permite consultar estos reportes.',
          400 => 'Revisa el grupo y el periodo de consulta.',
          429 => 'Demasiadas consultas. Espera un momento antes de reintentar.',
          _ when reference != null =>
            'El servicio de reportes no está disponible. Inténtalo de nuevo. Ref. $reference',
          _ => 'No se pudo consultar el reporte.',
        };
      }
    } catch (failure, stack) {
      AppErrors.record('reports.query', failure, stack);
      if (revision == _revision) {
        canRetry =
            failure is TimeoutException ||
            failure is SocketException ||
            failure is http.ClientException;
        error = switch (failure) {
          TimeoutException() => 'Se agotó el tiempo de espera de la consulta.',
          SocketException() || http.ClientException() =>
            'No se pudo conectar. Comprueba tu conexión.',
          FormatException() =>
            'La respuesta del reporte no es válida. Actualiza la consulta.',
          _ => 'No se pudo consultar el reporte.',
        };
      }
    } finally {
      if (revision == _revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _revision++;
    super.dispose();
  }
}
