import 'group-access-panel.dart';

import 'package:flutter/material.dart';

import 'invitation-panel.dart';
import '../../data/groups/groupRepository.dart';
import '../../ViewModels/groups/groupSettingsViewModel.dart';
import '../theme/app-theme-extension.dart';

class GroupSettingsScreen extends StatefulWidget {
  const GroupSettingsScreen({
    super.key,
    required this.repository,
    required this.groupId,
  });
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
    model = GroupSettingsViewModel(widget.repository, widget.groupId)
      ..addListener(_refresh);
    _load();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  // Controladores para la pestaña General
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descController = TextEditingController();

  // Controladores para otras pestañas
  final TextEditingController _newChannelController = TextEditingController();
  int _accessVersion = 0;

  String _channelType = 'text';

  Future<void> _load() async {
    if (await model.load() && mounted) _display();
  }

  void _display() {
    final group = model.group!;
    _nameController.text = group['name'] as String;
    _descController.text = group['description'] as String? ?? '';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _newChannelController.dispose();

    model.dispose();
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
                onPressed: model.busy || model.group == null ? null : _leave,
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
            if (model.group != null)
              InvitationPanel(
                repository: widget.repository,
                groupId: widget.groupId,
                archived: model.archived,
              )
            else
              const SizedBox.shrink(),
            _buildChannelsTab(colorScheme, appColors),
            for (final moderation in [false, true])
              if (model.group != null)
                GroupAccessPanel(
                  key: ValueKey((moderation, _accessVersion)),
                  repository: widget.repository,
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
    final group = model.group;
    final admin = model.admin;
    final archived = model.archived;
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
                      _display();
                      model.clearError();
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
              onPressed: model.busy ? null : () => _confirm(true),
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
        content: Text('Perderás el acceso a «${model.group!['name']}».'),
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
      _display();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Cambios guardados.')));
    }
  }

  Future<void> _confirm(bool deleting) async {
    final name = model.group!['name'] as String;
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
    if (deleting) {
      if (await model.delete(typed) && mounted) Navigator.pop(context);
    } else if (await model.archive() && mounted) {
      _display();
    }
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
