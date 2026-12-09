import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/groups/groupRepository.dart';
import '../../ViewModels/groups/invitationPanelViewModel.dart';

class InvitationPanel extends StatefulWidget {
  const InvitationPanel({
    super.key,
    required this.repository,
    required this.groupId,
    required this.archived,
  });
  final GroupRepository repository;
  final String groupId;
  final bool archived;

  @override
  State<InvitationPanel> createState() => _InvitationPanelState();
}

class _InvitationPanelState extends State<InvitationPanel> {
  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  late final InvitationPanelViewModel model;

  @override
  void initState() {
    super.initState();
    model = InvitationPanelViewModel(widget.repository, widget.groupId)
      ..addListener(_refresh);
    model.load();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  int _seconds = 86400;
  int _uses = 1;

  Future<void> _revoke(Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('¿Revocar la invitación?'),
        content: const Text(
          'Este código dejará de permitir nuevas incorporaciones.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Revocar'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await model.revoke(row['id'] as String);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (model.busy) const LinearProgressIndicator(),
        if (model.error != null)
          Text(
            model.error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: model.busy ? null : model.load,
            child: const Text('Actualizar invitaciones'),
          ),
        ),
        if (model.items != null && !widget.archived) ...[
          DropdownButtonFormField<int>(
            initialValue: _uses,
            decoration: const InputDecoration(labelText: 'Usos máximos'),
            items: const [
              DropdownMenuItem(value: 1, child: Text('1 uso')),
              DropdownMenuItem(value: 5, child: Text('5 usos')),
              DropdownMenuItem(value: 10, child: Text('10 usos')),
              DropdownMenuItem(value: 0, child: Text('Sin límite')),
            ],
            onChanged: model.busy ? null : (v) => setState(() => _uses = v!),
          ),
          DropdownButtonFormField<int>(
            initialValue: _seconds,
            decoration: const InputDecoration(labelText: 'Caduca en'),
            items: const [
              DropdownMenuItem(value: 3600, child: Text('1 hora')),
              DropdownMenuItem(value: 86400, child: Text('1 día')),
              DropdownMenuItem(value: 604800, child: Text('7 días')),
              DropdownMenuItem(value: 2592000, child: Text('30 días')),
            ],
            onChanged: model.busy ? null : (v) => setState(() => _seconds = v!),
          ),
          FilledButton(
            onPressed: model.busy ? null : () => model.create(_seconds, _uses),
            child: const Text('Generar código'),
          ),
        ],
        if (model.items?.isEmpty == true)
          const Text('No hay invitaciones activas.'),
        for (final row in model.items ?? <Map<String, dynamic>>[])
          Card(
            child: ListTile(
              title: SelectableText(row['code'] as String),
              subtitle: Text(
                'Usos: ${row['uses']} / ${row['max_uses'] ?? 'sin límite'}',
              ),
              trailing: Wrap(
                children: [
                  IconButton(
                    tooltip: 'Copiar código',
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: row['code'] as String),
                      );
                      if (context.mounted)
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Código copiado.')),
                        );
                    },
                  ),
                  if (!widget.archived)
                    IconButton(
                      tooltip: 'Revocar invitación',
                      icon: const Icon(Icons.block),
                      onPressed: model.busy ? null : () => _revoke(row),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
