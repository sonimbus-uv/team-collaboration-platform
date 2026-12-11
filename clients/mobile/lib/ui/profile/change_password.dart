import 'package:flutter/material.dart';

import '../../ViewModels/profile/profileViewModel.dart';
import '../../data/auth/authRepository.dart';
import '../theme/app-theme-extension.dart';

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key, required this.repository});

  final AuthRepository repository;

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  late final _model = ProfileViewModel(widget.repository);
  final _current = TextEditingController();
  final _replacement = TextEditingController();
  final _confirmation = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _current.dispose();
    _replacement.dispose();
    _confirmation.dispose();
    _scroll.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final result = await _model.changePassword(
      _current.text,
      _replacement.text,
      _confirmation.text,
    );
    if (!mounted) return;
    if (result == PasswordChangeResult.failed) {
      if (_model.passwordError != null &&
          _scroll.hasClients &&
          _scroll.offset > 0) {
        await _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result == PasswordChangeResult.changed
              ? 'Contraseña actualizada. Inicia sesión con tu nueva contraseña.'
              : 'Tu sesión venció. Vuelve a iniciar sesión.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) {
      final enabled = !_model.changingPassword;
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final palette = theme.extension<AppThemeColors>();
      return PopScope(
        canPop: enabled,
        child: Scaffold(
          appBar: AppBar(title: const Text('Cambiar contraseña')),
          body: SafeArea(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              children: [
                if (_model.passwordError case final message?) ...[
                  Semantics(
                    liveRegion: true,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color:
                            palette?.errorBackground ?? colors.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        message,
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                _PasswordInput(
                  label: 'Contraseña actual',
                  controller: _current,
                  enabled: enabled,
                ),
                const SizedBox(height: 16),
                _PasswordInput(
                  label: 'Nueva contraseña',
                  controller: _replacement,
                  enabled: enabled,
                ),
                const SizedBox(height: 6),
                const Text(
                  'De 8 a 128 caracteres, con mayúscula, minúscula, número y símbolo.',
                ),
                const SizedBox(height: 16),
                _PasswordInput(
                  label: 'Confirmar nueva contraseña',
                  controller: _confirmation,
                  enabled: enabled,
                  onSubmitted: enabled ? _submit : null,
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    onPressed: enabled ? _submit : null,
                    child: Text(
                      enabled ? 'Actualizar contraseña' : 'Actualizando…',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _PasswordInput extends StatefulWidget {
  const _PasswordInput({
    required this.label,
    required this.controller,
    required this.enabled,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback? onSubmitted;

  @override
  State<_PasswordInput> createState() => _PasswordInputState();
}

class _PasswordInputState extends State<_PasswordInput> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    enabled: widget.enabled,
    obscureText: _obscured,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: widget.onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    onSubmitted: widget.onSubmitted == null
        ? null
        : (_) => widget.onSubmitted!(),
    decoration: InputDecoration(
      labelText: widget.label,
      suffixIcon: IconButton(
        tooltip: _obscured ? 'Mostrar contraseña' : 'Ocultar contraseña',
        onPressed: widget.enabled
            ? () => setState(() => _obscured = !_obscured)
            : null,
        icon: Icon(
          _obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
      ),
    ),
  );
}
