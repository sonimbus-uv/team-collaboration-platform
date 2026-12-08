import 'package:flutter/material.dart';

import 'contact-email.dart';
import 'visibleProfile.dart';
import '../../data/groups/groupRepository.dart';

import '../../ViewModels/profile/profileViewModel.dart';
import '../../data/auth/authApiClient.dart';
import '../../data/auth/authRepository.dart';
import '../theme/app-theme-extension.dart';
import '../theme/theme-scope.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.repository, this.core});
  final AuthRepository repository;
  final GroupRepository? core;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _model = ProfileViewModel(widget.repository);

  // Controladores de texto
  final _linkPassword = TextEditingController();
  final _nameController = TextEditingController();
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  // Estados visuales
  static const _avatars = <(String?, String, String)>[
    (null, 'Sin avatar', '●'),
    ('sun', 'Sol', '☀'),
    ('mountain', 'Montaña', '⛰'),
    ('wave', 'Ola', '🌊'),
    ('leaf', 'Hoja', '🍃'),
    ('moon', 'Luna', '☾'),
    ('star', 'Estrella', '★'),
  ];
  AuthProfile? _profile;
  String? _selectedAvatar;
  String? _profileMessage;
  bool _profileBusy = true;
  bool _obscureCurrentPwd = true;
  bool _obscureNewPwd = true;
  bool _obscureConfirmPwd = true;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() => _runProfileAction(widget.repository.profile);

  Future<void> _saveProfile() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || name.runes.length > 100) {
      setState(() => _profileMessage = 'Escribe un nombre de 1 a 100 caracteres.');
      return;
    }
    await _runProfileAction(
      () => widget.repository.updateProfile(name, _selectedAvatar),
      success: 'Perfil actualizado.',
    );
  }

  Future<void> _runProfileAction(
    Future<AuthProfile> Function() action, {
    String? success,
  }) async {
    setState(() {
      _profileBusy = true;
      _profileMessage = null;
    });
    try {
      final profile = await action();
      if (!mounted) return;
      _profile = profile;
      _restoreProfileFields();
      _profileMessage = success;
    } on Exception {
      _profileMessage = success == null
          ? 'No se pudo cargar el perfil.'
          : 'No se pudo guardar el perfil.';
    } finally {
      if (mounted) setState(() => _profileBusy = false);
    }
  }

  void _restoreProfileFields() {
    _nameController.text = _profile?.displayName ?? '';
    _selectedAvatar = _profile?.avatarId;
  }

  @override
  void dispose() {
    _linkPassword.dispose();
    _model.dispose();
    _nameController.dispose();
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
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
                          final success = await _model.logout();
                          if (success && dialogContext.mounted) {
                            Navigator.of(dialogContext).pushNamedAndRemoveUntil(
                              '/login',
                              (route) => false,
                            );
                          }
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
    final colorScheme = theme.colorScheme;
    final appColors = theme.extension<AppThemeColors>()!;

    return ListenableBuilder(
      listenable: _model,
      builder: (context, _) => PopScope(
        canPop: !_model.changingPassword && !_model.connectionsBusy,
        child: AbsorbPointer(
          absorbing: _model.changingPassword || _model.connectionsBusy,
          child: Scaffold(
            appBar: AppBar(
              backgroundColor: colorScheme.surface,
              foregroundColor: colorScheme.onSurface,
              elevation: 0,
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Divider(height: 1, color: appColors.divider),
              ),
              title: Text(
                'Mi perfil',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildAppearanceCard(colorScheme, appColors),
                  const SizedBox(height: 20),
                  _buildProfileDataCard(colorScheme, appColors),
                  if(widget.core case final repo?) VisibleProfile(repository:repo),
                  const SizedBox(height: 20),
                  _buildChangePasswordCard(colorScheme, appColors),
                  const SizedBox(height: 20),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.email_outlined),
                    label: const Text('Correo de contacto'),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ContactEmailScreen(repository: widget.repository),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  _buildConnectionsCard(colorScheme, appColors),
                  const SizedBox(height: 20),
                  _buildSessionCard(colorScheme, appColors),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ================= TARJETA 0: APARIENCIA Y ACCESIBILIDAD =================
  Widget _buildAppearanceCard(
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    final themeController = ThemeScope.of(context);
    final isDark = themeController.isDark;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(colorScheme, appColors),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Apariencia',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(
                isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
                color: colorScheme.primary,
              ),
              title: Text(
                'Modo oscuro',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              subtitle: Text(
                isDark ? 'Activado' : 'Desactivado (modo claro)',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
              value: isDark,
              activeThumbColor: colorScheme.onPrimary,
              activeTrackColor: colorScheme.primary,
              inactiveThumbColor: colorScheme.outline,
              inactiveTrackColor: appColors.highlight,
              onChanged: (enabled) {
                themeController.setThemeMode(
                  enabled ? ThemeMode.dark : ThemeMode.light,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ================= TARJETA 1: DATOS DEL PERFIL =================
  Widget _buildProfileDataCard(
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(colorScheme, appColors),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Datos del perfil',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 20),

          // Avatar Actual
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: appColors.selectedItem,
              border: Border.all(color: colorScheme.primary, width: 1.5),
            ),
            alignment: Alignment.center,
            child: Text(
              _avatars
                  .firstWhere((avatar) => avatar.$1 == _selectedAvatar,
                      orElse: () => _avatars.first)
                  .$3,
              style: TextStyle(
                color: colorScheme.primary,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Campo Nombre
          _buildFieldLabel('Nombre', colorScheme),
          TextFormField(
            controller: _nameController,
            enabled: _profile != null && !_profileBusy,
            cursorColor: colorScheme.primary,
            style: TextStyle(color: colorScheme.onSurface),
            decoration: _inputDecoration(),
          ),
          const SizedBox(height: 20),

          // Selección de Avatar
          _buildFieldLabel('Foto de perfil', colorScheme),
          Text(
            'Elige una del paquete.',
            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: List.generate(
              _avatars.length,
              (index) => _buildAvatarOption(index, colorScheme, appColors),
            ),
          ),
          const SizedBox(height: 32),

          // Botones Guardar/Descartar
          Row(
            children: [
              ElevatedButton(
                onPressed: _profileBusy ? null : _profile == null ? _loadProfile : _saveProfile,
                style: _primaryButtonStyle(colorScheme),
                child: Text(_profile == null && !_profileBusy ? 'Volver a cargar' : 'Guardar perfil'),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: _profileBusy || _profile == null
                    ? null
                    : () => setState(_restoreProfileFields),
                style: _secondaryButtonStyle(colorScheme),
                child: const Text('Descartar'),
              ),
            ],
          ),
          if (_profileBusy) const LinearProgressIndicator(),
          if (_profileMessage != null) Text(_profileMessage!),
        ],
      ),
    );
  }

  // ================= TARJETA 2: CAMBIAR CONTRASEÑA =================
  Widget _buildChangePasswordCard(
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(colorScheme, appColors),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Cambiar contraseña',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 20),

          _buildFieldLabel('Contraseña actual', colorScheme),
          _buildPasswordField(
            _currentPasswordController,
            _obscureCurrentPwd,
            () => setState(() => _obscureCurrentPwd = !_obscureCurrentPwd),
            colorScheme,
          ),
          const SizedBox(height: 16),

          _buildFieldLabel('Nueva contraseña', colorScheme),
          _buildPasswordField(
            _newPasswordController,
            _obscureNewPwd,
            () => setState(() => _obscureNewPwd = !_obscureNewPwd),
            colorScheme,
          ),
          const SizedBox(height: 4),
          Text(
            'De 8 a 128 caracteres, con mayúscula, minúscula, número y símbolo.',
            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
          ),
          const SizedBox(height: 16),

          _buildFieldLabel('Confirmar nueva contraseña', colorScheme),
          _buildPasswordField(
            _confirmPasswordController,
            _obscureConfirmPwd,
            () => setState(() => _obscureConfirmPwd = !_obscureConfirmPwd),
            colorScheme,
          ),
          const SizedBox(height: 32),

          if (_model.passwordError != null)
            Text(
              _model.passwordError!,
              style: TextStyle(color: colorScheme.error),
            ),
          OutlinedButton(
            onPressed: _model.changingPassword
                ? null
                : () async {
                    final result = await _model.changePassword(
                      _currentPasswordController.text,
                      _newPasswordController.text,
                      _confirmPasswordController.text,
                    );
                    if (!mounted || result == PasswordChangeResult.failed)
                      return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          result == PasswordChangeResult.changed
                              ? 'Contraseña actualizada. Inicia sesión con tu nueva contraseña.'
                              : 'Tu sesión venció. Vuelve a iniciar sesión.',
                        ),
                      ),
                    );
                    Navigator.of(context)
                        .pushNamedAndRemoveUntil('/login', (_) => false);
                  },
            style: _secondaryButtonStyle(colorScheme),
            child: Text(
              _model.changingPassword
                  ? 'Actualizando…'
                  : 'Actualizar contraseña',
            ),
          ),
        ],
      ),
    );
  }

  // ================= TARJETA 3: SESIÓN =================
  Widget _buildConnectionsCard(ColorScheme colors, AppThemeColors appColors) {
    final connection = _model.connection;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(colors, appColors),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Conexiones',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: colors.onSurface,
            ),
          ),
          if (_model.connectionsLoaded)
            Text(
              connection == null
                  ? 'Google sin vincular'
                  : 'Google vinculado${connection.email == null ? '' : ' · ${connection.email}'}',
            ),
          TextButton(
            onPressed: _model.connectionsBusy ? null : _model.loadConnections,
            child: const Text('Consultar conexiones'),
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
      ),
    );
  }

  Widget _buildSessionCard(ColorScheme colorScheme, AppThemeColors appColors) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: colorScheme.outline,
          style: BorderStyle.solid,
          width: 1.5,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sesión',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Sales de Sonimbus en este equipo.',
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          ElevatedButton(
            onPressed: _showLogoutConfirmation,
            style: _primaryButtonStyle(colorScheme),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
  }

  // ================= COMPONENTES REUTILIZABLES =================

  BoxDecoration _cardDecoration(
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    return BoxDecoration(
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: appColors.divider),
    );
  }

  Widget _buildFieldLabel(String text, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 13,
          color: colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _buildAvatarOption(
    int index,
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    final avatar = _avatars[index];
    final isSelected = _selectedAvatar == avatar.$1;
    return Semantics(
      button: true,
      selected: isSelected,
      label: avatar.$2,
      child: GestureDetector(
        onTap: _profileBusy || _profile == null
            ? null
            : () => setState(() => _selectedAvatar = avatar.$1),
        child: Container(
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
          alignment: Alignment.center,
          child: Text(avatar.$3),
        ),
      ),
    );
  }

  Widget _buildPasswordField(
    TextEditingController controller,
    bool isObscured,
    VoidCallback onToggle,
    ColorScheme colorScheme,
  ) {
    return TextFormField(
      controller: controller,
      enabled: !_model.changingPassword,
      obscureText: isObscured,
      cursorColor: colorScheme.primary,
      style: TextStyle(color: colorScheme.onSurface),
      decoration: _inputDecoration().copyWith(
        suffixIcon: IconButton(
          tooltip: isObscured ? 'Mostrar contraseña' : 'Ocultar contraseña',
          icon: Icon(
            isObscured
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            color: colorScheme.onSurfaceVariant,
            size: 20,
          ),
          onPressed: onToggle,
        ),
      ),
    );
  }

  InputDecoration _inputDecoration() {
    return const InputDecoration(
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }

  ButtonStyle _primaryButtonStyle(ColorScheme colorScheme) {
    return ElevatedButton.styleFrom(
      backgroundColor: colorScheme.primary,
      foregroundColor: colorScheme.onPrimary,
      elevation: 0,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
    );
  }

  ButtonStyle _secondaryButtonStyle(ColorScheme colorScheme) {
    return OutlinedButton.styleFrom(
      foregroundColor: colorScheme.onSurface,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      side: BorderSide(color: colorScheme.outline),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
    );
  }
}
