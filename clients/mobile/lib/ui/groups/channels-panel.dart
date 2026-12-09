import 'package:flutter/material.dart';

import '../../ViewModels/groups/channelsViewModel.dart';
import '../../data/groups/groupRepository.dart';

const _roles = {
  'member': 'Miembro',
  'moderator': 'Moderador',
  'admin': 'Administrador',
};
const _types = {'text': 'Texto', 'voice': 'Voz'};

class ChannelsPanel extends StatefulWidget {
  const ChannelsPanel({
    super.key,
    required this.repository,
    required this.groupId,
  });
  final GroupRepository repository;
  final String groupId;
  @override
  State<ChannelsPanel> createState() => _ChannelsPanelState();
}

class _ChannelsPanelState extends State<ChannelsPanel> {
  late final ChannelsViewModel model;
  @override
  void initState() {
    super.initState();
    model = ChannelsViewModel(widget.repository, widget.groupId)..load();
  }

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _edit([Map<String, dynamic>? channel]) async {
    model.clearError();
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ChannelEditor(model: model, channel: channel),
    );
    if (saved == true && mounted) await model.load();
  }

  Future<void> _delete(Map<String, dynamic> channel) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('¿Eliminar el canal?'),
        content: Text(
          '«${channel['name']}» dejará de estar disponible para el grupo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted)
      await model.delete(channel['id'] as String);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          alignment: WrapAlignment.end,
          children: [
            TextButton(
              onPressed: model.busy ? null : model.load,
              child: const Text('Actualizar canales'),
            ),
            if (model.canManage)
              FilledButton(
                onPressed: model.busy ? null : () => _edit(),
                child: const Text('Crear canal'),
              ),
          ],
        ),
        if (model.busy) const LinearProgressIndicator(),
        if (model.error != null)
          Text(
            model.error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (model.loaded && model.channels.isEmpty)
          const Text('No hay canales visibles.'),
        for (final channel in model.channels)
          ListTile(
            leading: Icon(
              channel['type'] == 'text' ? Icons.tag : Icons.volume_up_outlined,
            ),
            title: Text(channel['name'] as String),
            subtitle: Text(
              '${_types[channel['type']]} · Desde ${_roles[channel['min_role']]}',
            ),
            trailing: model.canManage
                ? PopupMenuButton<String>(
                    enabled: !model.busy,
                    tooltip: 'Opciones del canal',
                    onSelected: (action) {
                      if (action == 'edit') {
                        _edit(channel);
                      } else {
                        _delete(channel);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Editar')),
                      PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                    ],
                  )
                : null,
          ),
      ],
    ),
  );
}

class _ChannelEditor extends StatefulWidget {
  const _ChannelEditor({required this.model, this.channel});
  final ChannelsViewModel model;
  final Map<String, dynamic>? channel;
  @override
  State<_ChannelEditor> createState() => _ChannelEditorState();
}

class _ChannelEditorState extends State<_ChannelEditor> {
  late String name = widget.channel?['name'] as String? ?? '';
  late String description = widget.channel?['description'] as String? ?? '';
  String type = 'text', role = 'member';
  Future<void> _submit() async {
    final ok = await widget.model.save(
      id: widget.channel?['id'] as String?,
      name: name,
      description: description,
      type: type,
      minRole: role,
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model, creating = widget.channel == null;
      return PopScope(
        canPop: !model.busy,
        child: AlertDialog(
          title: Text(creating ? 'Crear canal' : 'Editar canal'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: widget.channel?['name'] as String?,
                  enabled: !model.busy,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Nombre',
                    hintText: 'ej. entregas',
                  ),
                  onChanged: (v) => name = v,
                ),
                TextFormField(
                  initialValue: widget.channel?['description'] as String?,
                  enabled: !model.busy,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Descripción (opcional)',
                  ),
                  onChanged: (v) => description = v,
                ),
                if (creating) ...[
                  DropdownButtonFormField<String>(
                    initialValue: type,
                    decoration: const InputDecoration(
                      labelText: 'Tipo de canal',
                    ),
                    items: [
                      for (final item in _types.entries)
                        DropdownMenuItem(
                          value: item.key,
                          child: Text(item.value),
                        ),
                    ],
                    onChanged: model.busy
                        ? null
                        : (v) => setState(() => type = v!),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: role,
                    decoration: const InputDecoration(labelText: 'Rol mínimo'),
                    items: [
                      for (final item in _roles.entries)
                        DropdownMenuItem(
                          value: item.key,
                          child: Text(item.value),
                        ),
                    ],
                    onChanged: model.busy
                        ? null
                        : (v) => setState(() => role = v!),
                  ),
                ],
                if (model.error != null)
                  Text(
                    model.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: model.busy
                  ? null
                  : () {
                      model.clearError();
                      Navigator.pop(context);
                    },
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: model.busy ? null : _submit,
              child: Text(creating ? 'Crear' : 'Guardar'),
            ),
          ],
        ),
      );
    },
  );
}
