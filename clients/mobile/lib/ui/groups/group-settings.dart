import '../../data/core/userChannelRepository.dart';
import '../../data/files/channel_files_api.dart';
import 'group-access-panel.dart';

import 'package:flutter/material.dart';

import '../../data/groups/groupRepository.dart';
import '../../ViewModels/groups/groupSettingsViewModel.dart';
import '../theme/app-theme-extension.dart';
import '../../utilities/app_errors.dart';
import '../../data/groups/groupApiClient.dart';

Future<bool> confirmGroupDeparture(
  BuildContext context,
  String name,
  GroupRepository repository,
  String groupId,
) async {
  final bool lastAdministrator;
  try {
    lastAdministrator = await repository.isLastGroupAdministrator(groupId);
  } catch (failure, stack) {
    if (context.mounted) {
      final message = failure is GroupFailure
          ? failure.message
          : AppErrors.message(
              'groups.departure',
              failure,
              stack,
              'No se pudo comprobar quién administra el grupo.',
            );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
    return false;
  }
  if (!context.mounted) return false;
  return await showDialog<bool>(
        context: context,
        builder: (dialog) {
          final colors = Theme.of(dialog).colorScheme;
          return AlertDialog(
            title: Text(
              lastAdministrator
                  ? 'Designa a otro administrador'
                  : '¿Abandonar el grupo?',
            ),
            content: Text(
              lastAdministrator
                  ? 'Eres la única persona que administra «$name». Antes de salir, ve a Miembros y cambia el rol de otra persona a Administrador.'
                  : 'Perderás el acceso a «$name».',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: Text(lastAdministrator ? 'Entendido' : 'Cancelar'),
              ),
              if (!lastAdministrator)
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.error,
                    foregroundColor: colors.onError,
                  ),
                  child: const Text('Abandonar'),
                ),
            ],
          );
        },
      ) ??
      false;
}

class GroupSettingsScreen extends StatefulWidget {
  const GroupSettingsScreen({
    super.key,
    this.events,
    this.files,
    required this.repository,
    required this.groupId,
  });
  final Stream<UserChannelEvent>? events;
  final ChannelFilesApi? files;
  final GroupRepository repository;
  final String groupId;

  @override
  State<GroupSettingsScreen> createState() => _GroupSettingsScreenState();
}

class _GroupSettingsScreenState extends State<GroupSettingsScreen> {
  late final GroupSettingsViewModel model;

  @override
  void initState() {
    super.initState();
    model = GroupSettingsViewModel(
      widget.repository,
      widget.groupId,
      events: widget.events,
      files: widget.files,
    )..addListener(_refresh);
    _load();
  }

  int _displayedRevision = 0;
  bool _editing = false;
  void _refresh() {
    if (model.group != null && _displayedRevision != model.accessRevision) {
      _displayedRevision = model.accessRevision;
      _editing = false;
      _display();
    }
    if (mounted) setState(() {});
  }

  // Controladores para la pestaña General
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descController = TextEditingController();

  // Controladores para otras pestañas
  int _accessVersion = 0;

  Future<void> _load() async {
    if (await model.load() && mounted && model.group != null) _display();
  }

  void _display() {
    final group = model.group!;
    _nameController.text = group['name'] as String;
    _descController.text = group['description'] as String? ?? '';
  }

  void _setEditing(bool editing) {
    if (!editing) FocusScope.of(context).unfocus();
    model.clearError();
    setState(() {
      _display();
      _editing = editing;
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();

    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = theme.extension<AppThemeColors>()!;

    if (!model.canOpen) {
      return Scaffold(
        appBar: AppBar(title: const Text('Configuración del grupo')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: model.busy
                ? const CircularProgressIndicator()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        model.error ?? 'Tu rol no tiene acceso a la configuración del grupo.',
                        textAlign: TextAlign.center,
                      ),
                      if (model.error != null)
                        TextButton(
                          onPressed: _load,
                          child: const Text('Volver a consultar'),
                        ),
                    ],
                  ),
          ),
        ),
      );
    }

    final showModeration = model.permissions?.canModerate == true;
    return DefaultTabController(
      length: showModeration ? 3 : 2,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: colors.surface,
          foregroundColor: colors.onSurface,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          leading: const BackButton(),
          title: const Text(
            'Configuración del grupo',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton(
                onPressed: model.busy || model.group == null ? null : _leave,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.error,
                  side: BorderSide(color: colors.error),
                ),
                child: const Text('Abandonar grupo'),
              ),
            ),
          ],
          bottom: TabBar(
            labelColor: colors.primary,
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            unselectedLabelColor: colors.onSurfaceVariant,
            indicatorColor: colors.primary,
            indicatorSize: TabBarIndicatorSize.tab,
            dividerColor: palette.divider,
            tabs: [
              const Tab(text: 'General'),
              const Tab(text: 'Miembros'),
              if (showModeration) const Tab(text: 'Moderación'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildGeneralTab(colors),
            for (final moderation in [false, if (showModeration) true])
              GroupAccessPanel(
                key: ValueKey((
                  moderation,
                  model.accessRevision,
                  _accessVersion,
                )),
                repository: widget.repository,
                groupId: widget.groupId,
                moderation: moderation,
                onChanged: () async {
                  await _load();
                  if (mounted) setState(() => _accessVersion++);
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildGeneralTab(ColorScheme colorScheme) {
    final group = model.group;
    final admin = model.admin;
    final archived = model.archived;
    final editing = _editing && admin && !archived;
    final editable = model.editable;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (model.busy) const LinearProgressIndicator(),
        if (model.error != null) ...[
          Text(model.error!, style: TextStyle(color: colorScheme.error)),
          TextButton(
            onPressed: model.busy ? null : _load,
            child: const Text('Volver a consultar'),
          ),
        ],
        if (group != null) ...[
          if (model.image case final image?)
            Image.memory(
              image.bytes,
              height: 96,
              fit: BoxFit.contain,
              cacheWidth: 256,
              semanticLabel: 'Imagen del grupo',
              errorBuilder: (_, __, ___) =>
                  const Text('No se puede mostrar esta imagen.'),
            ),
          if (model.imageError case final message?) Text(message),
          if (archived) const Text('Grupo archivado · Solo lectura'),
          TextField(
            controller: _nameController,
            readOnly: !editing || !editable,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Nombre del grupo'),
          ),
          TextField(
            controller: _descController,
            readOnly: !editing || !editable,
            maxLength: 500,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Descripción'),
          ),
          if (editing) ...[
            FilledButton.icon(
              onPressed: editable ? _save : null,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Actualizar datos'),
            ),
            TextButton(
              onPressed: editable ? () => _setEditing(false) : null,
              child: const Text('Descartar'),
            ),
          ] else if (admin && !archived)
            FilledButton.icon(
              onPressed: editable ? () => _setEditing(true) : null,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Editar datos'),
            ),
          if (admin)
            TextButton(
              onPressed: model.busy ? null : _confirmDeletion,
              child: Text(
                'Eliminar grupo',
                style: TextStyle(color: colorScheme.error),
              ),
            ),
        ],
      ],
    );
  }

  Future<void> _leave() async {
    final name = model.group?['name'] as String?;
    if (name == null ||
        !await confirmGroupDeparture(
          context,
          name,
          widget.repository,
          widget.groupId,
        ) ||
        !mounted)
      return;
    if (await model.leave() && mounted) {
      Navigator.pop(context);
      return;
    }
    if (mounted && model.error != null)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(model.error!)));
  }

  Future<void> _save() async {
    if (await model.save(_nameController.text, _descController.text) &&
        mounted) {
      _setEditing(false);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Cambios guardados.')));
    }
  }

  Future<void> _confirmDeletion() async {
    final name = model.group!['name'] as String;
    var typed = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (_, refresh) => AlertDialog(
          title: const Text('¿Eliminar el grupo?'),
          content: TextField(
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Escribe el nombre exacto',
              helperText: name,
            ),
            onChanged: (value) => refresh(() => typed = value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: typed == name
                  ? () => Navigator.pop(dialog, true)
                  : null,
              child: const Text('Eliminar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    if (await model.delete(typed) && mounted) Navigator.pop(context);
  }
}
