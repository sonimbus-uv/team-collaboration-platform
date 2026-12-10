import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

import '../../data/reports/reportModels.dart';
import '../../data/reports/reportsRepository.dart';
import '../../data/reports/reportsApiClient.dart';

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
    notifyListeners();
  }

  Future<void> query() async {
    if (!canQuery) return;
    final revision = ++_revision;
    loading = true;
    result = null;
    error = null;
    canRetry = false;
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
    } on ReportsHttpException catch (e) {
      if (revision == _revision) {
        canRetry =
            e.statusCode >= 500 || e.statusCode == 429 || e.statusCode == 408;
        error = switch (e.statusCode) {
          401 => 'No se pudo autorizar la consulta con la sesión actual.',
          403 => 'Tu rol no permite consultar estos reportes.',
          400 => 'Revisa el grupo y el periodo de consulta.',
          429 => 'Demasiadas consultas. Espera un momento antes de reintentar.',
          _ => 'Reports no está disponible.',
        };
      }
    } catch (failure) {
      if (revision == _revision) {
        canRetry =
            failure is TimeoutException ||
            failure is SocketException ||
            failure is http.ClientException;
        error = switch (failure) {
          TimeoutException() => 'Se agotó el tiempo de espera de la consulta.',
          SocketException() || http.ClientException() =>
            'No se pudo conectar. Comprueba tu conexión.',
          FormatException() => 'Reports devolvió una respuesta inválida.',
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
