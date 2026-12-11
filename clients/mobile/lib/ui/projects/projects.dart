import '../../data/core/userChannelRepository.dart';

import 'package:flutter/material.dart';

import 'projectTasks.dart';

import '../../ViewModels/projects/projectsViewModel.dart';
import '../../data/groups/groupRepository.dart';

class ProjectsAndTasksScreen extends StatefulWidget {
  const ProjectsAndTasksScreen({
    super.key,
    this.events,
    this.tabActive,
    required this.repository,
    required this.groupId,
  });
  final Stream<UserChannelEvent>? events;
  final bool? tabActive;
  final GroupRepository repository;
  final String groupId;
  @override
  State<ProjectsAndTasksScreen> createState() => _ProjectsState();
}

class _ProjectsState extends State<ProjectsAndTasksScreen> {
  late final model = ProjectsViewModel(
    widget.repository,
    widget.groupId,
    events: widget.events,
  )..load();
  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _form([Map<String, dynamic>? project]) async {
    var name = project?['name'] as String? ?? '';
    var description = project?['description'] as String? ?? '';
    var date = project?['target_date'] as String? ?? '';
    String? error;
    bool saving = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            title: Text(project == null ? 'Crear proyecto' : 'Editar proyecto'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    initialValue: name,
                    enabled: !saving,
                    autofocus: true,
                    maxLength: 100,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                    onChanged: (v) => name = v,
                  ),
                  TextFormField(
                    initialValue: description,
                    enabled: !saving,
                    maxLength: 500,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Descripción'),
                    onChanged: (v) => description = v,
                  ),
                  TextFormField(
                    initialValue: date,
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: 'Fecha objetivo (opcional)',
                      hintText: 'AAAA-MM-DD',
                    ),
                    onChanged: (v) => date = v,
                  ),
                  if (error != null) Text(error!),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialog),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        update(() => saving = true);
                        final ok = await model.save(
                          name,
                          description,
                          date.trim(),
                          id: project?['id'] as String?,
                        );
                        if (!dialog.mounted) return;
                        if (ok) {
                          Navigator.pop(dialog);
                        } else {
                          update(() {
                            saving = false;
                            error = model.error;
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

  Future<bool> _confirm(
    String title,
    String text,
    String action, {
    bool destructive = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                      foregroundColor: Theme.of(context).colorScheme.onError,
                    )
                  : null,
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _finalize(Map<String, dynamic> project) async {
    if (!await _confirm(
          'Finalizar proyecto',
          '«${project['name']}» pasará a Finalizados y sus tareas quedarán en modo de solo lectura.',
          'Finalizar',
        ) ||
        !mounted)
      return;
    final id = project['id'] as String;
    await model.finalize(id);
    if (!mounted || model.openTasks == null) return;
    final count = model.openTasks!.count;
    if (await _confirm(
          'Hay tareas abiertas',
          'Quedan ${count ?? ''} tareas pendientes o en proceso. ¿Quieres finalizar el proyecto de todos modos?',
          'Finalizar',
        ) &&
        mounted) {
      await model.finalize(id, confirm: true);
    } else if (mounted) {
      model.clearError();
    }
  }

  Future<void> _delete(Map<String, dynamic> project) async {
    if (await _confirm(
          'Eliminar proyecto',
          '«${project['name']}» y todas sus tareas pasarán a la papelera.',
          'Eliminar',
          destructive: true,
        ) &&
        mounted) {
      await model.delete(project['id'] as String);
    }
  }

  Future<void> _restore(Map<String, dynamic> project) async {
    var name = project['name'] as String;
    String? error;
    var saving = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            title: const Text('Restaurar proyecto'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'El proyecto volverá a Activos. Después podrás elegir una nueva fecha objetivo.',
                  ),
                  TextFormField(
                    initialValue: name,
                    enabled: !saving,
                    maxLength: 100,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                    onChanged: (value) => name = value,
                  ),
                  if (error != null) Text(error!),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialog),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        update(() {
                          saving = true;
                          error = null;
                        });
                        final restored = await model.restore(
                          project['id'] as String,
                          name,
                        );
                        if (!dialog.mounted) return;
                        if (restored) {
                          Navigator.pop(dialog);
                        } else {
                          update(() {
                            saving = false;
                            error = model.error;
                          });
                        }
                      },
                child: const Text('Restaurar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final project = model.selected;
      return PopScope<void>(
        canPop: widget.tabActive != true || project == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop &&
              widget.tabActive == true &&
              project != null &&
              !model.busy) {
            model.closeDetail();
          }
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(project == null ? 'Proyectos' : 'Detalle del proyecto'),
            automaticallyImplyLeading: widget.tabActive == null,
            leading: project == null
                ? null
                : BackButton(onPressed: model.busy ? null : model.closeDetail),
            actions: [
              IconButton(
                tooltip: 'Actualizar',
                onPressed: model.busy
                    ? null
                    : () {
                        if (project == null) {
                          model.load();
                        } else {
                          model.open(project['id'] as String);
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
              if (project == null) ...[
                DropdownButton<ProjectScope>(
                  isExpanded: true,
                  value: model.scope == ProjectScope.trash && !model.canManage
                      ? ProjectScope.active
                      : model.scope,
                  items: [
                    const DropdownMenuItem(
                      value: ProjectScope.active,
                      child: Text('Activos'),
                    ),
                    const DropdownMenuItem(
                      value: ProjectScope.finalized,
                      child: Text('Finalizados'),
                    ),
                    if (model.canManage)
                      const DropdownMenuItem(
                        value: ProjectScope.trash,
                        child: Text('Papelera'),
                      ),
                  ],
                  onChanged: model.busy
                      ? null
                      : (value) => model.load(show: value),
                ),
                if (model.canModify && model.scope == ProjectScope.active)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: model.busy ? null : _form,
                      icon: const Icon(Icons.add),
                      label: const Text('Crear proyecto'),
                    ),
                  ),
                if (model.loaded && model.projects.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(switch (model.scope) {
                      ProjectScope.active => 'No hay proyectos activos.',
                      ProjectScope.finalized => 'No hay proyectos finalizados.',
                      ProjectScope.trash => 'La papelera está vacía.',
                    }),
                  ),
                for (final row in model.projects)
                  ListTile(
                    title: Text(row['name'] as String),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: model.busy
                        ? null
                        : () => model.open(row['id'] as String),
                  ),
              ] else ...[
                Text(
                  project['name'] as String,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (project['description'] case final String description
                    when description.isNotEmpty)
                  Text(description),
                if (project['target_date'] case final String date)
                  ListTile(
                    title: const Text('Fecha objetivo'),
                    subtitle: Text(date),
                  ),
                if (model.scope == ProjectScope.finalized)
                  const Text('Finalizado · Solo lectura'),
                if (model.scope == ProjectScope.trash)
                  const Text('En la papelera'),
                if (model.canModify)
                  Wrap(
                    children: [
                      if (model.scope == ProjectScope.active) ...[
                        TextButton(
                          onPressed: model.busy ? null : () => _form(project),
                          child: const Text('Editar'),
                        ),
                        TextButton(
                          onPressed: model.busy
                              ? null
                              : () => _finalize(project),
                          child: const Text('Finalizar'),
                        ),
                      ],
                      if (model.scope == ProjectScope.trash)
                        TextButton(
                          onPressed: model.busy
                              ? null
                              : () => _restore(project),
                          child: const Text('Restaurar'),
                        )
                      else
                        TextButton(
                          onPressed: model.busy ? null : () => _delete(project),
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(context)
                                .colorScheme
                                .error,
                          ),
                          child: const Text('Eliminar'),
                        ),
                    ],
                  ),
                if (model.scope != ProjectScope.trash)
                  ProjectTasks(
                    key: ValueKey(project['id']),
                    events: widget.events,
                    repository: widget.repository,
                    groupId: widget.groupId,
                    projectId: project['id'],
                    name: project['name'],
                    embedded: true,
                  ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
