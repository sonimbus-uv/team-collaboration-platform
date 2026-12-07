import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/files/channel_files_api.dart';

class InvitationPanel extends StatefulWidget {
  const InvitationPanel({
    super.key,
    required this.api,
    required this.groupId,
    required this.archived,
  });
  final ChannelFilesApi api;
  final String groupId;
  final bool archived;

  @override
  State<InvitationPanel> createState() => _InvitationPanelState();
}

class _InvitationPanelState extends State<InvitationPanel> {
  List<Map<String, dynamic>>? _items;
  bool _busy = false;
  String? _error;
  int _seconds = 86400;
  int _uses = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted)
        setState(
          () => _error = e is FilesFailure ? e.message : 'No se pudo confirmar la operación. Actualiza las invitaciones.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() => _perform(() async {
    final rows = await widget.api.invitations(widget.groupId);
    if (mounted) _items = rows;
  });

  Future<void> _create() => _perform(() async {
    final row = await widget.api.createInvitation(
      widget.groupId,
      _seconds,
      _uses == 0 ? null : _uses,
    );
    if (mounted) _items = [row, ...?_items];
  });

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
    await _perform(() async {
      await widget.api.revokeInvitation(widget.groupId, row['id'] as String);
      if (mounted)
        _items = _items!.where((item) => item['id'] != row['id']).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _busy ? null : _load,
            child: const Text('Actualizar invitaciones'),
          ),
        ),
        if (_items != null && !widget.archived) ...[
          DropdownButtonFormField<int>(
            initialValue: _uses,
            decoration: const InputDecoration(labelText: 'Usos máximos'),
            items: const [
              DropdownMenuItem(value: 1, child: Text('1 uso')),
              DropdownMenuItem(value: 5, child: Text('5 usos')),
              DropdownMenuItem(value: 10, child: Text('10 usos')),
              DropdownMenuItem(value: 0, child: Text('Sin límite')),
            ],
            onChanged: _busy ? null : (v) => setState(() => _uses = v!),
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
            onChanged: _busy ? null : (v) => setState(() => _seconds = v!),
          ),
          FilledButton(
            onPressed: _busy ? null : _create,
            child: const Text('Generar código'),
          ),
        ],
        if (_items?.isEmpty == true) const Text('No hay invitaciones activas.'),
        for (final row in _items ?? <Map<String, dynamic>>[])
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
                      onPressed: _busy ? null : () => _revoke(row),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
