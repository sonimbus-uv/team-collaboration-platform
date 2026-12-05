import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/files/channel_files_api.dart';
import '../theme/app-theme-extension.dart';

class TextChannelView extends StatefulWidget {
  final ChannelFilesApi api;
  final String channelId;
  final String? aroundMessageId;
  final String channelName;
  final String channelDescription;

  const TextChannelView({
    super.key,
    required this.api,
    required this.channelId,
    this.aroundMessageId,
    this.channelName = 'general',
    this.channelDescription = 'Avisos y conversación general del grupo',
  });

  @override
  State<TextChannelView> createState() => _TextChannelViewState();
}

class _TextChannelViewState extends State<TextChannelView> {
  final TextEditingController _messageController = TextEditingController();
  final List<ChatMessage> _messages = [];
  ChatChannel? _connection;
  Future<ChatChannel>? _joining;
  SelectedFile? _attachment;
  String? _uploadedId;
  String? _outgoingId;
  String? _replyingToId;
  String? _notice;
  bool _sending = false;

  bool _isReplying = false;
  String? _replyingToAuthor;
  String? _replyingToText;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await _connect();
      final history = await widget.api.messages(
        widget.channelId,
        around: widget.aroundMessageId,
      );
      final target = widget.aroundMessageId;
      final ordered = history.reversed.toList();
      final position = target == null
          ? -1
          : ordered.indexWhere((message) => message['id'] == target);
      for (final message in position < 0 ? ordered : ordered.skip(position)) {
        _accept(message);
      }
    } catch (error) {
      _showFailure(error);
    }
  }

  Future<ChatChannel> _connect() {
    final connection = _connection;
    if (connection != null && connection.connected)
      return Future.value(connection);
    return _joining ??= _openChannel();
  }

  Future<ChatChannel> _openChannel() async {
    try {
      final connection = await widget.api.open(widget.channelId, _accept);
      if (!mounted) {
        await connection.close();
        throw const FilesFailure('El chat se cerró.');
      }
      _connection = connection;
      return connection;
    } finally {
      _joining = null;
    }
  }

  void _accept(Map<String, dynamic> data) {
    if (!mounted) return;
    final id = data['id'];
    if (id is! String) return;
    final index = _messages.indexWhere((message) => message.id == id);
    if (data['deleted'] == true && index < 0) return;
    final author = data['author'];
    final date = DateTime.tryParse(data['created_at'] as String? ?? '')
        ?.toLocal();
    final previous = index < 0 ? null : _messages[index];
    final message = ChatMessage(
      id: id,
      author: author is Map
          ? (author['display_name'] as String? ?? 'Usuario')
          : previous?.author ?? 'Usuario',
      time: date == null
          ? (previous?.time ?? '')
          : TimeOfDay.fromDateTime(date).format(context),
      text: data['deleted'] == true
          ? 'Mensaje eliminado'
          : data['content'] as String? ?? '',
      replyTo: (data['reply_preview'] as Map?)?['content'] as String?,
      fileId: data['deleted'] == true ? null : data['file_id'] as String?,
    );
    setState(() {
      if (index < 0) {
        _messages.add(message);
      } else {
        _messages[index] = message;
      }
    });
  }

  @override
  void dispose() {
    final connection = _connection;
    if (connection != null) unawaited(connection.close());
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final trimmed = _messageController.text.trim();
    final attachment = _attachment;
    if (_sending || (trimmed.isEmpty && attachment == null)) return;
    setState(() {
      _sending = true;
      _notice = null;
    });
    try {
      _outgoingId ??= messageId();
      final connection = await _connect();
      if (attachment != null) {
        _uploadedId ??= await widget.api.upload(widget.channelId, attachment);
      }
      final message = await connection.send(
        _outgoingId!,
        trimmed,
        fileId: _uploadedId,
        replyTo: _replyingToId,
      );
      if (!mounted) return;
      _accept(message);
      _messageController.clear();
      _cancelReply();
      _clearAttachment();
    } catch (error) {
      if (error is TimeoutException) {
        final connection = _connection;
        _connection = null;
        if (connection != null) unawaited(connection.close());
      }
      _showFailure(error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pick() async {
    try {
      final selected = await widget.api.pick();
      if (selected == null || !mounted) return;
      _clearAttachment();
      setState(() => _attachment = selected);
    } catch (error) {
      _showFailure(error);
    }
  }

  void _clearAttachment() {
    setState(() {
      _attachment = null;
      _uploadedId = null;
      _outgoingId = null;
    });
  }

  Future<void> _download(String fileId) async {
    try {
      final file = await widget.api.download(fileId);
      if (mounted) await widget.api.save(file);
    } catch (error) {
      _showFailure(error);
    }
  }

  void _showFailure(Object error) {
    if (!mounted) return;
    final message = switch (error) {
      FilesFailure(:final message) => message,
      TimeoutException() => 'La operación tardó demasiado. Puedes reintentar.',
      _ => 'No se pudo completar la operación. Puedes reintentar.',
    };
    debugPrint('Sonimbus chat: ${error.runtimeType}');
    setState(() => _notice = message);
  }

  void _cancelReply() {
    setState(() {
      _isReplying = false;
      _replyingToId = null;
      _replyingToAuthor = null;
      _replyingToText = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final themeColors = theme.extension<AppThemeColors>()!;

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
        title: Row(
          children: [
            Text(
              '#${widget.channelName}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.channelDescription,
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        iconTheme: IconThemeData(color: colorScheme.onSurface),
      ),
      body: Column(
        children: [
          // ================= Historial de mensajes =================
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Text(
                      'Todavía no hay mensajes en este canal',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 14,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final msg = _messages[index];
                      return MessageBubble(
                        message: msg,
                        download: msg.fileId == null
                            ? null
                            : () => _download(msg.fileId!),
                        onReply: () {
                          setState(() {
                            _isReplying = true;
                            _replyingToId = msg.id;
                            _replyingToAuthor = msg.author;
                            _replyingToText = msg.text;
                          });
                        },
                      );
                    },
                  ),
          ),

          // ================= Caja de escritura (Composer) =================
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
                  if (_isReplying)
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
                            _replyingToAuthor ?? '',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _replyingToText ?? '',
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          InkWell(
                            onTap: _cancelReply,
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

                  if (_notice case final notice?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        notice,
                        style: TextStyle(color: colorScheme.error),
                      ),
                    ),
                  if (_attachment case final attachment?)
                    ListTile(
                      leading: attachment.isImage
                          ? Image.memory(
                              attachment.bytes,
                              width: 42,
                              height: 42,
                              cacheWidth: 126,
                            )
                          : const Icon(Icons.attach_file),
                      title: Text(
                        attachment.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text('${attachment.bytes.length} bytes'),
                      trailing: IconButton(
                        tooltip: 'Quitar adjunto',
                        onPressed: _sending ? null : _clearAttachment,
                        icon: const Icon(Icons.close),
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
                      // Botón Adjuntar (CU-23 / RF-MSG-04)
                      OutlinedButton.icon(
                        onPressed: _sending ? null : _pick,
                        icon: const Icon(Icons.attach_file, size: 18),
                        label: const Text('Adjuntar'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colorScheme.onSurface,
                          side: BorderSide(color: colorScheme.outlineVariant),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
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
                          enabled: !_sending,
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

                      // Botón Enviar (CU-16 / RF-MSG-01)
                      ElevatedButton(
                        onPressed: _sending ? null : _sendMessage,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colorScheme.primary,
                          foregroundColor: colorScheme.onPrimary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                        child: const Text('Enviar'),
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
class ChatMessage {
  final String id;
  final String? fileId;
  final String author;
  final String time;
  final String text;
  final bool isSelf;
  final String? replyTo;
  final List<String> reactions;

  ChatMessage({
    required this.id,
    this.fileId,
    required this.author,
    required this.time,
    required this.text,
    this.isSelf = false,
    this.replyTo,
    this.reactions = const [],
  });
}

// Componente visual para cada burbuja de mensaje en el historial
class MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final VoidCallback onReply;
  final VoidCallback? download;

  const MessageBubble({
    super.key,
    required this.message,
    required this.onReply,
    this.download,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final themeColors = theme.extension<AppThemeColors>()!;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: message.isSelf
                ? colorScheme.primaryContainer
                : themeColors.sidePanel,
            child: Text(
              message.author.isNotEmpty ? message.author.substring(0, 1) : '?',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: message.isSelf
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (download != null)
                  TextButton.icon(
                    onPressed: download,
                    icon: const Icon(Icons.download),
                    label: const Text('Descargar adjunto'),
                  ),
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
                      message.time,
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
                        left: BorderSide(color: colorScheme.primary, width: 2),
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
                Text(
                  message.text,
                  style: TextStyle(fontSize: 13, color: colorScheme.onSurface),
                ),

                // Reacciones asociadas (CU-18)
                if (message.reactions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6.0),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: message.reactions.map((r) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: themeColors.selectedItem,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: themeColors.divider),
                          ),
                          child: Text(
                            r,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ),
          ),
          // Botón de opciones rápidas (Responder)
          IconButton(
            tooltip: 'Responder mensaje',
            icon: Icon(
              Icons.reply,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
            onPressed: onReply,
            constraints: const BoxConstraints(),
            padding: const EdgeInsets.all(4),
          ),
        ],
      ),
    );
  }
}
