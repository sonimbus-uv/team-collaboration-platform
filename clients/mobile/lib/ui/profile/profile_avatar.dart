import 'package:flutter/material.dart';

import '../theme/app-theme-extension.dart';

const profileAvatarOptions = <(String?, String, String)>[
  (null, 'Sin avatar', '●'),
  ('sun', 'Sol', '☀'),
  ('mountain', 'Montaña', '⛰'),
  ('wave', 'Ola', '🌊'),
  ('leaf', 'Hoja', '🍃'),
  ('moon', 'Luna', '☾'),
  ('star', 'Estrella', '★'),
];

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    this.avatarId,
    this.name = '',
    this.radius = 16,
    this.highlighted = false,
  });

  final String? avatarId;
  final String name;
  final double radius;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = theme.extension<AppThemeColors>();
    final option = avatarId == null
        ? null
        : profileAvatarOptions
              .where((avatar) => avatar.$1 == avatarId)
              .firstOrNull;
    final initial =
        name.trim().characters.firstOrNull ?? profileAvatarOptions.first.$3;
    return CircleAvatar(
      radius: radius,
      backgroundColor: highlighted
          ? colors.primaryContainer
          : palette?.selectedItem ?? colors.surfaceContainerHighest,
      foregroundColor: highlighted ? colors.onPrimaryContainer : colors.primary,
      child: ExcludeSemantics(
        child: Text(
          option?.$3 ?? initial,
          style: TextStyle(fontSize: radius * .85, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
