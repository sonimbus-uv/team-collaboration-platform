import '../../utilities/app_errors.dart';
import '../../utilities/input_validation.dart';

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../data/auth/authApiClient.dart';

import 'package:flutter/foundation.dart';

import '../../data/files/channel_files_api.dart';

class TextChannelViewModel extends ChangeNotifier {
  TextChannelViewModel(this.api, this.channelId, {this.aroundMessageId});
  final ChannelFilesApi api;
  final String channelId;
  final String? aroundMessageId;
  bool _active = true;
  bool needsReload = false;
  Timer? _retry;
  int _retrySeconds = 1;

  void _scheduleReconnect() {
    if (!_active || _retry != null) return;
    needsReload = true;
    _retry = Timer(Duration(seconds: _retrySeconds), () {
      _retry = null;
      if (!_active) return;
      if (loading || loadingOlder) {
        _scheduleReconnect();
      } else {
        unawaited(load());
      }
    });
    _retrySeconds = (_retrySeconds * 2).clamp(1, 30);
  }

  bool _transient(Object error) =>
      error is SocketException ||
      error is TimeoutException ||
      error is WebSocketException ||
      error is http.ClientException ||
      error is FilesFailure && error.retryable ||
      error is LoginException &&
          (error.statusCode == 429 ||
              error.problem == '/problems/refresh-not-committed');

  bool loading = false;
  String? _lastDraft;
  String? _accountId;
  String? cursor;
  bool loadingOlder = false;
  final busy = <String>{};
  final downloadingFiles = <String>{};

  static String formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> older() async {
    final before = cursor;
    if (before == null || loadingOlder || loading) return;
    loadingOlder = true;
    notifyListeners();
    try {
      final page = await api.history(channelId, before: before);
      if (!_active) return;
      for (final row in page.items) {
        if (!messages.any((m) => m.id == row['id'])) {
          _accept(row, publish: false, prepend: true);
        }
      }
      cursor = page.next;
    } catch (error, stack) {
      _showFailure('chat.history', error, stack);
    } finally {
      loadingOlder = false;
      if (_active) {
        for (final row in _liveDuringLoad) {
          _accept(row, publish: false);
        }
        _liveDuringLoad.clear();
        notifyListeners();
      }
    }
  }

  Future<void> _change(
    String id,
    Future<void> Function(ChatChannel) action,
  ) async {
    if (!busy.add(id)) return;
    notice = null;
    notifyListeners();
    try {
      await action(await _connect());
    } catch (error, stack) {
      if (error is TimeoutException) needsReload = true;
      _showFailure('chat.update', error, stack);
    } finally {
      busy.remove(id);
      if (_active) notifyListeners();
    }
  }

  static const maxMessageLength = 4000;

  Future<void> edit(String id, String text) async {
    final validation = textError(
      text,
      field: 'Mensaje',
      min: 1,
      max: maxMessageLength,
    );
    if (validation != null) {
      notice = validation;
      if (_active) notifyListeners();
      return;
    }
    await _change(id, (c) => c.edit(id, text.trim()));
  }

  Future<void> delete(String id) => _change(id, (c) => c.delete(id));
  Future<void> react(String id, String emoji) =>
      _change(id, (c) => c.react(id, emoji));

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
    if (loading || loadingOlder || !_active) return;
    _retry?.cancel();
    _retry = null;
    final recovering = needsReload;
    loading = true;
    needsReload = false;
    notice = null;
    _liveDuringLoad.clear();
    notifyListeners();
    try {
      if (recovering) await api.checkGateway();
      if (!_active) return;
      await _connect();
      _accountId = await api.currentAccountId();
      final page = await api.history(channelId, around: aroundMessageId);
      final target = aroundMessageId;
      final ordered = page.items.reversed.toList();
      final position = target == null
          ? -1
          : ordered.indexWhere((message) => message['id'] == target);
      cursor = position > 0 ? target : page.next;
      messages.clear();
      for (final message in position < 0 ? ordered : ordered.skip(position)) {
        _accept(message, publish: false);
      }
      if (_connection?.connected == true) _retrySeconds = 1;
    } catch (error, stack) {
      needsReload = true;
      if (_transient(error)) _scheduleReconnect();
      _showFailure('chat.load', error, stack);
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
          notice = 'Se perdió la conexión. Reconectando al chat…';
          _scheduleReconnect();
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
    if (loading || loadingOlder) {
      _liveDuringLoad.add(data);
    } else {
      _accept(data);
    }
  }

  void _accept(
    Map<String, dynamic> data, {
    bool publish = true,
    bool prepend = false,
  }) {
    if (!_active) return;
    try {
      _applyMessage(data, prepend: prepend);
    } on TypeError catch (failure, stack) {
      AppErrors.record('chat.message-payload', failure, stack);
      return;
    } on FormatException catch (failure, stack) {
      AppErrors.record('chat.message-payload', failure, stack);
      return;
    }
    if (publish) notifyListeners();
  }

  void _applyMessage(Map<String, dynamic> data, {required bool prepend}) {
    if (data['message_id'] case final String messageId) {
      final index = messages.indexWhere((m) => m.id == messageId);
      if (index < 0 || messages[index].deleted) return;
      final emoji = data['emoji'] as String;
      final count = data['count'] as int;
      final totals = messages[index].reactions;
      if (count == 0) {
        totals.remove(emoji);
      } else {
        totals[emoji] = count;
      }
      return;
    }
    final id = data['id'];
    if (id is! String) return;
    if (data['deleted'] == true) {
      for (final reply in messages.where((m) => m.replyId == id)) {
        reply.replyTo = 'Mensaje original no disponible';
      }
    }
    final index = messages.indexWhere((message) => message.id == id);
    if (data['deleted'] == true &&
        index < 0 &&
        !data.containsKey('created_at')) {
      return;
    }
    final author = data['author'];
    final date = DateTime.tryParse(data['created_at'] as String? ?? '')
        ?.toLocal();
    final previous = index < 0 ? null : messages[index];
    final authorId =
        data['author_id'] as String? ??
        (author is Map ? author['id'] as String? : null) ??
        previous?.authorId;
    final message = ChatMessage(
      id: id,
      authorId: authorId,
      author: author is Map
          ? (author['display_name'] as String? ?? 'Usuario')
          : previous?.author ?? 'Usuario',
      isSelf: authorId == null
          ? previous?.isSelf ?? false
          : authorId == _accountId,
      deleted: data['deleted'] == true,
      reactions: {
        if (data['deleted'] != true)
          for (final reaction in data['reactions'] as List? ?? [])
            reaction['emoji'] as String: reaction['count'] as int,
      },
      time: date ?? previous?.time,
      text: data['deleted'] == true
          ? 'Mensaje eliminado'
          : data['content'] as String? ?? '',
      replyId: data['reply_to'] as String?,
      replyTo: (data['reply_preview'] as Map?)?['unavailable'] == true
          ? 'Mensaje original no disponible'
          : (data['reply_preview'] as Map?)?['content'] as String?,
      fileId: data['deleted'] == true ? null : data['file_id'] as String?,
    );
    if (index < 0) {
      messages.insert(prepend ? 0 : messages.length, message);
    } else {
      messages[index] = message;
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    final connection = _connection;
    if (connection != null) unawaited(connection.close());
    _active = false;
    super.dispose();
  }

  Future<bool> send(String draft) async {
    final trimmed = draft.trim();
    final attachment = this.attachment;
    if (sending || !_active) return false;
    final validation = textError(
      trimmed,
      field: 'Mensaje',
      min: attachment == null ? 1 : 0,
      max: maxMessageLength,
    );
    if (validation != null) {
      notice = validation;
      notifyListeners();
      return false;
    }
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
    } catch (error, stack) {
      if (error is TimeoutException) {
        final connection = _connection;
        _connection = null;
        _scheduleReconnect();
        if (connection != null) unawaited(connection.close());
      }
      _showFailure('chat.send', error, stack);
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
    } catch (error, stack) {
      _showFailure('chat.pick-file', error, stack);
    }
  }

  void clearAttachment() {
    attachment = null;
    _uploadedId = null;
    _outgoingId = null;
    notifyListeners();
  }

  Future<String?> download(String fileId) async {
    if (!downloadingFiles.add(fileId)) return null;
    notice = null;
    notifyListeners();
    try {
      final file = await api.download(fileId);
      if (!_active) return null;
      final saved = await api.save(file);
      return saved ? file.name : null;
    } catch (error, stack) {
      _showFailure('chat.download', error, stack);
      return null;
    } finally {
      downloadingFiles.remove(fileId);
      if (_active) notifyListeners();
    }
  }

  void _showFailure(String operation, Object error, StackTrace stack) {
    final message = error is FilesFailure
        ? error.message
        : AppErrors.message(
            operation,
            error,
            stack,
            'No se pudo completar la operación del chat.',
          );
    if (!_active) return;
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
  final String? authorId;
  final DateTime? time;
  final String text;
  final bool isSelf;
  final String? replyId;
  String? replyTo;
  final Map<String, int> reactions;
  final bool deleted;

  ChatMessage({
    required this.id,
    this.fileId,
    required this.author,
    this.authorId,
    required this.time,
    required this.text,
    this.isSelf = false,
    this.replyTo,
    this.replyId,
    this.reactions = const {},
    this.deleted = false,
  });
}
