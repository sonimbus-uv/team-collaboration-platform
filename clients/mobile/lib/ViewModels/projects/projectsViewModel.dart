import '../../data/core/userChannelRepository.dart';

import 'package:flutter/material.dart' show DateUtils, StringCharacters;

import '../../data/groups/groupRepository.dart';
import '../../data/groups/groupApiClient.dart';
import '../groups/groupOperationViewModel.dart';

class ProjectsViewModel extends GroupOperationViewModel {
  ProjectsViewModel(
    this.repository,
    this.groupId, {
    Stream<UserChannelEvent>? events,
  }) {
    watchGroup(events, () async {
      await load();
    }, groupId: groupId);
  }
  final GroupRepository repository;
  final String groupId;
  bool archived = false;
  bool canManage = false;
  bool loaded = false;
  List<Map<String, dynamic>> projects = [];
  Map<String, dynamic>? selected;
  OpenProjectTasks? openTasks;

  Future<bool> load({bool? showArchived}) => run(() async {
    final filter = showArchived ?? archived;
    canManage = false;
    loaded = false;
    selected = null;
    projects = [];
    final rows = await repository.projects(groupId, archived: filter);
    projects = rows;
    selected = null;
    archived = filter;
    loaded = true;
    final group = await repository.group(groupId);
    final roles = await repository.roles(groupId);
    canManage =
        group['archived_at'] == null &&
        roles.any(
          (r) =>
              r['role'] == group['role'] &&
              r['permissions']['manage_projects'] == true,
        );
  }, 'No se pudieron cargar los proyectos.');

  Future<bool> open(String id) => run(() async {
    selected = await repository.project(id);
  }, 'No se pudo consultar el proyecto.');

  void closeDetail() {
    selected = null;
    changed();
  }

  Future<bool> save(
    String name,
    String description,
    String date, {
    String? id,
  }) => run(() async {
    if (!canManage || archived)
      throw const GroupFailure('No puedes modificar este proyecto.');
    name = name.trim();
    if (name.characters.length < 2 || name.characters.length > 100)
      throw const GroupFailure(
        'El nombre debe tener entre 2 y 100 caracteres.',
      );
    if (description.characters.length > 500)
      throw const GroupFailure('La descripción admite hasta 500 caracteres.');
    final parsed = DateTime.tryParse(date);
    if (date.isNotEmpty &&
        (parsed == null ||
            DateUtils.dateOnly(parsed).toIso8601String().split('T').first !=
                date))
      throw const GroupFailure('Usa una fecha válida con formato AAAA-MM-DD.');
    final saved = await repository.saveProject(groupId, id, {
      'name': name,
      'description': description.trim(),
      'target_date': date.isEmpty ? null : date,
    });
    projects = [...projects.where((p) => p['id'] != saved['id']), saved]
      ..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
    selected = saved;
  }, 'No se pudo guardar el proyecto.');

  Future<bool> archive(String id, {bool confirm = false}) => run(() async {
    openTasks = null;
    if (!canManage || archived)
      throw const GroupFailure('No puedes archivar este proyecto.');
    try {
      await repository.archiveProject(id, confirm: confirm);
    } on OpenProjectTasks catch (e) {
      openTasks = e;
      rethrow;
    }
    projects = projects.where((p) => p['id'] != id).toList();
    selected = null;
  }, 'No se pudo archivar el proyecto.');
}
