import 'package:flutter/material.dart';

import '../../data/auth/authApiClient.dart';
import '../../data/auth/authRepository.dart';
import '../../utilities/app_errors.dart';
import '../profile/profile.dart';
import '../profile/profile_avatar.dart';
import '../theme/app-theme-extension.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.auth,
    required this.loading,
    required this.onCreate,
    required this.onJoin,
    required this.onRetry,
    this.error,
  });

  final AuthRepository auth;
  final bool loading;
  final String? error;
  final VoidCallback onCreate, onJoin, onRetry;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  late Future<AuthProfile?> _profile = _loadProfile();

  Future<AuthProfile?> _loadProfile() async {
    try {
      return await widget.auth.profile();
    } catch (failure, stack) {
      AppErrors.record('welcome.profile', failure, stack);
      return null;
    }
  }

  Future<void> _openProfile() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => ProfileScreen(repository: widget.auth)),
    );
    if (!mounted) return;
    final profile = _loadProfile();
    setState(() {
      _profile = profile;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = theme.extension<AppThemeColors>() ?? AppThemeColors.light;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 64,
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            _WelcomeIcon(Icons.cloud_outlined, compact: true),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'Sonimbus',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: FutureBuilder<AuthProfile?>(
              future: _profile,
              builder: (context, snapshot) {
                final profile = snapshot.data;
                return OutlinedButton.icon(
                  onPressed: _openProfile,
                  icon: profile == null
                      ? const Icon(Icons.person_outline, size: 20)
                      : ProfileAvatar(
                          name: profile.displayName ?? '',
                          avatarId: profile.avatarId,
                          radius: 13,
                        ),
                  label: const Text('Mi perfil'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: palette.highlight,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    side: BorderSide(color: palette.divider),
                    minimumSize: const Size(0, 42),
                  ),
                );
              },
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(
            height: 1,
            color: palette.divider.withValues(alpha: .35),
          ),
        ),
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(
                colors.primary.withValues(alpha: .07),
                colors.surface,
              ),
              colors.surface,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: widget.loading
                  ? const CircularProgressIndicator()
                  : widget.error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(widget.error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: widget.onRetry,
                            child: const Text('Reintentar'),
                          ),
                        ],
                      ),
                    )
                  : Align(
                      alignment: Alignment.topCenter,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  const TextSpan(text: '¡Bienvenido a\n'),
                                  TextSpan(
                                    text: 'Sonimbus!',
                                    style: TextStyle(color: colors.primary),
                                  ),
                                ],
                              ),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                height: 1.12,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Tu cuenta está lista. Elige cómo empezar a trabajar en equipo.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 24),
                            _WelcomeAction(
                              icon: Icons.groups_outlined,
                              title: 'Crea un grupo para tu equipo',
                              description: 'Abre un espacio para tu proyecto e invita a tus compañeros.',
                              label: 'Crear un grupo',
                              onTap: widget.onCreate,
                              primary: true,
                            ),
                            const SizedBox(height: 12),
                            _WelcomeAction(
                              icon: Icons.mail_outline,
                              title: 'Únete a un grupo',
                              description: 'Usa tu código de invitación para unirte a un grupo existente.',
                              label: 'Unirme con un código',
                              onTap: widget.onJoin,
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomeIcon extends StatelessWidget {
  const _WelcomeIcon(this.icon, {this.compact = false});
  final IconData icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<AppThemeColors>() ?? AppThemeColors.light;
    return Container(
      width: compact ? 34 : 42,
      height: compact ? 34 : 42,
      decoration: BoxDecoration(
        color: palette.selectedItem,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        icon,
        color: theme.colorScheme.primary,
        size: compact ? 18 : 21,
      ),
    );
  }
}

class _WelcomeAction extends StatelessWidget {
  const _WelcomeAction({
    required this.icon,
    required this.title,
    required this.description,
    required this.label,
    required this.onTap,
    this.primary = false,
  });
  final IconData icon;
  final String title, description, label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = theme.extension<AppThemeColors>() ?? AppThemeColors.light;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: primary ? palette.highlight : theme.scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _WelcomeIcon(icon),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (primary)
            FilledButton.icon(
              onPressed: onTap,
              label: Text(label),
              icon: const Icon(Icons.arrow_forward, size: 18),
              iconAlignment: IconAlignment.end,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: shape,
              ),
            )
          else
            OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: shape,
                backgroundColor: colors.surface,
                side: BorderSide(color: palette.divider),
              ),
              child: Text(label),
            ),
        ],
      ),
    );
  }
}
