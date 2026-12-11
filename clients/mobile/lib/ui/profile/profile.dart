import 'package:flutter/material.dart';

import '../../ViewModels/profile/contactEmailViewModel.dart';
import '../../ViewModels/profile/profileViewModel.dart';
import '../../data/auth/authRepository.dart';
import '../shell/workspace_widgets.dart';
import '../theme/app-theme-extension.dart';
import '../theme/theme-scope.dart';
import 'change_password.dart';
import 'contact-email.dart';
import 'profile_avatar.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.repository,
    this.embedded = false,
  });
  final AuthRepository repository;
  final bool embedded;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _model = ProfileViewModel(widget.repository);
  late final _contact = ContactEmailViewModel(widget.repository);
  late final _details = Listenable.merge([_model, _contact]);

  // Controladores de texto
  final _linkPassword = TextEditingController();
  final _nameController = TextEditingController();

  // Estados visuales
  String? _selectedAvatar;
  bool _editingProfile = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _contact.load();
  }

  Future<void> _loadProfile() async {
    final loaded = await _model.loadProfile();
    if (loaded && mounted) setState(_restoreProfileFields);
  }

  Future<void> _saveProfile() async {
    final saved = await _model.saveProfile(
      _nameController.text,
      _selectedAvatar,
    );
    if (saved && mounted) {
      FocusScope.of(context).unfocus();
      setState(() {
        _editingProfile = false;
        _restoreProfileFields();
      });
    }
  }

  void _setEditing(bool editing) {
    if (!editing) FocusScope.of(context).unfocus();
    _model.clearProfileMessage();
    setState(() {
      _restoreProfileFields();
      _editingProfile = editing;
    });
  }

  Future<void> _openContactEmail() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ContactEmailScreen(repository: widget.repository),
      ),
    );
    if (mounted) await _contact.load();
  }

  void _restoreProfileFields() {
    _nameController.text = _model.profile?.displayName ?? '';
    _selectedAvatar = _model.profile?.avatarId;
  }

  @override
  void dispose() {
    _linkPassword.dispose();
    _model.dispose();
    _contact.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _showLogoutConfirmation() {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = Theme.of(context).extension<AppThemeColors>()!;

    _model.clearLogoutError();
    showDialog(
      barrierDismissible: false,
      context: context,
      builder: (BuildContext dialogContext) {
        return ListenableBuilder(
          listenable: _model,
          builder: (context, child) => PopScope(
            canPop: !_model.isLoggingOut,
            child: AlertDialog(
              backgroundColor: colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: appColors.divider),
              ),
              title: Text(
                '¿Cerrar sesión?',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: colorScheme.onSurface,
                ),
              ),
              content: Text(
                _model.logoutError ?? 'Tendrás que volver a iniciar sesión para ver tus grupos y mensajes en este equipo.',
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
              actionsPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              actions: [
                TextButton(
                  onPressed: _model.isLoggingOut
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: colorScheme.onSurfaceVariant,
                  ),
                  child: const Text(
                    'Cancelar',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                ElevatedButton(
                  onPressed: _model.isLoggingOut
                      ? null
                      : () async {
                          await _model.logout();
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    _model.isLoggingOut ? 'Cerrando sesión…' : 'Cerrar sesión',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = theme.extension<AppThemeColors>()!;

    return ListenableBuilder(
      listenable: _details,
      builder: (context, _) {
        final content = SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const WorkspaceHeading(
                title: 'Mi perfil',
                description:
                    'Personaliza cómo apareces y administra tu cuenta.',
              ),
              const SizedBox(height: 16),
              _buildProfileDataCard(colors, palette),
              const SizedBox(height: 10),
              WorkspacePanel(
                title: 'Apariencia',
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Modo oscuro',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    value: ThemeScope.of(context).isDark,
                    onChanged: (enabled) => ThemeScope.of(
                      context,
                    ).setThemeMode(enabled ? ThemeMode.dark : ThemeMode.light),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              WorkspacePanel(
                title: 'Cuenta',
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Cambiar contraseña',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ChangePasswordScreen(repository: widget.repository),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  _accountSection(
                    'Vinculación con Google',
                    _buildConnections(),
                  ),
                  const Divider(height: 1),
                  _accountSection(
                    'Sesión',
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilledButton(
                        onPressed: _showLogoutConfirmation,
                        child: const Text('Cerrar sesión'),
                      ),
                    ),
                    initiallyExpanded: !widget.embedded,
                  ),
                ],
              ),
            ],
          ),
        );
        return PopScope(
          canPop: !_model.connectionsBusy,
          child: AbsorbPointer(
            absorbing: _model.connectionsBusy,
            child: widget.embedded
                ? content
                : Scaffold(appBar: AppBar(), body: content),
          ),
        );
      },
    );
  }

  Widget _accountSection(
    String title,
    Widget child, {
    bool initiallyExpanded = false,
  }) => ExpansionTile(
    key: PageStorageKey(title),
    initiallyExpanded: initiallyExpanded,
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 10),
    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    shape: const Border(),
    collapsedShape: const Border(),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    children: [child],
  );

  Widget _buildProfileDataCard(ColorScheme colors, AppThemeColors palette) {
    final contact = _contact.contact;
    final email = contact?.verified == true
        ? contact?.email
        : contact?.pending ?? contact?.email;
    final emailText =
        email ??
        switch ((_contact.busy, contact == null)) {
          (true, true) => 'Consultando correo…',
          (false, true) => 'No se pudo consultar el correo.',
          _ => 'Sin correo de contacto',
        };

    return WorkspacePanel(
      title: 'Datos del perfil',
      children: [
        Row(
          children: [
            ProfileAvatar(radius: 26, avatarId: _selectedAvatar),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!_editingProfile)
                    Text(
                      _model.profile?.displayName ?? 'Sin nombre',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  Text(
                    emailText,
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                  if (email != null && contact?.verified == false)
                    Text(
                      'Pendiente de verificar',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
        if (_editingProfile) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _nameController,
            enabled: !_model.profileBusy,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'Nombre',
              fillColor: Theme.of(context).scaffoldBackgroundColor,
            ),
          ),
          const SizedBox(height: 14),
          Text('Foto de perfil', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (var index = 0; index < profileAvatarOptions.length; index++)
                _buildAvatarOption(index, colors, palette),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (_editingProfile) ...[
              FilledButton(
                onPressed: _model.profileBusy ? null : _saveProfile,
                child: const Text('Guardar perfil'),
              ),
              OutlinedButton(
                onPressed: _model.profileBusy ? null : () => _setEditing(false),
                child: const Text('Descartar'),
              ),
            ] else ...[
              FilledButton(
                onPressed: _model.profileBusy
                    ? null
                    : (_model.profile == null
                          ? _loadProfile
                          : () => _setEditing(true)),
                child: Text(
                  _model.profile == null && !_model.profileBusy
                      ? 'Volver a cargar'
                      : 'Editar perfil',
                ),
              ),
              if (contact?.verified == false)
                OutlinedButton(
                  onPressed: _openContactEmail,
                  child: const Text('Verificar correo'),
                )
              else if (contact == null && !_contact.busy)
                OutlinedButton(
                  onPressed: _contact.load,
                  child: const Text('Reintentar correo'),
                ),
            ],
          ],
        ),
        if (_model.profileBusy) const LinearProgressIndicator(),
        if (_model.profileMessage case final message?) Text(message),
      ],
    );
  }

  Widget _buildConnections() {
    final connection = _model.connection;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_model.connectionsLoaded)
          Text(
            connection == null
                ? 'Google sin vincular'
                : 'Google vinculado${connection.email == null ? '' : ' · ${connection.email}'}',
          ),
        TextButton(
          onPressed: _model.connectionsBusy ? null : _model.loadConnections,
          child: const Text('Consultar vinculación'),
        ),
        if (_model.needsPassword)
          TextField(
            controller: _linkPassword,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Contraseña de Sonimbus',
            ),
          ),
        if (_model.connectionsLoaded && connection == null)
          OutlinedButton(
            onPressed: _model.connectionsBusy
                ? null
                : () {
                    final password = _linkPassword.text;
                    _linkPassword.clear();
                    _model.linkGoogle(password: password);
                  },
            child: Text(
              _model.needsPassword
                  ? 'Confirmar y vincular Google'
                  : 'Vincular Google',
            ),
          ),
        if (_model.connectionsBusy) const LinearProgressIndicator(),
        if (_model.connectionMessage != null) Text(_model.connectionMessage!),
      ],
    );
  }

  Widget _buildAvatarOption(
    int index,
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    final avatar = profileAvatarOptions[index];
    final isSelected = _selectedAvatar == avatar.$1;
    return Semantics(
      button: true,
      selected: isSelected,
      label: avatar.$2,
      child: Tooltip(
        message: avatar.$2,
        excludeFromSemantics: true,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _model.profileBusy || _model.profile == null
              ? null
              : () => setState(() => _selectedAvatar = avatar.$1),
          child: Ink(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isSelected ? appColors.selectedItem : appColors.highlight,
              border: Border.all(
                color: isSelected ? colorScheme.primary : colorScheme.outline,
                width: isSelected ? 2.5 : 1,
              ),
            ),
            child: Center(child: Text(avatar.$3)),
          ),
        ),
      ),
    );
  }
}
