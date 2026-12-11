import '../../utilities/input_validation.dart';

import '../../data/core/userChannelRepository.dart';

import '../groups/groupOperationViewModel.dart';
import '../../data/groups/groupRepository.dart';
import '../../data/groups/groupApiClient.dart';

typedef TaskRow = Map<String, dynamic>;

class TasksViewModel extends GroupOperationViewModel {
  TasksViewModel(
    this.repository,
    this.groupId,
    this.projectId, {
    Stream<UserChannelEvent>? events,
  }) {
    watchGroup(
      events,
      () async {
        final ok = await load();
        if (!ok) {
          rows = [];
          selected = null;
          changed();
        }
      },
      groupId: groupId,
      projectId: projectId,
    );
  }
  final GroupRepository repository;
  final String groupId, projectId;
  List<TaskRow> rows = [], members = [];
  TaskRow? selected;
  bool writable = false, canAssign = false, admin = false;
  String? accountId;
  bool get canDelete => writable && admin && selected != null;
  bool get canChangeStatus =>
      selected != null &&
      mayChangeStatus(
        selected!,
        writable: writable,
        admin: admin,
        accountId: accountId,
      );

  static bool mayChangeStatus(
    TaskRow task, {
    required bool writable,
    required bool admin,
    required String? accountId,
  }) =>
      writable &&
      (admin || (accountId != null && task['assignee_id'] == accountId));
  static const statuses = {
    'pending': 'Pendiente',
    'in_progress': 'En proceso',
    'done': 'Completada',
  };

  Future<bool> load() => run(() async {
    writable = false;
    canAssign = false;
    rows = await repository.tasks(projectId);
    final group = await repository.group(groupId);
    final project = await repository.project(projectId);
    accountId = await repository.currentAccountId();
    members = await repository.members(groupId);
    if (selected != null) {
      selected = rows.where((row) => row['id'] == selected!['id']).firstOrNull;
    }
    admin = group['role'] == 'admin';
    writable = group['archived_at'] == null && project['archived_at'] == null;
    canAssign = writable && admin;
  }, 'No se pudieron cargar las tareas.');
  String memberName(String? id) {
    if (id == null) return 'Sin asignar';
    final row = members.where((m) => m['user_id'] == id).firstOrNull;
    return row?['display_name'] as String? ?? id;
  }

  void _select(TaskRow row) {
    selected = row;
    final index = rows.indexWhere((r) => r['id'] == row['id']);
    rows = [...rows];
    if (index < 0) {
      rows.add(row);
    } else {
      rows[index] = row;
    }
  }

  Future<bool> open(String id) => run(
    () async => _select(await repository.task(id)),
    'No se pudo consultar la tarea.',
  );
  void back() {
    selected = null;
    clearError();
  }

  Future<bool> save(
    TaskRow? original,
    String title,
    String description,
    String date,
  ) => run(() async {
    if (!writable ||
        (original != null &&
            !mayChangeStatus(
              original,
              writable: writable,
              admin: admin,
              accountId: accountId,
            ))) {
      throw const GroupFailure('No tienes permiso para guardar esta tarea.');
    }
    title = title.trim();
    date = date.trim();
    final validation =
        textError(title, field: 'Título de la tarea', min: 1, max: 200) ??
        textError(description, field: 'Descripción', max: 2000) ??
        calendarDateError(date, 'fecha de vencimiento');
    if (validation != null) throw GroupFailure(validation);
    final fields = <String, Object?>{
      'title': title,
      'description': description.trim(),
      'due_date': date.isEmpty ? null : date,
    };
    _select(
      original == null
          ? await repository.createTask(projectId, fields)
          : await repository.editTask(original['id'], {
              ...fields,
              'version': original['version'],
            }),
    );
  }, 'No se pudo guardar la tarea.');
  Future<bool> assign(TaskRow task, String? id) => run(() async {
    if (!canAssign)
      throw const GroupFailure('Solo un administrador puede asignar tareas.');
    _select(await repository.assignTask(task['id'], task['version'], id));
  }, 'No se pudo asignar la tarea.');
  Future<bool> status(TaskRow task, String value, {bool openDetail = true}) =>
      run(() async {
        if (!mayChangeStatus(
          task,
          writable: writable,
          admin: admin,
          accountId: accountId,
        )) {
          throw const GroupFailure(
            'Solo un administrador o el responsable puede cambiar el estado.',
          );
        }
        if (!statuses.containsKey(value))
          throw const GroupFailure('Elige un estado válido.');
        _select(
          await repository.setTaskStatus(task['id'], task['version'], value),
        );
        if (!openDetail) selected = null;
      }, 'No se pudo cambiar el estado.');
  Future<bool> remove(TaskRow task) => run(() async {
    if (!writable || !admin)
      throw const GroupFailure('Solo un administrador puede eliminar tareas.');
    await repository.deleteTask(task['id']);
    rows = rows.where((r) => r['id'] != task['id']).toList();
    selected = null;
  }, 'No se pudo eliminar la tarea.');
}
