import '../../utilities/app_errors.dart';
import '../../utilities/json_payload.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../auth/authRepository.dart';

class SelectedFile {
  const SelectedFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;

  bool get isImage =>
      RegExp(r'\.(png|jpe?g|webp)$', caseSensitive: false).hasMatch(name);
}

class ChannelFilesApi {
  ChannelFilesApi(this._auth, this._http, this.gateway, this.core);

  final AuthRepository _auth;
  final http.Client _http;
  final Uri gateway;
  final Uri core;
  static const _files = MethodChannel('sonimbus/files');
  static const maxBytes = 25000000;
  static const maxFilenameBytes = 255;
  static const transferTimeout = Duration(seconds: 65);
  static final _invalidFilenameChars = RegExp(r'[\\/\x00-\x1F\x7F]');
  static final _allowed = RegExp(
    r'\.(png|jpe?g|webp|pdf|txt|csv|docx|xlsx|pptx|odt|ods|odp|zip)$',
    caseSensitive: false,
  );

  Future<String> _accessToken() async {
    final session = await _auth.restoreSession();
    if (session == null) {
      throw const FilesFailure('Tu sesión terminó.', statusCode: 401);
    }
    return session.accessToken;
  }

  Future<http.Response> _sendAuthorized(
    Future<http.Response> Function(String token) send,
  ) async {
    final token = await _accessToken();
    var response = await send(token);
    if (response.statusCode == 401) {
      await _auth.checkRejectedToken(token);
      final refreshed = await _auth.restoreSession();
      if (refreshed != null && refreshed.accessToken != token) {
        response = await send(refreshed.accessToken);
        if (response.statusCode == 401) {
          await _auth.checkRejectedToken(refreshed.accessToken);
        }
      }
    }
    _requireSuccess(response);
    return response;
  }

  // Check reachability before attempting refresh-token rotation after an outage.
  Future<void> checkGateway() async {
    final response = await _http
        .head(gateway.resolve('/health'))
        .timeout(const Duration(seconds: 5));
    if (response.statusCode >= 500) {
      throw FilesFailure(
        'El gateway sigue sin estar disponible.',
        retryable: true,
        statusCode: response.statusCode,
      );
    }
  }

  Future<String?> currentAccountId() async =>
      (await _auth.restoreSession())?.accountId;

  Future<({List<Map<String, dynamic>> items, String? next})> history(
    String channelId, {
    String? around,
    String? before,
  }) async {
    final page = await _get(core, '/api/v1/channels/$channelId/messages', {
      'around': ?around,
      'before': ?before,
    });
    return _page(page);
  }

  Future<({List<Map<String, dynamic>> items, String? next})> shared(
    String groupId,
    Map<String, String> filters,
  ) async {
    final page = await _get(core, '/api/v1/groups/$groupId/files', filters);
    return _page(page);
  }

  Future<Map<String, dynamic>> _get(
    Uri origin,
    String path, [
    Map<String, String>? query,
  ]) async {
    final response = await _sendAuthorized(
      (token) => _http
          .get(
            origin.replace(path: path, queryParameters: query),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 10)),
    );
    return decodeJsonObject(response.bodyBytes);
  }

  static ({List<Map<String, dynamic>> items, String? next}) _page(
    Map<String, dynamic> payload,
  ) {
    final next = payload['next_cursor'];
    if (next != null && next is! String)
      throw const FormatException('Invalid cursor');
    return (items: jsonRows(payload['data']), next: next as String?);
  }

  static void _validateFile(String name, Uint8List bytes) {
    final nameBytes = utf8.encode(name).length;
    if (name.trim().isEmpty ||
        nameBytes > maxFilenameBytes ||
        _invalidFilenameChars.hasMatch(name)) {
      throw const FilesFailure(
        'El nombre del archivo no es válido (máximo 255 bytes y sin caracteres especiales).',
      );
    }
    if (bytes.isEmpty) {
      throw const FilesFailure('El archivo seleccionado está vacío.');
    }
    if (bytes.length > maxBytes) {
      throw const FilesFailure('El tamaño máximo es de 25 MB.');
    }
    if (!_allowed.hasMatch(name)) {
      throw const FilesFailure('El tipo del archivo no está permitido.');
    }
  }

  static FilesFailure _platformFailure(PlatformException error) =>
      FilesFailure(switch (error.code) {
        'busy' => 'Ya hay un selector de archivos abierto.',
        'no-file-picker' =>
          'Este dispositivo no tiene un selector de archivos disponible.',
        'file-too-large' => 'El tamaño máximo es de 25 MB.',
        'invalid-file' => 'El archivo no es válido para guardarse.',
        'file-permission' => 'Android no permite acceder a ese archivo o carpeta. Elige otra ubicación.',
        'file-io' => 'No se pudo leer o guardar el archivo en el dispositivo.',
        _ => 'No se pudo acceder a los archivos del dispositivo.',
      });

  Future<SelectedFile?> pick() async {
    final Map<String, Object?>? file;
    try {
      file = await _files.invokeMapMethod<String, Object?>('pick');
    } on PlatformException catch (error, stack) {
      if (error.code != 'busy')
        AppErrors.recordPlatform('files.pick', error, stack);
      throw _platformFailure(error);
    } on MissingPluginException {
      throw const FilesFailure(
        'La selección de archivos solo está disponible en Android.',
      );
    }
    if (file == null) return null;
    if (file case {
      'filename': final String name,
      'bytes': final Uint8List bytes,
    }) {
      _validateFile(name, bytes);
      return SelectedFile(name, bytes);
    }
    throw const FormatException('Invalid selected file');
  }

  Future<String> upload(String channelId, SelectedFile file) async {
    _validateFile(file.name, file.bytes);
    final response = await _sendAuthorized((token) {
      final request =
          http.MultipartRequest(
              'POST',
              gateway.replace(path: '/api/v1/channels/$channelId/files'),
            )
            ..headers['Authorization'] = 'Bearer $token'
            ..files.add(
              http.MultipartFile.fromBytes(
                'file',
                file.bytes,
                filename: file.name,
              ),
            );
      return _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(transferTimeout);
    });
    if (decodeJsonObject(response.bodyBytes)['data'] case {
      'file_id': final String id,
    })
      return id;
    throw const FormatException('Invalid uploaded file ID');
  }

  Future<SelectedFile> download(String fileId) async {
    final response = await _sendAuthorized(
      (token) => _http
          .get(
            gateway.replace(path: '/api/v1/files/$fileId'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(transferTimeout),
    );
    const prefix = "attachment; filename*=UTF-8''";
    final disposition = response.headers['content-disposition'];
    var name = 'archivo';
    if (disposition != null && disposition.startsWith(prefix)) {
      try {
        name = Uri.decodeComponent(disposition.substring(prefix.length));
      } on ArgumentError catch (error, stack) {
        AppErrors.record('files.filename', error, stack);
      } on FormatException catch (error, stack) {
        AppErrors.record('files.filename', error, stack);
      }
    }
    return SelectedFile(name.split(RegExp(r'[/\\]')).last, response.bodyBytes);
  }

  Future<bool> save(SelectedFile file) async {
    try {
      final saved = await _files.invokeMethod<bool>('save', {
        'filename': file.name,
        'bytes': file.bytes,
      });
      return saved == true;
    } on PlatformException catch (error, stack) {
      if (error.code != 'busy')
        AppErrors.recordPlatform('files.save', error, stack);
      throw _platformFailure(error);
    } on MissingPluginException {
      throw const FilesFailure(
        'Guardar archivos solo está disponible en Android.',
      );
    }
  }

  Future<ChatChannel> open(
    String channelId,
    void Function(Map<String, dynamic>) onMessage,
  ) => _open(channelId, onMessage, renew: true);

  Future<ChatChannel> _open(
    String channelId,
    void Function(Map<String, dynamic>) onMessage, {
    required bool renew,
  }) async {
    final token = await _accessToken();
    final encoded = base64.encode(utf8.encode(token)).replaceAll('=', '');
    late final WebSocket socket;
    try {
      final opening = WebSocket.connect(
        core
            .replace(
              scheme: core.scheme == 'https' ? 'wss' : 'ws',
              path: '/socket/websocket',
              queryParameters: {'vsn': '2.0.0'},
            )
            .toString(),
        protocols: ['phoenix', 'base64url.bearer.phx.$encoded'],
      );
      socket = await opening.timeout(
        const Duration(seconds: 8),
        onTimeout: () {
          unawaited(
            opening.then<void>((lateSocket) async {
              await lateSocket.close();
            }, onError: (Object _) {}),
          );
          throw TimeoutException('Tiempo de conexión agotado.');
        },
      );
    } on WebSocketException catch (e) {
      if (e.httpStatusCode == 401 || e.httpStatusCode == 403) {
        if (renew) {
          await _auth.checkRejectedToken(token);
          return _open(channelId, onMessage, renew: false);
        }
        throw const FilesFailure(
          'Core rechazó la conexión. Vuelve a comprobar el acceso al canal.',
        );
      }
      rethrow;
    }
    socket.pingInterval = const Duration(seconds: 20);
    final channel = ChatChannel(socket, channelId, onMessage);
    try {
      await channel.join();
      return channel;
    } catch (_) {
      await channel.close();
      rethrow;
    }
  }

  static void _requireSuccess(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    if (response.statusCode >= 500) {
      final failure = FilesFailure(
        'El servicio de archivos no está disponible temporalmente. Inténtalo de nuevo.',
        retryable: true,
        statusCode: response.statusCode,
      );
      final reference = AppErrors.record(
        'files.http',
        failure,
        StackTrace.current,
      );
      throw FilesFailure(
        '${failure.message} Ref. $reference',
        retryable: true,
        statusCode: response.statusCode,
      );
    }
    throw FilesFailure(
      switch (response.statusCode) {
        400 => 'El archivo o la solicitud no es válida.',
        401 => 'Tu sesión terminó.',
        403 => 'No tienes permiso para acceder a este archivo o canal.',
        404 => 'El archivo o canal ya no está disponible.',
        413 => 'El tamaño máximo es de 25 MB.',
        415 => 'El tipo del archivo no está permitido.',
        422 => 'Los filtros de búsqueda no son válidos.',
        _ => 'No se pudo completar la operación. Intenta nuevamente.',
      },
      retryable: response.statusCode >= 500 || response.statusCode == 429,
      statusCode: response.statusCode,
    );
  }
}

class ChatChannel {
  ChatChannel(this._socket, String channelId, this._onMessage)
    : _topic = 'channel:$channelId' {
    _socket.listen(
      _receive,
      onDone: _disconnect,
      onError: (Object failure, StackTrace stack) {
        AppErrors.record('chat.socket', failure, stack);
        _disconnect();
      },
    );
  }

  final WebSocket _socket;
  final String _topic;
  final void Function(Map<String, dynamic>) _onMessage;
  final _replies = <String, Completer<Map<String, dynamic>>>{};
  static const _joinRef = '1';
  int _sequence = 1;
  Timer? _heartbeat;

  final _closed = Completer<void>();
  Future<void> get closed => _closed.future;
  bool get connected =>
      !_closed.isCompleted && _socket.readyState == WebSocket.open;

  Future<void> join() async {
    await _push(_joinRef, 'phx_join', const {});
    _heartbeat = Timer.periodic(const Duration(seconds: 25), (_) {
      if (connected)
        _socket.add(
          jsonEncode([null, 'hb-${++_sequence}', 'phoenix', 'heartbeat', {}]),
        );
    });
  }

  Future<Map<String, dynamic>> send(
    String id,
    String text, {
    String? fileId,
    String? replyTo,
  }) async {
    final reply = await _push('${++_sequence}', 'message.create', {
      'client_message_id': id,
      'content': text,
      if (fileId != null) 'file_id': fileId,
      if (replyTo != null) 'reply_to': replyTo,
    });
    return jsonObject(reply['message']);
  }

  Future<void> edit(String id, String text) async {
    await _push('${++_sequence}', 'message.update', {
      'id': id,
      'content': text,
    });
  }

  Future<void> delete(String id) async {
    await _push('${++_sequence}', 'message.delete', {'id': id});
  }

  Future<void> react(String id, String emoji) async {
    await _push('${++_sequence}', 'reaction.toggle', {
      'message_id': id,
      'emoji': emoji,
    });
  }

  Future<Map<String, dynamic>> _push(
    String ref,
    String event,
    Map<String, dynamic> payload,
  ) async {
    if (!connected)
      throw const FilesFailure('Se perdió la conexión con el chat.');
    final result = Completer<Map<String, dynamic>>();
    _replies[ref] = result;
    try {
      _socket.add(jsonEncode([_joinRef, ref, _topic, event, payload]));
      return await result.future.timeout(const Duration(seconds: 10));
    } finally {
      _replies.remove(ref);
    }
  }

  void _receive(dynamic message) {
    if (message is! String) return;
    final Object? frame;
    try {
      frame = jsonDecode(message);
    } on FormatException catch (failure, stack) {
      AppErrors.record('chat.socket-response', failure, stack);
      return;
    }
    if (frame is! List ||
        frame.length != 5 ||
        frame[2] != _topic ||
        frame[4] is! Map<String, dynamic>)
      return;
    final payload = frame[4] as Map<String, dynamic>;
    if (frame[3] == 'phx_reply') {
      final result = _replies.remove(frame[1]);
      if (result == null) return;
      if (payload['status'] == 'ok') {
        final data = payload['response'];
        result.complete(data is Map<String, dynamic> ? data : {});
      } else {
        final response = payload['response'];
        final reason = response is Map<String, dynamic>
            ? response['type']
            : null;
        result.completeError(
          FilesFailure(switch (reason) {
            'forbidden' => 'Tu cuenta no tiene permiso para esta acción.',
            'message-deleted' ||
            'not-found' => 'El mensaje ya no está disponible.',
            'invalid-attachment' =>
              'El archivo no se puede adjuntar a este mensaje.',
            'group-archived' => 'El grupo está archivado.',
            'messages-unavailable' =>
              'El chat no está disponible temporalmente. Puedes reintentar.',
            _ => 'Core rechazó el envío. Puedes reintentar.',
          }),
        );
      }
    } else if (const {
          'message.created',
          'message.updated',
          'message.deleted',
          'reaction.updated',
        }.contains(frame[3]) &&
        payload['payload'] is Map<String, dynamic>) {
      final data = payload['payload'] as Map<String, dynamic>;
      switch (frame[3]) {
        case 'message.created':
        case 'message.updated':
          _onMessage(data);
        case 'message.deleted':
          _onMessage({...data, 'deleted': true});
        case 'reaction.updated':
          _onMessage(data);
      }
    } else if (frame[3] == 'access.revoked' ||
        frame[3] == 'token.expired' ||
        frame[3] == 'phx_error' ||
        frame[3] == 'phx_close') {
      unawaited(close());
    }
  }

  void _disconnect() {
    if (_closed.isCompleted) return;
    _closed.complete();
    _heartbeat?.cancel();
    for (final reply in _replies.values) {
      reply.completeError(
        const FilesFailure('Se perdió la conexión con el chat.'),
      );
    }
    _replies.clear();
  }

  Future<void> close() async {
    _disconnect();
    await _socket.close();
  }
}

class FilesFailure implements Exception {
  const FilesFailure(this.message, {this.retryable = false, this.statusCode});

  final bool retryable;
  final String message;
  final int? statusCode;

  bool get isNotFound => statusCode == 404;
  bool get isForbidden => statusCode == 403;
  bool get isUnavailable => statusCode == 403 || statusCode == 404;
}

String messageId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}
