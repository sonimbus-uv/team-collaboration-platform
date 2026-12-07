import 'package:flutter/material.dart';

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
  final TextEditingController _memberSearchController = TextEditingController();

  String _channelType = 'text';
  String _inviteMaxUses = '1 uso';
  String _inviteExpiration = '1 día';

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
    _memberSearchController.dispose();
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
                onPressed: () {
                  // TODO: Lógica para abandonar grupo
                },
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
            _buildInvitationsTab(colorScheme, appColors),
            _buildChannelsTab(colorScheme, appColors),
            _buildMembersTab(colorScheme, appColors),
            _buildModerationTab(colorScheme, appColors),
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

  Widget _buildInvitationsTab(
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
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
                _buildDropdownCol(
                  'Usos máximos',
                  ['1 uso', '5 usos', '10 usos', 'Sin límite'],
                  _inviteMaxUses,
                  (v) => setState(() => _inviteMaxUses = v!),
                  colorScheme,
                ),
                const SizedBox(height: 16),
                _buildDropdownCol(
                  'Caduca en',
                  ['1 hora', '1 día', '7 días', 'Nunca'],
                  _inviteExpiration,
                  (v) => setState(() => _inviteExpiration = v!),
                  colorScheme,
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () {
                    // TODO: Generar código de invitación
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
                    'Generar código',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _buildMobileEmptyState(
            icon: Icons.mark_email_unread_outlined,
            message: 'Todavía no hay invitaciones',
            colorScheme: colorScheme,
            appColors: appColors,
          ),
        ],
      ),
    );
  }

  Widget _buildDropdownCol(
    String label,
    List<String> options,
    String currentValue,
    ValueChanged<String?> onChanged,
    ColorScheme colorScheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(color: colorScheme.outline),
            borderRadius: BorderRadius.circular(8),
            color: colorScheme.surface,
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: currentValue,
              isExpanded: true,
              dropdownColor: colorScheme.surface,
              iconEnabledColor: colorScheme.onSurfaceVariant,
              style: TextStyle(color: colorScheme.onSurface, fontSize: 14),
              items: options
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  // ===================== PESTAÑA 3: CANALES =====================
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
  Widget _buildMembersTab(ColorScheme colorScheme, AppThemeColors appColors) {
    return Padding(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'MIEMBROS (0)',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Buscar miembro',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _memberSearchController,
            cursorColor: colorScheme.primary,
            style: TextStyle(color: colorScheme.onSurface),
            decoration: _inputDecoration('Nombre o correo'),
          ),
          const SizedBox(height: 24),
          _buildMobileEmptyState(
            icon: Icons.group_off_outlined,
            message: 'Sin miembros que mostrar',
            colorScheme: colorScheme,
            appColors: appColors,
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Mostrando 0 de 0',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () {},
                child: Text(
                  'Ver todos',
                  style: TextStyle(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                    decorationColor: colorScheme.primary,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===================== PESTAÑA 5: MODERACIÓN =====================
  Widget _buildModerationTab(
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    return Padding(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'BLOQUEADOS (0)',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Un miembro bloqueado no puede volver a unirse con una invitación. Para expulsar o bloquear a alguien usa la pestaña «Miembros y roles».',
            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 14),
          ),
          const SizedBox(height: 24),
          _buildMobileEmptyState(
            icon: Icons.block,
            message: 'No hay miembros bloqueados',
            colorScheme: colorScheme,
            appColors: appColors,
          ),
        ],
      ),
    );
  }

  // ===================== UTILIDADES =====================
  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint.isEmpty ? null : hint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    );
  }

  Widget _buildMobileEmptyState({
    required IconData icon,
    required String message,
    required ColorScheme colorScheme,
    required AppThemeColors appColors,
  }) {
    return Expanded(
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: colorScheme.surface,
          border: Border.all(color: appColors.divider),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 40, color: colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              message,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===================== DIÁLOGO ELIMINAR =====================
}
