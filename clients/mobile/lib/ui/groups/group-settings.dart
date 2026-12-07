import 'group-access-panel.dart';

import 'package:flutter/material.dart';

import 'invitation-panel.dart';
import '../../data/files/channel_files_api.dart';
import '../theme/app-theme-extension.dart';

class GroupSettingsScreen extends StatefulWidget {
  const GroupSettingsScreen({
    super.key,
    required this.api,
    required this.groupId,
  });
  final ChannelFilesApi api;
  final String groupId;

  @override
  State<GroupSettingsScreen> createState() => _GroupSettingsScreenState();
}

class _GroupSettingsScreenState extends State<GroupSettingsScreen> {
  // Controladores para la pestaña General
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descController = TextEditingController();

  // Controladores para otras pestañas
  final TextEditingController _newChannelController = TextEditingController();
  int _accessVersion = 0;

  String _channelType = 'text';

  Map<String, dynamic>? _group;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => _run(() async {
    final group = await widget.api.group(widget.groupId);
    if (mounted) _display(group);
  });

  void _display(Map<String, dynamic> group) {
    _group = group;
    _nameController.text = group['name'] as String;
    _descController.text = group['description'] as String? ?? '';
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted)
        setState(
          () => _error = e is FilesFailure ? e.message : 'No se pudo confirmar la operación. Vuelve a consultar el grupo.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _newChannelController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final appColors = theme.extension<AppThemeColors>()!;

    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: colorScheme.surface,
          foregroundColor: colorScheme.onSurface,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          leadingWidth: 160,
          leading: TextButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: Icon(
              Icons.arrow_back,
              color: colorScheme.onSurface,
              size: 20,
            ),
            label: Text(
              'Volver al grupo',
              style: TextStyle(color: colorScheme.onSurface, fontSize: 14),
            ),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.centerLeft,
            ),
          ),
          title: Text(
            'Configuración del grupo',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 16.0, top: 10, bottom: 10),
              child: OutlinedButton(
                onPressed: _busy || _group == null ? null : _leave,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.onSurface,
                  side: BorderSide(color: colorScheme.outline),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text('Abandonar grupo'),
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(kTextTabBarHeight + 1),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  labelColor: colorScheme.primary,
                  labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                  unselectedLabelColor: colorScheme.onSurfaceVariant,
                  unselectedLabelStyle: const TextStyle(
                    fontWeight: FontWeight.normal,
                  ),
                  indicatorColor: colorScheme.primary,
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicatorWeight: 3,
                  dividerColor: Colors.transparent,
                  tabs: const [
                    Tab(text: 'General'),
                    Tab(text: 'Invitaciones'),
                    Tab(text: 'Canales'),
                    Tab(text: 'Miembros y roles'),
                    Tab(text: 'Moderación'),
                  ],
                ),
                Divider(height: 1, color: appColors.divider),
              ],
            ),
          ),
        ),
        body: TabBarView(
          children: [
            _buildGeneralTab(colorScheme, appColors),
            if (_group != null)
              InvitationPanel(
                api: widget.api,
                groupId: widget.groupId,
                archived: _group!['archived_at'] != null,
              )
            else
              const SizedBox.shrink(),
            _buildChannelsTab(colorScheme, appColors),
            for (final moderation in [false, true])
              if (_group != null)
                GroupAccessPanel(
                  key: ValueKey((moderation, _accessVersion)),
                  api: widget.api,
                  groupId: widget.groupId,
                  moderation: moderation,
                  onChanged: () async {
                    await _load();
                    if (mounted) setState(() => _accessVersion++);
                  },
                )
              else
                const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }

  // ===================== PESTAÑA 1: GENERAL =====================
  Widget _buildGeneralTab(ColorScheme colorScheme, AppThemeColors appColors) {
    final group = _group;
    final admin = group?['role'] == 'admin';
    final archived = group?['archived_at'] != null;
    final editable = admin && !archived && !_busy;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) ...[
          Text(_error!, style: TextStyle(color: colorScheme.error)),
          TextButton(
            onPressed: _busy ? null : _load,
            child: const Text('Volver a consultar'),
          ),
        ],
        if (group != null) ...[
          if (archived) const Text('Grupo archivado · Solo lectura'),
          TextField(
            controller: _nameController,
            readOnly: !editable,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Nombre del grupo'),
          ),
          TextField(
            controller: _descController,
            readOnly: !editable,
            maxLength: 500,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Descripción'),
          ),
          if (admin && !archived) ...[
            FilledButton(
              onPressed: editable ? _save : null,
              child: const Text('Guardar cambios'),
            ),
            TextButton(
              onPressed: editable
                  ? () => setState(() {
                      _display(group);
                      _error = null;
                    })
                  : null,
              child: const Text('Descartar'),
            ),
            OutlinedButton(
              onPressed: editable ? () => _confirm(false) : null,
              child: const Text('Archivar grupo'),
            ),
          ],
          if (admin)
            TextButton(
              onPressed: _busy ? null : () => _confirm(true),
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('¿Abandonar el grupo?'),
        content: Text('Perderás el acceso a «${_group!['name']}».'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Abandonar'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    await _run(() async {
      await widget.api.leaveGroup(widget.groupId);
      if (mounted) Navigator.pop(context);
    });
    if (mounted && _error != null)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_error!)));
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.characters.length < 2) {
      setState(() => _error = 'Escribe al menos 2 caracteres para el nombre.');
      return;
    }
    await _run(() async {
      final group = await widget.api.updateGroup(
        widget.groupId,
        name,
        _descController.text.trim(),
      );
      if (!mounted) return;
      _display(group);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Cambios guardados.')));
    });
  }

  Future<void> _confirm(bool deleting) async {
    final name = _group!['name'] as String;
    var typed = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (_, refresh) => AlertDialog(
          title: Text(deleting ? '¿Eliminar el grupo?' : '¿Archivar el grupo?'),
          content: deleting
              ? TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Escribe el nombre exacto',
                    helperText: name,
                  ),
                  onChanged: (value) => refresh(() => typed = value),
                )
              : Text('«$name» quedará en modo de solo lectura.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: (!deleting || typed == name)
                  ? () => Navigator.pop(dialog, true)
                  : null,
              child: Text(deleting ? 'Eliminar' : 'Archivar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      if (deleting) {
        await widget.api.deleteGroup(widget.groupId, typed);
        if (mounted) Navigator.pop(context);
      } else {
        final group = await widget.api.archiveGroup(widget.groupId);
        if (mounted) _display(group);
      }
    });
  }

  Widget _buildChannelsTab(ColorScheme colorScheme, AppThemeColors appColors) {
    return Padding(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: appColors.divider),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Nombre del nuevo canal',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _newChannelController,
                  cursorColor: colorScheme.primary,
                  style: TextStyle(color: colorScheme.onSurface),
                  decoration: _inputDecoration('ej. entregas'),
                ),
                const SizedBox(height: 16),
                Text(
                  'Tipo',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: colorScheme.onSurface,
                  ),
                ),
                Row(
                  children: [
                    Radio<String>(
                      value: 'text',
                      groupValue: _channelType,
                      activeColor: colorScheme.primary,
                      onChanged: (v) => setState(() => _channelType = v!),
                    ),
                    Text(
                      'Texto',
                      style: TextStyle(color: colorScheme.onSurface),
                    ),
                    const SizedBox(width: 16),
                    Radio<String>(
                      value: 'voice',
                      groupValue: _channelType,
                      activeColor: colorScheme.primary,
                      onChanged: (v) => setState(() => _channelType = v!),
                    ),
                    Text('Voz', style: TextStyle(color: colorScheme.onSurface)),
                  ],
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () {
                    // TODO: Crear nuevo canal
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: const Text(
                    'Crear canal',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'CANALES DE TEXTO (0)',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _buildEmptyListContainer(colorScheme, appColors)),
          const SizedBox(height: 24),
          Text(
            'CANALES DE VOZ (0)',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _buildEmptyListContainer(colorScheme, appColors)),
        ],
      ),
    );
  }

  Widget _buildEmptyListContainer(
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border.all(color: appColors.divider),
        borderRadius: BorderRadius.circular(8),
      ),
    );
  }

  // ===================== PESTAÑA 4: MIEMBROS Y ROLES =====================
  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint.isEmpty ? null : hint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    );
  }
}
