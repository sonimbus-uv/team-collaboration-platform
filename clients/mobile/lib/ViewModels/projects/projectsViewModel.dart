import '../../utilities/input_validation.dart';

import '../../data/core/userChannelRepository.dart';

import '../../data/groups/groupRepository.dart';
import '../../data/groups/groupApiClient.dart';
import '../groups/groupOperationViewModel.dart';

enum ProjectScope { active, finalized, trash }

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
  ProjectScope scope = ProjectScope.active;
  bool canManage = false;
  bool groupWritable = false;
  bool get canModify => canManage && groupWritable;
  bool loaded = false;
  List<Map<String, dynamic>> projects = [];
  Map<String, dynamic>? selected;
  OpenProjectTasks? openTasks;

  Future<bool> load({ProjectScope? show}) => run(() async {
    canManage = false;
    groupWritable = false;
    loaded = false;
    projects = [];
    selected = null;
    final group = await repository.group(groupId);
    final roles = await repository.roles(groupId);
    groupWritable = group['archived_at'] == null;
    canManage = roles.any(
      (r) =>
          r['role'] == group['role'] &&
          r['permissions']['manage_projects'] == true,
    );
    final requested = show ?? scope;
    final filter = requested == ProjectScope.trash && !canManage
        ? ProjectScope.active
        : requested;
    projects = filter == ProjectScope.trash
        ? await repository.trashedProjects(groupId)
        : await repository.projects(
            groupId,
            archived: filter == ProjectScope.finalized,
          );
    scope = filter;
    loaded = true;
  }, 'No se pudieron cargar los proyectos.');

  Future<bool> open(String id) => run(() async {
    selected = scope == ProjectScope.trash
        ? projects.firstWhere((row) => row['id'] == id)
        : await repository.project(id);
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
    if (!canModify || scope != ProjectScope.active)
      throw const GroupFailure('No puedes modificar este proyecto.');
    name = name.trim();
    date = date.trim();
    final validation =
        textError(name, field: 'Nombre del proyecto', min: 2, max: 100) ??
        textError(description, field: 'Descripción', max: 500) ??
        calendarDateError(date, 'fecha objetivo');
    if (validation != null) throw GroupFailure(validation);
    final saved = await repository.saveProject(groupId, id, {
      'name': name,
      'description': description.trim(),
      'target_date': date.isEmpty ? null : date,
    });
    projects = [...projects.where((p) => p['id'] != saved['id']), saved]
      ..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
    selected = saved;
  }, 'No se pudo guardar el proyecto.');

  Future<bool> finalize(String id, {bool confirm = false}) => run(() async {
    openTasks = null;
    if (!canModify || scope != ProjectScope.active)
      throw const GroupFailure('No puedes finalizar este proyecto.');
    try {
      await repository.finalizeProject(id, confirm: confirm);
    } on OpenProjectTasks catch (e) {
      openTasks = e;
      rethrow;
    }
    _removeFromView(id);
  }, 'No se pudo finalizar el proyecto.');

  Future<bool> delete(String id) => run(() async {
    if (!canModify || scope == ProjectScope.trash)
      throw const GroupFailure('No puedes eliminar este proyecto.');
    await repository.deleteProject(id);
    _removeFromView(id);
  }, 'No se pudo mover el proyecto a la papelera.');

  Future<bool> restore(String id, String input) => run(() async {
    if (!canModify || scope != ProjectScope.trash)
      throw const GroupFailure('No puedes restaurar este proyecto.');
    final name = input.trim();
    final validation = textError(
      name,
      field: 'Nombre del proyecto',
      min: 2,
      max: 100,
    );
    if (validation != null) throw GroupFailure(validation);
    await repository.restoreProject(id, name);
    _removeFromView(id);
  }, 'No se pudo restaurar el proyecto.');

  void _removeFromView(String id) {
    projects = projects.where((p) => p['id'] != id).toList();
    selected = null;
  }
}
