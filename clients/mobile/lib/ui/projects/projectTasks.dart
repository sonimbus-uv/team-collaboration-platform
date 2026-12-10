import '../../data/core/userChannelRepository.dart';
import 'package:flutter/material.dart';

import '../../ViewModels/projects/tasksViewModel.dart';
import '../../data/groups/groupRepository.dart';

class ProjectTasks extends StatefulWidget {
  const ProjectTasks({
    super.key,
    this.events,
    required this.repository,
    required this.groupId,
    required this.projectId,
    required this.name,
  });
  final Stream<UserChannelEvent>? events;
  final GroupRepository repository;
  final String groupId, projectId, name;
  @override
  State<ProjectTasks> createState() => _ProjectTasksState();
}

class _ProjectTasksState extends State<ProjectTasks> {
  late final model = TasksViewModel(
    widget.repository,
    widget.groupId,
    widget.projectId,
    events: widget.events,
  )..load();
  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _form([TaskRow? task]) async {
    var title = task?['title'] as String? ?? '';
    var description = task?['description'] as String? ?? '';
    var date = task?['due_date'] as String? ?? '';
    String? failure;
    var saving = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            title: Text(task == null ? 'Crear tarea' : 'Editar tarea'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    initialValue: title,
                    maxLength: 200,
                    autofocus: true,
                    enabled: !saving,
                    decoration: const InputDecoration(labelText: 'Título'),
                    onChanged: (v) => title = v,
                  ),
                  TextFormField(
                    initialValue: description,
                    maxLength: 2000,
                    maxLines: 3,
                    enabled: !saving,
                    decoration: const InputDecoration(labelText: 'Descripción'),
                    onChanged: (v) => description = v,
                  ),
                  TextFormField(
                    initialValue: date,
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: 'Vencimiento (opcional)',
                      hintText: 'AAAA-MM-DD',
                    ),
                    onChanged: (v) => date = v,
                  ),
                  if (failure != null) Text(failure!),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialog),
                child: const Text('Cancelar'),
              ),
              if (task != null && failure != null)
                TextButton(
                  onPressed: saving
                      ? null
                      : () async {
                          update(() => saving = true);
                          final ok = await model.open(task['id']);
                          if (!dialog.mounted) return;
                          if (ok) {
                            Navigator.pop(dialog);
                          } else {
                            update(() {
                              saving = false;
                              failure = model.error;
                            });
                          }
                        },
                  child: const Text('Recargar tarea'),
                ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        update(() => saving = true);
                        final ok = await model.save(
                          task,
                          title,
                          description,
                          date.trim(),
                        );
                        if (!dialog.mounted) return;
                        if (ok) {
                          Navigator.pop(dialog);
                        } else {
                          update(() {
                            saving = false;
                            failure = model.error;
                          });
                        }
                      },
                child: const Text('Guardar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _delete(TaskRow task) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar tarea'),
        content: Text('¿Eliminar «${task['title']}»?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await model.remove(task);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final task = model.selected;
      return Scaffold(
        appBar: AppBar(
          title: Text(
            task == null ? 'Tareas · ${widget.name}' : 'Detalle de la tarea',
          ),
          leading: task == null
              ? null
              : BackButton(onPressed: model.busy ? null : model.back),
          actions: [
            IconButton(
              tooltip: 'Recargar',
              onPressed: model.busy
                  ? null
                  : () {
                      if (task == null) {
                        model.load();
                      } else {
                        model.open(task['id']);
                      }
                    },
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (model.busy) const LinearProgressIndicator(),
            if (model.error case final error?)
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (task == null) ...[
              if (model.writable)
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: model.busy ? null : _form,
                    icon: const Icon(Icons.add),
                    label: const Text('Crear tarea'),
                  ),
                ),
              if (model.rows.isEmpty && !model.busy && model.error == null)
                const Text('Este proyecto todavía no tiene tareas.'),
              for (final row in model.rows)
                ListTile(
                  title: Text(row['title']),
                  subtitle: Text(TasksViewModel.statuses[row['status']] ?? ''),
                  onTap: model.busy ? null : () => model.open(row['id']),
                ),
            ] else ...[
              Text(
                task['title'],
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (task['description'] case final String description
                  when description.isNotEmpty)
                Text(description),
              if (task['due_date'] case final String date)
                ListTile(
                  title: const Text('Vencimiento'),
                  subtitle: Text(date),
                ),
              ListTile(
                title: const Text('Responsable'),
                subtitle: Text(model.memberName(task['assignee_id'])),
                trailing: model.canAssign
                    ? PopupMenuButton<String>(
                        enabled: !model.busy,
                        tooltip: 'Asignar responsable',
                        onSelected: (id) =>
                            model.assign(task, id.isEmpty ? null : id),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: '',
                            child: Text('Sin asignar'),
                          ),
                          for (final member in model.members)
                            PopupMenuItem(
                              value: member['user_id'] as String,
                              child: Text(model.memberName(member['user_id'])),
                            ),
                        ],
                      )
                    : null,
              ),
              ListTile(
                title: const Text('Estado'),
                subtitle: Text(TasksViewModel.statuses[task['status']] ?? ''),
                trailing: model.canChangeStatus
                    ? PopupMenuButton<String>(
                        enabled: !model.busy,
                        tooltip: 'Cambiar estado',
                        onSelected: (v) => model.status(task, v),
                        itemBuilder: (_) => [
                          for (final entry in TasksViewModel.statuses.entries)
                            PopupMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                        ],
                      )
                    : null,
              ),
              Wrap(
                children: [
                  if (model.writable)
                    TextButton(
                      onPressed: model.busy ? null : () => _form(task),
                      child: const Text('Editar'),
                    ),
                  if (model.canDelete)
                    TextButton(
                      onPressed: model.busy ? null : () => _delete(task),
                      child: const Text('Eliminar'),
                    ),
                ],
              ),
            ],
          ],
        ),
      );
    },
  );
}
