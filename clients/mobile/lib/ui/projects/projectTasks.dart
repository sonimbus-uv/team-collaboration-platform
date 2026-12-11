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
    this.initialTaskId,
    this.createOnOpen = false,
    this.embedded = false,
  });
  final Stream<UserChannelEvent>? events;
  final GroupRepository repository;
  final String groupId, projectId, name;
  final String? initialTaskId;
  final bool createOnOpen;
  final bool embedded;
  @override
  State<ProjectTasks> createState() => _ProjectTasksState();
}

class _ProjectTasksState extends State<ProjectTasks> {
  late final model = TasksViewModel(
    widget.repository,
    widget.groupId,
    widget.projectId,
    events: widget.events,
  );

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    if (!await model.load() || !mounted) return;
    if (widget.initialTaskId case final id?) {
      await model.open(id);
    } else if (widget.createOnOpen && model.writable) {
      await _form();
    }
  }

  Widget _taskRow(TaskRow row) {
    final status = row['status'] as String?;
    final label = TasksViewModel.statuses[status] ?? 'Estado no disponible';
    final indicator = Icon(switch (status) {
      'done' => Icons.check_box_outlined,
      'in_progress' => Icons.indeterminate_check_box_outlined,
      _ => Icons.check_box_outline_blank,
    });
    final canChange = TasksViewModel.mayChangeStatus(
      row,
      writable: model.writable,
      admin: model.admin,
      accountId: model.accountId,
    );
    return ListTile(
      leading: canChange
          ? PopupMenuButton<String>(
              tooltip: 'Cambiar estado de ${row['title']}',
              enabled: !model.busy,
              onSelected: (value) =>
                  model.status(row, value, openDetail: false),
              itemBuilder: (_) => [
                for (final entry in TasksViewModel.statuses.entries)
                  PopupMenuItem(
                    value: entry.key,
                    enabled: entry.key != status,
                    child: Text(entry.value),
                  ),
              ],
              icon: indicator,
            )
          : indicator,
      title: Text(row['title']),
      subtitle: Text(label),
      onTap: model.busy ? null : () => model.open(row['id']),
    );
  }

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
    var initialStatus = 'pending';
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
                  if (task == null && model.admin)
                    DropdownButtonFormField<String>(
                      initialValue: initialStatus,
                      decoration: const InputDecoration(
                        labelText: 'Estado inicial',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'pending',
                          child: Text('Pendiente'),
                        ),
                        DropdownMenuItem(
                          value: 'in_progress',
                          child: Text('En proceso'),
                        ),
                      ],
                      onChanged: saving
                          ? null
                          : (value) => update(
                              () => initialStatus = value ?? 'pending',
                            ),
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
                          if (model.selected case final created?
                              when task == null &&
                                  model.admin &&
                                  initialStatus == 'in_progress') {
                            await model.status(created, initialStatus);
                          }
                          if (dialog.mounted) Navigator.pop(dialog);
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
      final content = <Widget>[
        if (widget.embedded)
          ListTile(
            title: Text(
              task == null ? 'Tareas' : 'Detalle de la tarea',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            leading: task == null
                ? null
                : IconButton(
                    onPressed: model.busy ? null : model.back,
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Volver a tareas',
                  ),
            trailing: IconButton(
              onPressed: model.busy ? null : model.load,
              icon: const Icon(Icons.refresh),
              tooltip: 'Recargar tareas',
            ),
          ),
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
          for (final row in model.rows) _taskRow(row),
        ] else ...[
          Text(task['title'], style: Theme.of(context).textTheme.headlineSmall),
          if (task['description'] case final String description
              when description.isNotEmpty)
            Text(description),
          if (task['due_date'] case final String date)
            ListTile(title: const Text('Vencimiento'), subtitle: Text(date)),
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
              if (model.canChangeStatus)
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
      ];
      if (widget.embedded)
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: content,
        );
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
              onPressed: model.busy ? null : model.load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: ListView(padding: const EdgeInsets.all(16), children: content),
      );
    },
  );
}
