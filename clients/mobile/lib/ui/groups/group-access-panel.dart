import 'package:flutter/material.dart';

import '../../data/files/channel_files_api.dart';

const _roles = {
  'member': 'Miembro',
  'moderator': 'Moderador',
  'admin': 'Administrador',
};
const _permissions = {
  'invite_members': 'Invitar integrantes',
  'moderate': 'Moderar integrantes',
  'manage_channels': 'Gestionar canales',
  'manage_projects': 'Gestionar proyectos',
  'manage_roles': 'Gestionar roles',
  'manage_group': 'Gestionar grupo',
};

class GroupAccessPanel extends StatefulWidget {
  const GroupAccessPanel({
    super.key,
    required this.api,
    required this.groupId,
    required this.moderation,
    required this.onChanged,
  });
  final ChannelFilesApi api;
  final String groupId;
  final bool moderation;
  final Future<void> Function() onChanged;
  @override
  State<GroupAccessPanel> createState() => _GroupAccessPanelState();
}

class _GroupAccessPanelState extends State<GroupAccessPanel> {
  List<Map<String, dynamic>> _members = [], _roleRows = [], _bans = [];
  String _myRole = '', _query = '';
  bool _writable = false, _busy = true, _ready = false;
  String? _error;
  bool _can(String permission) => _roleRows.any(
    (r) => r['role'] == _myRole && r['permissions'][permission] == true,
  );
  String _name(Map<String, dynamic> person) =>
      person['display_name'] as String? ?? person['user_id'] as String;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
      _ready = false;
    });
    try {
      final api = widget.api, id = widget.groupId;
      final detail = await api.group(id);
      final roles = await api.roles(id);
      final role = detail['role'] as String;
      final moderate = roles.any(
        (r) => r['role'] == role && r['permissions']['moderate'] == true,
      );
      final members = !widget.moderation || moderate
          ? await api.members(id)
          : <Map<String, dynamic>>[];
      final bans = widget.moderation && moderate
          ? await api.bans(id)
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _myRole = role;
        _writable = detail['archived_at'] == null;
        _members = members;
        _roleRows = roles;
        _bans = bans;
        _ready = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(Object error) => error is FilesFailure
      ? error.message
      : 'No se pudo confirmar la operación. Actualiza los datos.';
  Future<void> _apply(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) await widget.onChanged();
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _confirm(String title, String text, {bool reason = false}) {
    var value = '';
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text),
              if (reason)
                TextField(
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Motivo (opcional)',
                  ),
                  onChanged: (s) => value = s.trim(),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, value),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
  }

  Future<void> _role(Map<String, dynamic> member, String next) async {
    final ok = await _confirm(
      '¿Cambiar rol?',
      '${_name(member)} tendrá el rol ${_roles[next]}.',
    );
    if (ok != null && mounted)
      await _apply(
        () => widget.api.changeMemberRole(
          widget.groupId,
          member['user_id'],
          next,
        ),
      );
  }

  Future<void> _moderate(Map<String, dynamic> member, bool ban) async {
    final reason = await _confirm(
      ban ? '¿Bloquear integrante?' : '¿Expulsar integrante?',
      ban
          ? '${_name(member)} perderá el acceso y no podrá volver mientras esté bloqueado.'
          : '${_name(member)} saldrá del grupo y podrá volver con una invitación válida.',
      reason: true,
    );
    if (reason != null && mounted)
      await _apply(
        () => widget.api.moderateMember(
          widget.groupId,
          member['user_id'],
          ban: ban,
          reason: reason,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final editable = !_busy && _writable;
    final rank = const {'member': 0, 'moderator': 1, 'admin': 2};
    final matches = _members.where(
      (m) =>
          _name(m).toLowerCase().contains(_query.toLowerCase()) ||
          m['user_id'].toString().contains(_query),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _busy ? null : _load,
            child: const Text('Actualizar'),
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_ready && widget.moderation && !_can('moderate'))
          const Text('Tu rol no tiene permiso para moderar.'),
        if (_ready && (!widget.moderation || _can('moderate'))) ...[
          TextField(
            decoration: const InputDecoration(
              labelText: 'Buscar por nombre o identificador',
            ),
            onChanged: (s) => setState(() => _query = s),
          ),
          if (matches.isEmpty) const Text('Sin integrantes que coincidan.'),
          for (final m in matches)
            ListTile(
              title: Text(_name(m)),
              subtitle: Text(_roles[m['role']] ?? ''),
              trailing: widget.moderation
                  ? (editable && (rank[_myRole] ?? -1) > (rank[m['role']] ?? 3)
                        ? PopupMenuButton<bool>(
                            tooltip: 'Moderar integrante',
                            onSelected: (ban) => _moderate(m, ban),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: false,
                                child: Text('Expulsar'),
                              ),
                              PopupMenuItem(
                                value: true,
                                child: Text('Bloquear'),
                              ),
                            ],
                          )
                        : null)
                  : (editable && _can('manage_roles')
                        ? PopupMenuButton<String>(
                            tooltip: 'Cambiar rol',
                            onSelected: (role) => _role(m, role),
                            itemBuilder: (_) => [
                              for (final role in _roles.entries)
                                if (role.key != m['role'])
                                  PopupMenuItem(
                                    value: role.key,
                                    child: Text(role.value),
                                  ),
                            ],
                          )
                        : null),
            ),
          if (!widget.moderation) ...[
            const Divider(),
            const Text('Permisos por rol'),
            for (final row in _roleRows)
              ExpansionTile(
                title: Text(_roles[row['role']] ?? ''),
                children: [
                  for (final permission in _permissions.entries)
                    SwitchListTile(
                      title: Text(permission.value),
                      value: row['permissions'][permission.key] == true,
                      onChanged:
                          editable &&
                              _can('manage_roles') &&
                              !{
                                'manage_group',
                                'manage_roles',
                              }.contains(permission.key)
                          ? (enabled) => _apply(
                              () => widget.api.setRolePermission(
                                widget.groupId,
                                row['role'],
                                permission.key,
                                enabled,
                              ),
                            )
                          : null,
                    ),
                ],
              ),
          ] else ...[
            const Divider(),
            const Text('Personas bloqueadas'),
            if (_bans.isEmpty) const Text('No hay personas bloqueadas.'),
            for (final ban in _bans)
              ListTile(
                title: Text(_name(ban)),
                subtitle: Text(
                  ban['reason'] as String? ?? 'Sin motivo indicado',
                ),
                trailing: TextButton(
                  onPressed: editable
                      ? () async {
                          final ok = await _confirm(
                            '¿Levantar bloqueo?',
                            '${_name(ban)} podrá volver a unirse con una invitación válida.',
                          );
                          if (ok != null && mounted)
                            await _apply(
                              () => widget.api.unbanMember(
                                widget.groupId,
                                ban['user_id'],
                              ),
                            );
                        }
                      : null,
                  child: const Text('Desbloquear'),
                ),
              ),
          ],
        ],
      ],
    );
  }
}
