import 'package:flutter/foundation.dart';

class ReportsViewModel extends ChangeNotifier {
  ReportsViewModel(this.groupId, this._checkAccess) {
    startDate = endDate.subtract(const Duration(days: 14));
  }

  final String groupId;
  final Future<bool> Function(String) _checkAccess;
  static const types = [
    'Mensajes por periodo',
    'Participación por miembro',
    'Tareas por estado',
  ];

  String selectedType = types[1];
  DateTime endDate = DateTime.now();
  late DateTime startDate;
  bool hasData = false;
  bool checkingAccess = false;
  String? error;
  int _revision = 0;

  void selectType(String? type) {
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
    hasData = false;
    checkingAccess = false;
    error = null;
    notifyListeners();
  }

  Future<void> query() async {
    if (checkingAccess) return;
    final revision = ++_revision;
    checkingAccess = true;
    hasData = false;
    error = null;
    notifyListeners();
    try {
      final allowed = await _checkAccess(groupId);
      if (revision == _revision) hasData = allowed;
    } catch (_) {
      if (revision == _revision)
        error = 'No se pudo comprobar el acceso al grupo.';
    } finally {
      if (revision == _revision) {
        checkingAccess = false;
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
