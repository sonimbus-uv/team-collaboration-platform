import 'package:flutter/material.dart';

import '../../data/groups/groupRepository.dart';
import '../../ViewModels/groups/groupAccessPanelViewModel.dart';
import '../profile/profile_avatar.dart';

const _roles = {
  'member': 'Miembro',
  'moderator': 'Moderador',
  'admin': 'Administrador',
};

class GroupAccessPanel extends StatefulWidget {
  const GroupAccessPanel({
    super.key,
    required this.repository,
    required this.groupId,
    required this.moderation,
    required this.onChanged,
  });
  final GroupRepository repository;
  final String groupId;
  final bool moderation;
  final Future<void> Function() onChanged;
  @override
  State<GroupAccessPanel> createState() => _GroupAccessPanelState();
}

class _GroupAccessPanelState extends State<GroupAccessPanel> {
  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  late final GroupAccessPanelViewModel model;

  @override
  void initState() {
    super.initState();
    model = GroupAccessPanelViewModel(
      widget.repository,
      widget.groupId,
      widget.moderation,
    )..addListener(_refresh);
    model.load();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _refreshAfter(Future<bool> result) async {
    if (await result && mounted) await widget.onChanged();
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
      '${model.name(member)} tendrá el rol ${_roles[next]}.',
    );
    if (ok != null && mounted)
      await _refreshAfter(model.changeRole(member['user_id'], next));
  }

  Future<void> _pickRole(Map<String, dynamic> member) async {
    final next = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text('Cambiar rol de ${model.name(member)}'),
        children: [
          for (final role in _roles.entries)
            if (role.key != member['role'])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, role.key),
                child: Text(role.value),
              ),
        ],
      ),
    );
    if (next != null && mounted) await _role(member, next);
  }

  Future<void> _moderate(Map<String, dynamic> member, bool ban) async {
    final reason = await _confirm(
      ban ? '¿Bloquear integrante?' : '¿Expulsar integrante?',
      ban
          ? '${model.name(member)} perderá el acceso y no podrá volver mientras esté bloqueado.'
          : '${model.name(member)} saldrá del grupo y podrá volver con una invitación válida.',
      reason: true,
    );
    if (reason != null && mounted)
      await _refreshAfter(model.moderateMember(member['user_id'], ban, reason));
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: model.busy ? null : model.load,
            child: const Text('Actualizar'),
          ),
        ),
        if (model.busy) const LinearProgressIndicator(),
        if (model.error != null)
          Text(
            model.error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (model.ready && widget.moderation && !model.canViewModeration)
          const Text('Tu rol no tiene permiso para moderar.'),
        if (model.ready && (!widget.moderation || model.canViewModeration)) ...[
          TextField(
            decoration: const InputDecoration(
              labelText: 'Buscar por nombre o identificador',
            ),
            onChanged: model.filter,
          ),
          if (model.matches.isEmpty)
            const Text('Sin integrantes que coincidan.'),
          for (final m in model.matches)
            ListTile(
              leading: ProfileAvatar(
                avatarId: m['avatar_id'] as String?,
                name: model.name(m),
              ),
              title: Text(model.name(m)),
              subtitle: Text(_roles[m['role']] ?? ''),
              onLongPress:
                  !widget.moderation &&
                      model.canChangeRole(m['role'] as String?)
                  ? () => _pickRole(m)
                  : null,
              trailing:
                  widget.moderation && model.canModerate(m['role'] as String?)
                  ? PopupMenuButton<bool>(
                      tooltip: 'Moderar integrante',
                      onSelected: (ban) => _moderate(m, ban),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: false, child: Text('Expulsar')),
                        PopupMenuItem(value: true, child: Text('Bloquear')),
                      ],
                    )
                  : null,
            ),
          if (widget.moderation) ...[
            const Divider(),
            const Text('Personas bloqueadas'),
            if (model.bans.isEmpty) const Text('No hay personas bloqueadas.'),
            for (final ban in model.bans)
              ListTile(
                title: Text(model.name(ban)),
                subtitle: Text(
                  ban['reason'] as String? ?? 'Sin motivo indicado',
                ),
                trailing: TextButton(
                  onPressed: model.canModifyModeration
                      ? () async {
                          final ok = await _confirm(
                            '¿Levantar bloqueo?',
                            '${model.name(ban)} podrá volver a unirse con una invitación válida.',
                          );
                          if (ok != null && mounted)
                            await _refreshAfter(model.unban(ban['user_id']));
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
