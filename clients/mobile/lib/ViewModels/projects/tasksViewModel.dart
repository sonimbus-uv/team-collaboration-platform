import '../../data/core/userChannelRepository.dart';

import 'package:flutter/material.dart' show StringCharacters;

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
  bool get canDelete =>
      writable &&
      selected != null &&
      (admin || selected!['created_by'] == accountId);
  bool get canChangeStatus =>
      writable &&
      selected != null &&
      (admin || (accountId != null && selected!['assignee_id'] == accountId));
  static const statuses = {
    'pending': 'Pendiente',
    'in_progress': 'En curso',
    'done': 'Terminada',
  };

  Future<bool> load() => run(() async {
    writable = false;
    canAssign = false;
    rows = await repository.tasks(projectId);
    final group = await repository.group(groupId);
    final project = await repository.project(projectId);
    final roles = await repository.roles(groupId);
    accountId = await repository.currentAccountId();
    members = await repository.members(groupId);
    if (selected != null) {
      selected = rows.where((row) => row['id'] == selected!['id']).firstOrNull;
    }
    admin = group['role'] == 'admin';
    writable = group['archived_at'] == null && project['archived_at'] == null;
    canAssign =
        writable &&
        roles.any(
          (r) =>
              r['role'] == group['role'] &&
              r['permissions']['manage_projects'] == true,
        );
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
    title = title.trim();
    if (title.isEmpty ||
        title.characters.length > 200 ||
        description.characters.length > 2000)
      throw const GroupFailure(
        'El título debe tener de 1 a 200 caracteres y la descripción hasta 2000.',
      );
    if (date.isNotEmpty &&
        DateTime.tryParse(date)?.toIso8601String().split('T').first != date)
      throw const GroupFailure('Usa una fecha válida con formato AAAA-MM-DD.');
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
  Future<bool> assign(TaskRow task, String? id) => run(
    () async =>
        _select(await repository.assignTask(task['id'], task['version'], id)),
    'No se pudo asignar la tarea.',
  );
  Future<bool> status(TaskRow task, String value) => run(
    () async => _select(
      await repository.setTaskStatus(task['id'], task['version'], value),
    ),
    'No se pudo cambiar el estado.',
  );
  Future<bool> remove(TaskRow task) => run(() async {
    await repository.deleteTask(task['id']);
    rows = rows.where((r) => r['id'] != task['id']).toList();
    selected = null;
  }, 'No se pudo eliminar la tarea.');
}
