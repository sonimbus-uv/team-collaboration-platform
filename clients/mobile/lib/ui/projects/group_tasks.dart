import 'package:flutter/material.dart';

import '../../ViewModels/projects/group_tasks_view_model.dart';
import '../../data/core/userChannelRepository.dart';
import '../../data/groups/groupRepository.dart';
import '../shell/workspace_widgets.dart';
import 'projectTasks.dart';
import 'projects.dart';

class GroupTasksScreen extends StatefulWidget {
  const GroupTasksScreen({
    super.key,
    required this.repository,
    required this.groupId,
    this.groupName,
    this.events,
  });

  final GroupRepository repository;
  final String groupId;
  final String? groupName;
  final Stream<UserChannelEvent>? events;

  @override
  State<GroupTasksScreen> createState() => _GroupTasksScreenState();
}

class _GroupTasksScreenState extends State<GroupTasksScreen> {
  late final _model = GroupTasksViewModel(
    widget.repository,
    widget.groupId,
    events: widget.events,
  )..load();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _openProject(
    Map<String, dynamic> project, {
    String? taskId,
    bool create = false,
  }) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProjectTasks(
          repository: widget.repository,
          groupId: widget.groupId,
          projectId: project['id'] as String,
          name: project['name'] as String,
          events: widget.events,
          initialTaskId: taskId,
          createOnOpen: create,
        ),
      ),
    );
    if (mounted) await _model.load();
  }

  Future<void> _createTask() async {
    final projects = _model.projects;
    if (projects.isEmpty) return;
    final project = projects.length == 1
        ? projects.single
        : await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (dialog) => SimpleDialog(
              title: const Text('Elige el proyecto de la tarea'),
              children: [
                for (final project in projects)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(dialog, project),
                    child: Text(project['name'] as String),
                  ),
              ],
            ),
          );
    if (mounted && project != null) await _openProject(project, create: true);
  }

  Future<void> _showProjects() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProjectsAndTasksScreen(
          repository: widget.repository,
          groupId: widget.groupId,
          events: widget.events,
        ),
      ),
    );
    if (mounted) await _model.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) {
      final theme = Theme.of(context);
      final tasks = _model.tasks;
      final completed = tasks.where((task) => task['status'] == 'done').length;
      return RefreshIndicator(
        onRefresh: _model.load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            WorkspaceHeading(
              group: widget.groupName,
              title: 'Proyectos y tareas',
              description:
                  'Consulta los pendientes y marca lo que ya terminaste.',
            ),
            const SizedBox(height: 16),
            WorkspacePanel(
              title: 'Tareas del grupo',
              action: !_model.writable || _model.projects.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Crear tarea',
                      onPressed: _model.busy ? null : _createTask,
                      icon: const Icon(Icons.add),
                    ),
              children: [
                if (_model.busy) const LinearProgressIndicator(),
                if (_model.error case final error?) ...[
                  Text(error, style: TextStyle(color: theme.colorScheme.error)),
                  TextButton(
                    onPressed: _model.load,
                    child: const Text('Actualizar tareas'),
                  ),
                ],
                if (_model.loaded && tasks.isEmpty && _model.error == null)
                  const Text('Todavía no hay tareas en los proyectos activos.'),
                if (tasks.isNotEmpty) ...[
                  Text(
                    '$completed de ${tasks.length} completadas',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: completed / tasks.length,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(8),
                    semanticsLabel: 'Tareas completadas',
                  ),
                  const SizedBox(height: 5),
                  for (final (index, task) in tasks.indexed) ...[
                    if (index > 0) const Divider(height: 1),
                    _taskTile(task),
                  ],
                ],
              ],
            ),
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.folder_open_outlined),
                onPressed: _showProjects,
                label: const Text('Ver proyectos'),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _taskTile(Map<String, dynamic> task) {
    final project = _model.projectFor(task);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Checkbox(
        semanticLabel: 'Marcar ${task['title']} como terminada',
        value: task['status'] == 'done',
        onChanged: !_model.busy && _model.mayChangeStatus(task)
            ? (value) => _model.setCompleted(task, value!)
            : null,
      ),
      title: Text(
        task['title'] as String,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          decoration: task['status'] == 'done'
              ? TextDecoration.lineThrough
              : null,
        ),
      ),
      subtitle: Text(
        _model.assigneeName(task) ??
            (project?['name'] as String?) ??
            'Sin asignar',
      ),
      onTap: project == null || _model.busy
          ? null
          : () => _openProject(project, taskId: task['id'] as String),
    );
  }
}
