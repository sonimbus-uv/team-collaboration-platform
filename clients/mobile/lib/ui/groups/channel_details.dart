import 'package:flutter/material.dart';

typedef SaveChannelDetails = Future<String?> Function(
  String name,
  String description,
);

class ChannelDetailsTitle extends StatelessWidget {
  const ChannelDetailsTitle({
    super.key,
    required this.name,
    required this.onTap,
    this.textChannel = false,
    this.style,
  });

  final String name;
  final VoidCallback onTap;
  final bool textChannel;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Información del canal',
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          child: Text.rich(
            TextSpan(
              children: [
                if (textChannel)
                  TextSpan(
                    text: '# ',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                TextSpan(text: name),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ),
    ),
  );
}

Future<({String name, String description})?> showChannelDetails(
  BuildContext context,
  String name,
  String description,
  SaveChannelDetails? save, {
  bool textChannel = false,
}) => showModalBottomSheet<({String name, String description})>(
  context: context,
  isScrollControlled: true,
  showDragHandle: false,
  useSafeArea: true,
  barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: .38),
  backgroundColor: Theme.of(context).colorScheme.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
  ),
  builder: (_) => _ChannelDetails(
    name: name,
    description: description,
    save: save,
    textChannel: textChannel,
  ),
);

class _ChannelDetails extends StatefulWidget {
  const _ChannelDetails({
    required this.name,
    required this.description,
    required this.textChannel,
    this.save,
  });
  final String name, description;
  final bool textChannel;
  final SaveChannelDetails? save;

  @override
  State<_ChannelDetails> createState() => _ChannelDetailsState();
}

class _ChannelDetailsState extends State<_ChannelDetails> {
  late final _name = TextEditingController(text: widget.name);
  late final _description = TextEditingController(text: widget.description);
  bool _editing = false;
  bool _saving = false;
  bool _focusDescription = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final name = _name.text.trim(), description = _description.text.trim();
    final error = await widget.save!(name, description);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
    if (error == null)
      Navigator.pop(context, (name: name, description: description));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final heading = widget.textChannel ? '#${widget.name}' : widget.name;
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Icon(
                        widget.textChannel
                            ? Icons.tag
                            : Icons.volume_up_outlined,
                        color: colors.primary,
                        size: 24,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Información del canal',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          heading,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    tooltip: 'Cerrar',
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_editing) ...[
                TextField(
                  controller: _name,
                  enabled: !_saving,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del canal',
                  ),
                ),
                TextField(
                  controller: _description,
                  autofocus: _focusDescription,
                  enabled: !_saving,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Descripción (opcional)',
                  ),
                ),
                if (_error case final error?)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (_saving) const LinearProgressIndicator(),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: const Text('Guardar'),
                    ),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(() {
                              _name.text = widget.name;
                              _description.text = widget.description;
                              _editing = false;
                              _error = null;
                            }),
                      child: const Text('Cancelar'),
                    ),
                  ],
                ),
              ] else ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                      colors.surfaceContainerHighest.withValues(alpha: .55),
                      colors.surface,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: .45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Descripción',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.description.isEmpty
                            ? 'Sin descripción.'
                            : widget.description,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (widget.description.isEmpty &&
                          widget.save != null) ...[
                        const SizedBox(height: 4),
                        TextButton(
                          onPressed: () => setState(() {
                            _focusDescription = true;
                            _editing = true;
                          }),
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          child: const Text('Añadir descripción'),
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.save != null) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        side: BorderSide(color: colors.outlineVariant),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => setState(() {
                        _focusDescription = false;
                        _editing = true;
                      }),
                      child: const Text('Editar canal'),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SwipeChannelActions extends StatefulWidget {
  const SwipeChannelActions({
    super.key,
    required this.child,
    required this.onDelete,
  });
  final Widget child;
  final VoidCallback onDelete;

  @override
  State<SwipeChannelActions> createState() => _SwipeChannelActionsState();
}

class _SwipeChannelActionsState extends State<SwipeChannelActions> {
  static const _width = 104.0;
  bool _open = false;
  double _drag = 0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return GestureDetector(
      onHorizontalDragStart: (_) => _drag = 0,
      onHorizontalDragUpdate: (details) => _drag += details.delta.dx,
      onHorizontalDragEnd: (_) {
        if (_drag.abs() >= 24) setState(() => _open = _drag < 0);
      },
      child: ClipRect(
        child: Stack(
          children: [
            if (_open)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: _width,
                    height: double.infinity,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: colors.onErrorContainer,
                        backgroundColor: colors.errorContainer,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: () {
                        setState(() => _open = false);
                        widget.onDelete();
                      },
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Eliminar'),
                    ),
                  ),
                ),
              ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              transform: Matrix4.translationValues(_open ? -_width : 0, 0, 0),
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }
}
