import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/files/channel_files_api.dart';

class TextChannelViewModel extends ChangeNotifier {
  TextChannelViewModel(this.api, this.channelId, {this.aroundMessageId});
  final ChannelFilesApi api;
  final String channelId;
  final String? aroundMessageId;
  bool _active = true;
  bool needsReload = false;
  bool loading = false;
  String? _lastDraft;
  final _liveDuringLoad = <Map<String, dynamic>>[];
  void reply(ChatMessage message) {
    if (sending) return;
    _outgoingId = null;
    isReplying = true;
    _replyingToId = message.id;
    replyingToAuthor = message.author;
    replyingToText = message.text;
    notifyListeners();
  }

  final List<ChatMessage> messages = [];
  ChatChannel? _connection;
  Future<ChatChannel>? _joining;
  SelectedFile? attachment;
  String? _uploadedId;
  String? _outgoingId;
  String? _replyingToId;
  String? notice;
  bool sending = false;

  bool isReplying = false;
  String? replyingToAuthor;
  String? replyingToText;

  Future<void> load() async {
    if (loading || !_active) return;
    loading = true;
    needsReload = false;
    notice = null;
    _liveDuringLoad.clear();
    notifyListeners();
    try {
      await _connect();
      final history = await api.messages(channelId, around: aroundMessageId);
      final target = aroundMessageId;
      final ordered = history.reversed.toList();
      final position = target == null
          ? -1
          : ordered.indexWhere((message) => message['id'] == target);
      messages.clear();
      for (final message in position < 0 ? ordered : ordered.skip(position)) {
        _accept(message, publish: false);
      }
    } catch (error) {
      needsReload = true;
      _showFailure(error);
    } finally {
      if (_active) {
        for (final data in _liveDuringLoad) {
          _accept(data, publish: false);
        }
        _liveDuringLoad.clear();
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<ChatChannel> _connect() {
    final connection = _connection;
    if (connection != null && connection.connected) {
      return Future.value(connection);
    }
    return _joining ??= _openChannel();
  }

  Future<ChatChannel> _openChannel() async {
    try {
      final connection = await api.open(channelId, _onLive);
      if (!_active) {
        await connection.close();
        throw const FilesFailure('El chat se cerró.');
      }
      _connection = connection;
      unawaited(
        connection.closed.then((_) {
          if (!_active || !identical(_connection, connection)) return;
          _connection = null;
          needsReload = true;
          notice = 'Se perdió la conexión con el chat.';
          notifyListeners();
        }),
      );
      return connection;
    } finally {
      _joining = null;
    }
  }

  void _onLive(Map<String, dynamic> data) {
    if (!_active) return;
    if (loading) {
      _liveDuringLoad.add(data);
    } else {
      _accept(data);
    }
  }

  void _accept(Map<String, dynamic> data, {bool publish = true}) {
    if (!_active) return;
    final id = data['id'];
    if (id is! String) return;
    final index = messages.indexWhere((message) => message.id == id);
    if (data['deleted'] == true && index < 0 && !data.containsKey('created_at'))
      return;
    final author = data['author'];
    final date = DateTime.tryParse(data['created_at'] as String? ?? '')
        ?.toLocal();
    final previous = index < 0 ? null : messages[index];
    final message = ChatMessage(
      id: id,
      author: author is Map
          ? (author['display_name'] as String? ?? 'Usuario')
          : previous?.author ?? 'Usuario',
      time: date ?? previous?.time,
      text: data['deleted'] == true
          ? 'Mensaje eliminado'
          : data['content'] as String? ?? '',
      replyTo: (data['reply_preview'] as Map?)?['content'] as String?,
      fileId: data['deleted'] == true ? null : data['file_id'] as String?,
    );
    if (index < 0) {
      messages.add(message);
    } else {
      messages[index] = message;
    }
    if (publish) notifyListeners();
  }

  @override
  void dispose() {
    final connection = _connection;
    if (connection != null) unawaited(connection.close());
    _active = false;
    super.dispose();
  }

  Future<bool> send(String draft) async {
    final trimmed = draft.trim();
    final attachment = this.attachment;
    if (sending || (trimmed.isEmpty && attachment == null)) return false;
    sending = true;
    notice = null;
    notifyListeners();
    try {
      if (_lastDraft != trimmed) _outgoingId = null;
      _lastDraft = trimmed;
      _outgoingId ??= messageId();
      final connection = await _connect();
      if (attachment != null) {
        _uploadedId ??= await api.upload(channelId, attachment);
      }
      final message = await connection.send(
        _outgoingId!,
        trimmed,
        fileId: _uploadedId,
        replyTo: _replyingToId,
      );
      if (!_active) return false;
      _onLive(message);
      cancelReply();
      clearAttachment();
      return true;
    } catch (error) {
      if (error is TimeoutException) {
        final connection = _connection;
        _connection = null;
        if (connection != null) unawaited(connection.close());
      }
      _showFailure(error);
      return false;
    } finally {
      sending = false;
      if (_active) notifyListeners();
    }
  }

  Future<void> pick() async {
    try {
      final selected = await api.pick();
      if (selected == null || !_active) return;
      clearAttachment();
      attachment = selected;
      notifyListeners();
    } catch (error) {
      _showFailure(error);
    }
  }

  void clearAttachment() {
    attachment = null;
    _uploadedId = null;
    _outgoingId = null;
    notifyListeners();
  }

  Future<void> download(String fileId) async {
    try {
      final file = await api.download(fileId);
      if (_active) await api.save(file);
    } catch (error) {
      _showFailure(error);
    }
  }

  void _showFailure(Object error) {
    if (!_active) return;
    final message = switch (error) {
      FilesFailure(:final message) => message,
      TimeoutException() => 'La operación tardó demasiado. Puedes reintentar.',
      _ => 'No se pudo completar la operación. Puedes reintentar.',
    };
    debugPrint('Sonimbus chat: ${error.runtimeType}');
    notice = message;
    notifyListeners();
  }

  void cancelReply() {
    isReplying = false;
    _replyingToId = null;
    replyingToAuthor = null;
    replyingToText = null;
    _outgoingId = null;
    notifyListeners();
  }
}

class ChatMessage {
  final String id;
  final String? fileId;
  final String author;
  final DateTime? time;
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
