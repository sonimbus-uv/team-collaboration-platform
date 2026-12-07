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
  static const transferTimeout = Duration(seconds: 65);
  static final _allowed = RegExp(
    r'\.(png|jpe?g|webp|pdf|txt|csv|docx|xlsx|pptx|odt|ods|odp|zip)$',
    caseSensitive: false,
  );

  Future<String> _accessToken() async {
    final session = await _auth.restoreSession();
    if (session == null) throw const FilesFailure('Tu sesión terminó.');
    return session.accessToken;
  }

  Future<List<Map<String, dynamic>>> groups() async =>
      _rows((await _get(core, '/api/v1/groups'))['data']);

  Future<Map<String, dynamic>> createGroup(
    String name,
    String description,
  ) async {
    final response = await _http
        .post(
          core.resolve('/api/v1/groups'),
          headers: {
            'Authorization': 'Bearer ${await _accessToken()}',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'name': name,
            if (description.isNotEmpty) 'description': description,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      throw const FilesFailure('Tu sesión terminó.');
    }
    if (response.statusCode == 422) {
      throw const FilesFailure('Revisa el nombre y la descripción.');
    }
    if (response.statusCode != 201) {
      throw FilesFailure(
        'Core respondió HTTP ${response.statusCode} al crear el grupo.',
      );
    }
    return jsonDecode(utf8.decode(response.bodyBytes))['data']
        as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> group(String id) async =>
      _groupData(await _coreRequest('GET', 'groups/$id'));

  Future<Map<String, dynamic>> updateGroup(
    String id,
    String name,
    String description,
  ) async => _groupData(
    await _coreRequest(
      'PATCH',
      'groups/$id',
      data: {'name': name, 'description': description},
    ),
  );

  Future<Map<String, dynamic>> archiveGroup(String id) async =>
      _groupData(await _coreRequest('POST', 'groups/$id/archive'));

  Future<void> deleteGroup(String id, String confirmedName) async {
    await _coreRequest('DELETE', 'groups/$id', data: {'name': confirmedName});
  }

  Map<String, dynamic> _groupData(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes))['data']
          as Map<String, dynamic>;

  Future<http.Response> _coreRequest(
    String method,
    String path, {
    Map<String, Object?>? data,
    Set<int>? accepted,
  }) async {
    final request = http.Request(method, core.resolve('/api/v1/$path'));
    request.headers['Authorization'] = 'Bearer ${await _accessToken()}';
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(data));
    }
    final response = await _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 15));
    if (!(accepted ?? {method == 'DELETE' ? 204 : 200}).contains(
      response.statusCode,
    )) {
      if (response.headers['content-type']?.contains('json') == true) {
        final problem = jsonDecode(utf8.decode(response.bodyBytes));
        final message = switch (problem['type']) {
          '/problems/last-admin' =>
            'El grupo debe conservar al menos un administrador.',
          '/problems/invitation-invalid' =>
            'El código no existe, caducó, fue revocado o ya agotó sus usos.',
          '/problems/banned' => 'Tu cuenta está bloqueada en este grupo.',
          _ => null,
        };
        if (message != null) throw FilesFailure(message);
      }
      throw FilesFailure(switch (response.statusCode) {
        401 => 'Tu sesión terminó.',
        403 => 'Tu rol no permite esta acción.',
        404 => 'El recurso ya no está disponible.',
        409 => 'El grupo está archivado.',
        422 => 'Revisa los datos de la solicitud.',
        _ => 'Core respondió HTTP ${response.statusCode}.',
      });
    }
    return response;
  }

  Future<List<Map<String, dynamic>>> _groupList(String path) async {
    final response = await _coreRequest('GET', path);
    return _rows(jsonDecode(utf8.decode(response.bodyBytes))['data']);
  }

  Future<List<Map<String, dynamic>>> members(String id) =>
      _groupList('groups/$id/members');
  Future<List<Map<String, dynamic>>> roles(String id) =>
      _groupList('groups/$id/roles');
  Future<List<Map<String, dynamic>>> bans(String id) =>
      _groupList('groups/$id/bans');

  Future<void> changeMemberRole(String id, String userId, String role) async {
    await _coreRequest(
      'PATCH',
      'groups/$id/members/$userId',
      data: {'role': role},
    );
  }

  Future<void> setRolePermission(
    String id,
    String role,
    String permission,
    bool enabled,
  ) async {
    await _coreRequest(
      'PUT',
      'groups/$id/roles/$role/permissions',
      data: {
        'permissions': {permission: enabled},
      },
    );
  }

  Future<void> moderateMember(
    String id,
    String userId, {
    required bool ban,
    required String reason,
  }) async {
    final action = ban ? 'ban' : 'expel';
    await _coreRequest(
      'POST',
      'groups/$id/members/$userId/$action',
      data: {if (reason.isNotEmpty) 'reason': reason},
      accepted: {204},
    );
  }

  Future<void> unbanMember(String id, String userId) async {
    await _coreRequest('DELETE', 'groups/$id/bans/$userId');
  }

  Future<List<Map<String, dynamic>>> invitations(String groupId) async {
    final response = await _coreRequest('GET', 'groups/$groupId/invitations');
    return _rows(jsonDecode(utf8.decode(response.bodyBytes))['data']);
  }

  Future<Map<String, dynamic>> createInvitation(
    String groupId,
    int seconds,
    int? maxUses,
  ) async => _groupData(
    await _coreRequest(
      'POST',
      'groups/$groupId/invitations',
      data: {'expires_in': seconds, 'max_uses': maxUses},
      accepted: {201},
    ),
  );

  Future<void> revokeInvitation(String groupId, String invitationId) async {
    await _coreRequest('DELETE', 'groups/$groupId/invitations/$invitationId');
  }

  Future<Map<String, dynamic>> joinGroup(String code) async => _groupData(
    await _coreRequest(
      'POST',
      'invitations/join',
      data: {'code': code},
      accepted: {200, 201},
    ),
  );

  Future<void> leaveGroup(String groupId) async {
    await _coreRequest('DELETE', 'groups/$groupId/members/me');
  }

  Future<List<Map<String, dynamic>>> channels(String groupId) async =>
      _rows((await _get(core, '/api/v1/groups/$groupId/channels'))['data']);

  Future<List<Map<String, dynamic>>> messages(
    String channelId, {
    String? around,
  }) async => _rows(
    (await _get(core, '/api/v1/channels/$channelId/messages', {
      if (around != null) 'around': around,
    }))['data'],
  );

  Future<({List<Map<String, dynamic>> items, String? next})> shared(
    String groupId,
    Map<String, String> filters,
  ) async {
    final page = await _get(core, '/api/v1/groups/$groupId/files', filters);
    return (items: _rows(page['data']), next: page['next_cursor'] as String?);
  }

  Future<Map<String, dynamic>> _get(
    Uri origin,
    String path, [
    Map<String, String>? query,
  ]) async {
    final response = await _http
        .get(
          origin.replace(path: path, queryParameters: query),
          headers: {'Authorization': 'Bearer ${await _accessToken()}'},
        )
        .timeout(const Duration(seconds: 10));
    _requireSuccess(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static List<Map<String, dynamic>> _rows(Object? data) =>
      (data as List<dynamic>).cast<Map<String, dynamic>>();

  Future<SelectedFile?> pick() async {
    final file = await _files.invokeMapMethod<String, Object?>('pick');
    if (file == null) return null;
    final name = file['filename'] as String;
    final bytes = file['bytes'] as Uint8List;
    if (bytes.isEmpty || bytes.length > maxBytes || !_allowed.hasMatch(name)) {
      throw const FilesFailure(
        'Elige un tipo de archivo permitido de hasta 25 MB.',
      );
    }
    return SelectedFile(name, bytes);
  }

  Future<String> upload(String channelId, SelectedFile file) async {
    final request =
        http.MultipartRequest(
            'POST',
            gateway.replace(path: '/api/v1/channels/$channelId/files'),
          )
          ..headers['Authorization'] = 'Bearer ${await _accessToken()}'
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              file.bytes,
              filename: file.name,
            ),
          );
    final response = await _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(transferTimeout);
    _requireSuccess(response);
    return (jsonDecode(response.body)['data']['file_id']) as String;
  }

  Future<SelectedFile> download(String fileId) async {
    final response = await _http
        .get(
          gateway.replace(path: '/api/v1/files/$fileId'),
          headers: {'Authorization': 'Bearer ${await _accessToken()}'},
        )
        .timeout(transferTimeout);
    _requireSuccess(response);
    const prefix = "attachment; filename*=UTF-8''";
    final disposition = response.headers['content-disposition'];
    final name = disposition != null && disposition.startsWith(prefix)
        ? Uri.decodeComponent(disposition.substring(prefix.length))
        : 'archivo';
    return SelectedFile(name.split(RegExp(r'[/\\]')).last, response.bodyBytes);
  }

  Future<void> save(SelectedFile file) async {
    await _files.invokeMethod<bool>('save', {
      'filename': file.name,
      'bytes': file.bytes,
    });
  }

  Future<ChatChannel> open(
    String channelId,
    void Function(Map<String, dynamic>) onMessage,
  ) async {
    final encoded = base64
        .encode(utf8.encode(await _accessToken()))
        .replaceAll('=', '');
    final socket = await WebSocket.connect(
      core
          .replace(
            scheme: core.scheme == 'https' ? 'wss' : 'ws',
            path: '/socket/websocket',
            queryParameters: {'vsn': '2.0.0'},
          )
          .toString(),
      protocols: ['phoenix', 'base64url.bearer.phx.$encoded'],
    ).timeout(const Duration(seconds: 8));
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
    throw FilesFailure(switch (response.statusCode) {
      401 => 'Tu sesión terminó.',
      403 || 404 => 'El archivo o canal ya no está disponible.',
      413 => 'El tamaño máximo es de 25 MB.',
      415 => 'El tipo del archivo no está permitido.',
      _ => 'No se pudo completar la operación. Intenta nuevamente.',
    });
  }
}

class ChatChannel {
  ChatChannel(this._socket, String channelId, this._onMessage)
    : _topic = 'channel:$channelId' {
    _socket.listen(
      _receive,
      onDone: _disconnect,
      onError: (Object _) => _disconnect(),
    );
  }

  final WebSocket _socket;
  final String _topic;
  final void Function(Map<String, dynamic>) _onMessage;
  final _replies = <String, Completer<Map<String, dynamic>>>{};
  static const _joinRef = '1';
  int _sequence = 1;
  Timer? _heartbeat;

  bool get connected => _socket.readyState == WebSocket.open;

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
    return reply['message'] as Map<String, dynamic>;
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
    final frame = jsonDecode(message);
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
            'invalid-attachment' =>
              'El archivo no se puede adjuntar a este mensaje.',
            'group-archived' => 'El grupo está archivado.',
            'messages-unavailable' =>
              'El chat no está disponible temporalmente. Puedes reintentar.',
            _ => 'Core rechazó el envío. Puedes reintentar.',
          }),
        );
      }
    } else if (frame[3] == 'message.created' &&
        payload['payload'] is Map<String, dynamic>) {
      _onMessage(payload['payload'] as Map<String, dynamic>);
    } else if (frame[3] == 'message.deleted') {
      _onMessage({...payload, 'deleted': true});
    } else if (frame[3] == 'message.updated') {
      _onMessage(payload);
    } else if (frame[3] == 'access.revoked' ||
        frame[3] == 'token.expired' ||
        frame[3] == 'phx_error' ||
        frame[3] == 'phx_close') {
      unawaited(close());
    }
  }

  void _disconnect() {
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
  const FilesFailure(this.message);
  final String message;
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
