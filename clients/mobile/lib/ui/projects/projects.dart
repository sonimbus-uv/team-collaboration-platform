import '../../data/core/userChannelRepository.dart';
import 'package:flutter/material.dart';

import 'projectTasks.dart';

import '../../ViewModels/projects/projectsViewModel.dart';
import '../../data/groups/groupRepository.dart';

class ProjectsAndTasksScreen extends StatefulWidget {
  const ProjectsAndTasksScreen({
    super.key,
    this.events,
    required this.repository,
    required this.groupId,
  });
  final Stream<UserChannelEvent>? events;
  final GroupRepository repository;
  final String groupId;
  @override
  State<ProjectsAndTasksScreen> createState() => _ProjectsState();
}

class _ProjectsState extends State<ProjectsAndTasksScreen> {
  late final model = ProjectsViewModel(widget.repository, widget.groupId, events:widget.events)
    ..load();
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

  Future<bool> _confirm(String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Archivar proyecto'),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Archivar'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _archive(Map<String, dynamic> project) async {
    if (!await _confirm('¿Archivar «${project['name']}»?') || !mounted) return;
    final id = project['id'] as String;
    await model.archive(id);
    if (!mounted || model.openTasks == null) return;
    final count = model.openTasks!.count;
    if (await _confirm(
          'Quedan ${count ?? ''} tareas pendientes. ¿Archivar de todos modos?',
        ) &&
        mounted) {
      await model.archive(id, confirm: true);
    } else if (mounted) {
      model.clearError();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final project = model.selected;
      return Scaffold(
        appBar: AppBar(
          title: Text(project == null ? 'Proyectos' : 'Detalle del proyecto'),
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
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Activos')),
                  ButtonSegment(value: true, label: Text('Archivados')),
                ],
                selected: {model.archived},
                onSelectionChanged: model.busy
                    ? null
                    : (v) => model.load(showArchived: v.single),
              ),
              if (model.canManage && !model.archived)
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
                  child: Text(
                    model.archived
                        ? 'No hay proyectos archivados.'
                        : 'No hay proyectos activos.',
                  ),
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
              OutlinedButton.icon(
                icon: const Icon(Icons.checklist),
                label: const Text('Ver tareas'),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ProjectTasks(
                      events: widget.events,
                      repository: widget.repository,
                      groupId: widget.groupId,
                      projectId: project['id'],
                      name: project['name'],
                    ),
                  ),
                ),
              ),
              if (project['archived_at'] != null) const Text('Archivado'),
              if (model.canManage && project['archived_at'] == null)
                Wrap(
                  children: [
                    TextButton(
                      onPressed: model.busy ? null : () => _form(project),
                      child: const Text('Editar'),
                    ),
                    TextButton(
                      onPressed: model.busy ? null : () => _archive(project),
                      child: const Text('Archivar'),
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
