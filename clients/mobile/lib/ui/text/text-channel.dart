import '../../utilities/app_errors.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../ViewModels/text/textChannelViewModel.dart';
import '../../data/files/channel_files_api.dart';
import '../../data/groups/groupRepository.dart';
import '../profile/profile_avatar.dart';
import '../groups/channel_details.dart';
import '../theme/app-theme-extension.dart';
import 'reaction_artwork.dart';

class TextChannelView extends StatefulWidget {
  final ChannelFilesApi api;
  final String channelId;
  final String? aroundMessageId;
  final String channelName;
  final String channelDescription;
  final bool pickAttachmentOnOpen;
  final GroupAvatarLoader? loadAvatars;
  final SaveChannelDetails? saveDetails;

  const TextChannelView({
    super.key,
    required this.api,
    required this.channelId,
    this.aroundMessageId,
    this.channelName = 'general',
    this.channelDescription = 'Avisos y conversación general del grupo',
    this.pickAttachmentOnOpen = false,
    this.loadAvatars,
    this.saveDetails,
  });

  @override
  State<TextChannelView> createState() => _TextChannelViewState();
}

class _TextChannelViewState extends State<TextChannelView> {
  final TextEditingController _messageController = TextEditingController();
  final FocusNode _messageFocus = FocusNode();
  bool _composing = false;
  late TextChannelViewModel model;
  Future<Map<String, String>>? _avatars;
  String? _channelName, _channelDescription;

  Future<void> _showDetails() async {
    final details = await showChannelDetails(
      context,
      _channelName ?? widget.channelName,
      _channelDescription ?? widget.channelDescription,
      widget.saveDetails,
      textChannel: true,
    );
    if (details != null && mounted)
      setState(() {
        _channelName = details.name;
        _channelDescription = details.description;
      });
  }

  void _bind() {
    model = TextChannelViewModel(
      widget.api,
      widget.channelId,
      aroundMessageId: widget.aroundMessageId,
    );
    model.addListener(_refresh);
    unawaited(model.load());
  }

  void _refresh() => setState(() {});

  @override
  void initState() {
    super.initState();
    _avatars = widget.loadAvatars?.call();
    _bind();
    if (widget.pickAttachmentOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(model.pick());
      });
    }
  }

  @override
  void didUpdateWidget(TextChannelView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loadAvatars != widget.loadAvatars) {
      _avatars = widget.loadAvatars?.call();
    }
    if (oldWidget.channelId != widget.channelId ||
        oldWidget.api != widget.api ||
        oldWidget.aroundMessageId != widget.aroundMessageId) {
      model.dispose();
      _channelName = null;
      _channelDescription = null;
      _messageController.clear();
      _composing = false;
      _bind();
    }
  }

  void _startWriting() {
    setState(() => _composing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _messageFocus.requestFocus();
    });
  }

  Future<void> _sendMessage() async {
    final current = model;
    if (await current.send(_messageController.text) &&
        mounted &&
        identical(current, model)) {
      _messageController.clear();
    }
  }

  @override
  void dispose() {
    model.dispose();
    _messageFocus.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _edit(ChatMessage message) async {
    var draft = message.text;
    final value = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Editar mensaje'),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          onChanged: (value) => draft = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, draft),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (mounted && value != null && value != message.text)
      await model.edit(message.id, value);
  }

  Future<void> _delete(ChatMessage message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('¿Eliminar este mensaje?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await model.delete(message.id);
  }

  Future<void> _download(String fileId) async {
    final savedName = await model.download(fileId);
    if (mounted && savedName != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Archivo guardado: $savedName')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final themeColors = theme.extension<AppThemeColors>()!;
    final showComposer =
        _composing ||
        widget.pickAttachmentOnOpen ||
        model.messages.isNotEmpty ||
        model.notice != null ||
        model.attachment != null;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: themeColors.divider),
        ),
        title: ChannelDetailsTitle(
          name: _channelName ?? widget.channelName,
          textChannel: true,
          onTap: _showDetails,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _showDetails,
            tooltip: 'Información del canal',
            icon: Icon(Icons.info_outline, color: colorScheme.primary),
          ),
        ],
        iconTheme: IconThemeData(color: colorScheme.onSurface),
      ),
      body: Column(
        children: [
          if (model.cursor != null)
            TextButton(
              onPressed: model.loadingOlder || model.loading
                  ? null
                  : model.older,
              child: Text(
                model.loadingOlder ? "Cargando…" : "Cargar mensajes anteriores",
              ),
            ),
          // ================= Historial de mensajes =================
          Expanded(
            child: FutureBuilder<Map<String, String>>(
              future: _avatars,
              builder: (context, avatars) =>
                  model.loading && model.messages.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : model.messages.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: themeColors.highlight,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Icon(
                                  Icons.tag,
                                  color: colorScheme.primary,
                                  size: 32,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Todavía no hay mensajes',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Escribe el primero para iniciar la conversación.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            if (!showComposer) ...[
                              const SizedBox(height: 14),
                              FilledButton(
                                onPressed: _startWriting,
                                style: FilledButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text('Escribir mensaje'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      reverse: widget.aroundMessageId == null,
                      padding: const EdgeInsets.all(16),
                      itemCount: model.messages.length,
                      itemBuilder: (context, index) {
                        final msg =
                            model.messages[widget.aroundMessageId == null
                                ? model.messages.length - 1 - index
                                : index];
                        return MessageBubble(
                          message: msg,
                          avatarId: avatars.data?[msg.authorId],
                          download: msg.fileId == null
                              ? null
                              : () => _download(msg.fileId!),
                          downloading:
                              msg.fileId != null &&
                              model.downloadingFiles.contains(msg.fileId),
                          onReply: () => model.reply(msg),
                          onEdit: () => _edit(msg),
                          onDelete: () => _delete(msg),
                          onReact: (emoji) => model.react(msg.id, emoji),
                          busy: model.busy.contains(msg.id),
                        );
                      },
                    ),
            ),
          ),

          // ================= Caja de escritura (Composer) =================
          if (showComposer)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                border: Border(top: BorderSide(color: themeColors.divider)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Barra de respuesta (CU-17)
                    if (model.isReplying)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: themeColors.sidePanel,
                          borderRadius: BorderRadius.circular(6),
                          border: Border(
                            left: BorderSide(
                              color: colorScheme.primary,
                              width: 3,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              'Respondiendo a ',
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              model.replyingToAuthor ?? '',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                model.replyingToText ?? '',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            InkWell(
                              onTap: model.sending ? null : model.cancelReply,
                              borderRadius: BorderRadius.circular(4),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.close,
                                  size: 16,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    if (model.needsReload)
                      TextButton(
                        onPressed: model.loading ? null : model.load,
                        child: const Text("Reconectar y cargar historial"),
                      ),
                    if (model.notice case final notice?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          notice,
                          style: TextStyle(color: colorScheme.error),
                        ),
                      ),
                    if (model.attachment case final attachment?)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: themeColors.sidePanel,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: themeColors.divider),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: attachment.isImage
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: Image.memory(
                                    attachment.bytes,
                                    width: 42,
                                    height: 42,
                                    fit: BoxFit.cover,
                                    cacheWidth: 126,
                                    errorBuilder: (_, failure, stack) {
                                      AppErrors.record(
                                        'chat.attachment-preview',
                                        failure,
                                        stack ?? StackTrace.empty,
                                      );
                                      return const Icon(
                                        Icons.broken_image_outlined,
                                        semanticLabel:
                                            'Vista previa no disponible',
                                      );
                                    },
                                  ),
                                )
                              : Icon(
                                  Icons.attach_file,
                                  color: colorScheme.primary,
                                ),
                          title: Text(
                            attachment.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          subtitle: Text(
                            TextChannelViewModel.formatFileSize(
                              attachment.bytes.length,
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          trailing: IconButton(
                            tooltip: 'Quitar adjunto',
                            onPressed: model.sending
                                ? null
                                : model.clearAttachment,
                            icon: const Icon(Icons.close),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        'Mensaje para el canal',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),

                    // Fila de entrada de texto y botones
                    Row(
                      children: [
                        IconButton.outlined(
                          tooltip: 'Adjuntar archivo',
                          onPressed: model.sending ? null : model.pick,
                          icon: const Icon(Icons.attach_file),
                          style: IconButton.styleFrom(
                            foregroundColor: colorScheme.onSurface,
                            side: BorderSide(color: colorScheme.outlineVariant),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),

                        // Campo de texto
                        Expanded(
                          child: TextField(
                            controller: _messageController,
                            focusNode: _messageFocus,
                            enabled: !model.sending,
                            style: TextStyle(
                              color: colorScheme.onSurface,
                              fontSize: 14,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Escribe un mensaje…',
                              hintStyle: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 14,
                              ),
                              filled: true,
                              fillColor: themeColors.sidePanel,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: colorScheme.outlineVariant,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: colorScheme.outlineVariant,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: colorScheme.primary,
                                  width: 1.5,
                                ),
                              ),
                            ),
                            onSubmitted: (_) => _sendMessage(),
                          ),
                        ),
                        const SizedBox(width: 8),

                        IconButton.filled(
                          tooltip: 'Enviar mensaje',
                          onPressed: model.sending ? null : _sendMessage,
                          style: IconButton.styleFrom(
                            backgroundColor: colorScheme.primary,
                            foregroundColor: colorScheme.onPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          icon: model.sending
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colorScheme.onPrimary,
                                  ),
                                )
                              : const Icon(Icons.send_rounded),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// Modelo auxiliar para representar un mensaje
// Componente visual para cada burbuja de mensaje en el historial
class MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final String? avatarId;
  final VoidCallback onReply;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<String> onReact;
  final bool busy;
  final VoidCallback? download;
  final bool downloading;

  const MessageBubble({
    super.key,
    required this.message,
    this.avatarId,
    required this.onReply,
    required this.onEdit,
    required this.onDelete,
    required this.onReact,
    required this.busy,
    this.download,
    this.downloading = false,
  });

  Future<void> _showActions(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Reaccionar', style: Theme.of(sheet).textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                children: [
                  for (final entry in reactionArtwork.entries)
                    IconButton(
                      tooltip: entry.value.label,
                      iconSize: 36,
                      onPressed: () => Navigator.pop(sheet, entry.key),
                      icon: ReactionGraphic(entry.key, size: 36),
                    ),
                ],
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.reply),
                title: const Text('Responder'),
                onTap: () => Navigator.pop(sheet, 'reply'),
              ),
              if (message.isSelf) ...[
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Editar'),
                  onTap: () => Navigator.pop(sheet, 'edit'),
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Eliminar'),
                  onTap: () => Navigator.pop(sheet, 'delete'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    switch (choice) {
      case 'reply':
        onReply();
      case 'edit':
        onEdit();
      case 'delete':
        onDelete();
      default:
        onReact(choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final themeColors = theme.extension<AppThemeColors>()!;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onLongPress: message.deleted || busy ? null : () => _showActions(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProfileAvatar(
              avatarId: avatarId,
              name: message.author,
              highlighted: message.isSelf,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Cabecera del mensaje (Autor y hora)
                  Row(
                    children: [
                      Text(
                        message.author,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: message.isSelf
                              ? colorScheme.primary
                              : colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        message.time == null
                            ? ''
                            : TimeOfDay.fromDateTime(message.time!)
                                  .format(context),
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),

                  // Referencia si es una respuesta (CU-17)
                  if (message.replyTo != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: themeColors.sidePanel,
                        borderRadius: const BorderRadius.only(
                          topRight: Radius.circular(4),
                          bottomRight: Radius.circular(4),
                        ),
                        border: Border(
                          left: BorderSide(
                            color: colorScheme.primary,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Text(
                        'Respondiendo a ${message.replyTo}',
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),

                  // Texto del mensaje
                  if (message.text.isNotEmpty)
                    Text(
                      message.text,
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurface,
                      ),
                    ),

                  // Adjunto asociado al mensaje (CU-23)
                  if (download != null)
                    Padding(
                      padding: EdgeInsets.only(
                        top: message.text.isNotEmpty ? 6.0 : 2.0,
                      ),
                      child: OutlinedButton.icon(
                        onPressed: downloading ? null : download,
                        style: OutlinedButton.styleFrom(
                          backgroundColor: themeColors.sidePanel,
                          foregroundColor: colorScheme.primary,
                          side: BorderSide(color: themeColors.divider),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        icon: downloading
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colorScheme.primary,
                                ),
                              )
                            : const Icon(Icons.download_outlined, size: 18),
                        label: Text(
                          downloading
                              ? 'Descargando adjunto…'
                              : 'Descargar adjunto',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ),

                  // Reacciones asociadas (CU-18)
                  if (message.reactions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6.0),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final entry in message.reactions.entries)
                            ActionChip(
                              tooltip:
                                  '${reactionArtwork[entry.key]?.label ?? entry.key}: ${entry.value}',
                              avatar: ReactionGraphic(entry.key, size: 20),
                              label: Text('${entry.value}'),
                              onPressed: busy || message.deleted
                                  ? null
                                  : () => onReact(entry.key),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
