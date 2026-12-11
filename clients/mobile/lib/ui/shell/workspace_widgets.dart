import 'package:flutter/material.dart';

import '../theme/app-theme-extension.dart';

class WorkspaceHeading extends StatelessWidget {
  const WorkspaceHeading({
    super.key,
    required this.title,
    this.description,
    this.group,
  });

  final String title;
  final String? description;
  final String? group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (group case final name?) ...[
          Text(
            name,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          title,
          style: theme.textTheme.headlineLarge?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
          ),
        ),
        if (description case final text?) ...[
          const SizedBox(height: 6),
          Text(
            text,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class WorkspacePanel extends StatelessWidget {
  const WorkspacePanel({
    super.key,
    this.title,
    this.action,
    this.emphasized = false,
    required this.children,
  });

  final String? title;
  final Widget? action;
  final bool emphasized;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppThemeColors>() ?? AppThemeColors.light;
    final border = BorderRadius.circular(17);
    return Material(
      color: emphasized ? colors.highlight : theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: border,
        side: BorderSide(color: colors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title case final heading?) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      heading,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  ?action,
                ],
              ),
              const SizedBox(height: 8),
            ],
            ...children,
          ],
        ),
      ),
    );
  }
}

class WorkspaceIcon extends StatelessWidget {
  const WorkspaceIcon(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppThemeColors>() ?? AppThemeColors.light;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: colors.selectedItem,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, color: theme.colorScheme.primary, size: 21),
    );
  }
}

class WorkspaceRow extends StatelessWidget {
  const WorkspaceRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.showChevron = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool showChevron;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    enabled: onTap != null,
    leading: WorkspaceIcon(icon),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing:
        trailing ??
        (showChevron ? const Icon(Icons.chevron_right, size: 19) : null),
    onTap: onTap,
  );
}
