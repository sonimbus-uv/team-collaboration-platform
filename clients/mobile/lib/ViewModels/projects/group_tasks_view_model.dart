import '../../data/core/userChannelRepository.dart';
import '../../data/groups/groupRepository.dart';
import '../groups/groupOperationViewModel.dart';
import 'tasksViewModel.dart';

class GroupTasksViewModel extends GroupOperationViewModel {
  GroupTasksViewModel(
    this.repository,
    this.groupId, {
    Stream<UserChannelEvent>? events,
  }) {
    watchGroup(events, load, groupId: groupId, includeGroupTasks: true);
  }

  final GroupRepository repository;
  final String groupId;
  List<Map<String, dynamic>> projects = [];
  List<TaskRow> tasks = [];
  Map<String, String> _members = {};
  String? _accountId;
  bool _admin = false;
  bool writable = false;
  bool loaded = false;

  Future<bool> load() => run(() async {
    writable = false;
    final (group, activeProjects, members, accountId) = await (
      repository.group(groupId),
      repository.projects(groupId, archived: false),
      repository.members(groupId),
      repository.currentAccountId(),
    ).wait;
    final rows = await Future.wait([
      for (final project in activeProjects)
        repository.tasks(project['id'] as String),
    ]);
    projects = activeProjects;
    tasks = rows.expand((list) => list).toList();
    _members = {
      for (final member in members)
        if (member['user_id'] case final String id)
          id: member['display_name'] as String? ?? 'Miembro del grupo',
    };
    _accountId = accountId;
    _admin = group['role'] == 'admin';
    writable = group['archived_at'] == null;
    loaded = true;
  }, 'No se pudieron cargar las tareas del grupo.');

  Map<String, dynamic>? projectFor(TaskRow task) => projects
      .where((project) => project['id'] == task['project_id'])
      .firstOrNull;

  String? assigneeName(TaskRow task) {
    final id = task['assignee_id'];
    return id is String ? _members[id] ?? 'Miembro del grupo' : null;
  }

  bool mayChangeStatus(TaskRow task) => TasksViewModel.mayChangeStatus(
    task,
    writable: writable,
    admin: _admin,
    accountId: _accountId,
  );

  Future<bool> setCompleted(TaskRow task, bool completed) => run(() async {
    if (!mayChangeStatus(task)) return;
    final updated = await repository.setTaskStatus(
      task['id'] as String,
      task['version'] as int,
      completed ? 'done' : 'pending',
    );
    tasks = [
      for (final row in tasks)
        if (row['id'] == updated['id']) updated else row,
    ];
  }, 'No se pudo actualizar la tarea.');
}
