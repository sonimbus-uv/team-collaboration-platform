import '../../utilities/app_errors.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../auth/authRepository.dart';

typedef VoiceMember = ({String name, bool mic, bool camera});

class VoicePresence {
  VoicePresence(this.gateway, this.auth, String channelId, this.changed)
    : topic = 'voice:$channelId';
  final Uri gateway;
  final AuthRepository auth;
  final String topic;
  final void Function() changed;
  final _metas = <String, Map<String, Map>>{};
  String? accountId;
  String? _sessionId;
  bool _closed = false, _joined = false, _mic = false;
  WebSocket? _socket;
  HttpClient? _client;
  Timer? _retry;
  int _delay = 1, _ref = 1;

  Map<String, VoiceMember> get members => {
    for (final entry in _metas.entries)
      entry.key: (
        name: entry.value.values.last['display_name'] as String? ?? entry.key,
        mic: entry.value.values.any((m) => m['mic'] == true),
        camera: entry.value.values.any((m) => m['camera'] == true),
      ),
  };

  void _apply(dynamic presences, {required bool remove}) {
    if (presences is! Map) return;
    for (final entry in presences.entries) {
      final user = entry.key;
      if (user is! String || entry.value is! Map) continue;
      final metas = entry.value['metas'];
      if (metas is! List) continue;
      final sessions = _metas.putIfAbsent(user, () => {});
      for (final meta in metas.whereType<Map>()) {
        final ref = meta['phx_ref'];
        if (ref is! String) continue;
        if (remove) {
          sessions.remove(ref);
        } else {
          sessions[ref] = meta;
        }
      }
      if (sessions.isEmpty) _metas.remove(user);
    }
  }

  void setMic(bool mic) {
    if (_mic == mic) return;
    _mic = mic;
    if (_joined) _pushMic();
  }

  void _pushMic() => _socket?.add(
    jsonEncode([
      '1',
      '${++_ref}',
      topic,
      'voice.update',
      {'mic': _mic},
    ]),
  );

  Future<void> connect() async {
    if (_closed || _client != null) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    _client = client;
    Timer? deadline, heartbeat;
    WebSocket? socket;
    try {
      final session = await auth.restoreSession();
      if (_closed) return;
      if (session == null ||
          (_sessionId != null && session.sessionId != _sessionId)) {
        close();
        return;
      }
      accountId = session.accountId;
      _sessionId = session.sessionId;
      final uri = gateway.replace(
        scheme: gateway.scheme == 'https' ? 'wss' : 'ws',
        path: '/socket/websocket',
        queryParameters: {'vsn': '2.0.0'},
      );
      final encoded = base64
          .encode(utf8.encode(session.accessToken))
          .replaceAll('=', '');
      deadline = Timer(const Duration(seconds: 10), () {
        client.close(force: true);
        socket?.close();
      });
      final ws = await WebSocket.connect(
        uri.toString(),
        customClient: client,
        protocols: ['phoenix', 'base64url.bearer.phx.$encoded'],
      );
      socket = ws;
      if (_closed) return;
      _socket = ws;
      ws.pingInterval = const Duration(seconds: 20);
      final initialMic = _mic;
      ws.add(
        jsonEncode([
          '1',
          '1',
          topic,
          'phx_join',
          {'mic': initialMic, 'camera': false},
        ]),
      );
      await for (final raw in ws) {
        if (_closed) break;
        if (raw is! String) continue;
        final frame = jsonDecode(raw);
        if (frame is! List || frame.length != 5 || frame[2] != topic) continue;
        final event = frame[3], data = frame[4];
        if (event == 'token.expired') {
          await auth.checkRejectedToken(session.accessToken);
          break;
        }
        if (event == 'phx_close' || event == 'phx_error') break;
        if (data is! Map) continue;
        if (event == 'phx_reply') {
          if (data['status'] != 'ok') break;
          if (frame[1] == '1' && !_joined) {
            deadline.cancel();
            _joined = true;
            _delay = 1;
            if (initialMic != _mic) _pushMic();
            heartbeat = Timer.periodic(
              const Duration(seconds: 25),
              (_) => ws.add(
                jsonEncode([null, '${++_ref}', 'phoenix', 'heartbeat', {}]),
              ),
            );
          }
        } else if (_joined && event == 'presence_state') {
          _metas.clear();
          _apply(data, remove: false);
          changed();
        } else if (_joined && event == 'presence_diff') {
          _apply(data['joins'], remove: false);
          _apply(data['leaves'], remove: true);
          changed();
        }
      }
    } catch (failure, stack) {
      if (!_closed) AppErrors.record('voice.presence', failure, stack);
    } finally {
      deadline?.cancel();
      heartbeat?.cancel();
      _joined = false;
      _socket = null;
      _client = null;
      client.close(force: true);
      try {
        await socket?.close();
      } on WebSocketException catch (failure, stack) {
        AppErrors.record('voice.presence-close', failure, stack);
      }
      _metas.clear();
      if (!_closed) {
        changed();
        _retry = Timer(Duration(seconds: _delay), connect);
        _delay = math.min(30, _delay * 2);
      }
    }
  }

  void close() {
    _closed = true;
    _retry?.cancel();
    _client?.close(force: true);
    _socket?.close();
    _metas.clear();
  }
}
