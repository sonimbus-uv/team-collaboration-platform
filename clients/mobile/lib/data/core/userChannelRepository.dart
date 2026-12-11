import '../../utilities/app_errors.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../auth/authApiClient.dart';

typedef UserChannelEvent = ({
  String accountId,
  String name,
  Map<String, dynamic> payload,
});

class UserChannelRepository {
  UserChannelRepository(this.gateway, this.restore, this.refreshRejected);
  final Uri gateway;
  final Future<AuthSession?> Function() restore;
  final Future<void> Function(String) refreshRejected;
  final _events = StreamController<UserChannelEvent>.broadcast(sync: true);
  Stream<UserChannelEvent> get events => _events.stream;
  AuthSession? _session;
  HttpClient? _client;
  WebSocket? _socket;
  Timer? _retry;
  int _generation = 0;
  int _delay = 1;
  bool _disposed = false;

  void setSession(AuthSession? session) {
    if (_disposed ||
        (_session?.sessionId == session?.sessionId &&
            _session?.accountId == session?.accountId &&
            _session?.accessToken == session?.accessToken))
      return;
    _generation++;
    _retry?.cancel();
    _client?.close(force: true);
    _socket?.close();
    _socket = null;
    _session = session;
    _delay = 1;
    if (session != null) unawaited(_listen(_generation, session));
  }

  Future<void> _listen(int generation, AuthSession session) async {
    final topic = 'user:${session.accountId}';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    _client = client;
    WebSocket? socket;
    Timer? joinDeadline;
    Timer? heartbeat;
    try {
      final uri = gateway.replace(
        scheme: gateway.scheme == 'https' ? 'wss' : 'ws',
        path: '/socket/websocket',
        queryParameters: {'vsn': '2.0.0'},
      );
      final bearer = base64
          .encode(utf8.encode(session.accessToken))
          .replaceAll('=', '');
      // Closing this attempt's client also cancels a stalled upgrade.
      joinDeadline = Timer(const Duration(seconds: 10), () {
        client.close(force: true);
        socket?.close();
      });
      final connection = await WebSocket.connect(
        uri.toString(),
        customClient: client,
        protocols: ['phoenix', 'base64url.bearer.phx.$bearer'],
      );
      socket = connection;
      if (generation != _generation) return;
      _socket = connection;
      connection.pingInterval = const Duration(seconds: 20);
      connection.add(jsonEncode(['1', '1', topic, 'phx_join', {}]));
      var joined = false;
      var sequence = 1;
      await for (final raw in connection) {
        if (generation != _generation) break;
        if (raw is! String) continue;
        final frame = jsonDecode(raw);
        if (frame is! List || frame.length != 5 || frame[2] != topic) continue;
        final event = frame[3], payload = frame[4];
        if (event == 'token.expired') {
          await refreshRejected(session.accessToken);
          break;
        }
        if (event == 'phx_close' || event == 'phx_error') break;
        if (!joined && event == 'phx_reply' && frame[1] == '1') {
          if (payload is! Map || payload['status'] != 'ok') break;
          joined = true;
          joinDeadline.cancel();
          _delay = 1;
          heartbeat = Timer.periodic(const Duration(seconds: 25), (_) {
            connection.add(
              jsonEncode([null, '${++sequence}', 'phoenix', 'heartbeat', {}]),
            );
          });
        } else if (joined &&
            event is String &&
            payload is Map<String, dynamic>) {
          _events.add((
            accountId: session.accountId,
            name: event,
            payload: payload,
          ));
        }
      }
    } on UnsupportedError catch (failure, stack) {
      AppErrors.record('events.transport', failure, stack);
    } catch (failure, stack) {
      if (generation == _generation)
        AppErrors.record('events.connect', failure, stack);
    } finally {
      joinDeadline?.cancel();
      heartbeat?.cancel();
      client.close(force: true);
      try {
        await socket?.close();
      } on WebSocketException catch (failure, stack) {
        AppErrors.record('events.close', failure, stack);
      }
      if (generation == _generation) {
        _socket = null;
        _scheduleRetry(generation);
      }
    }
  }

  void _scheduleRetry(int generation) {
    _retry = Timer(Duration(seconds: _delay), () async {
      try {
        final current = await restore();
        if (generation != _generation) return;
        setSession(current);
        if (current != null && generation == _generation)
          unawaited(_listen(generation, current));
      } catch (failure, stack) {
        if (generation == _generation) {
          AppErrors.record('events.reconnect', failure, stack);
          _scheduleRetry(generation);
        }
      }
    });
    _delay = math.min(_delay * 2, 30);
  }

  void dispose() {
    setSession(null);
    _disposed = true;
    _events.close();
  }
}
