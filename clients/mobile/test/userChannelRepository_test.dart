import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/core/userChannelRepository.dart';

void main() {
  test(
    'one personal join per session, reconnects and switches account safely',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final topics = <String>[];
      final sockets = <WebSocket>[];
      server.listen((request) async {
        final ws = await WebSocketTransformer.upgrade(
          request,
          protocolSelector: (_) => 'phoenix',
        );
        sockets.add(ws);
        ws.listen((raw) {
          final frame = jsonDecode(raw as String);
          if (frame[3] != 'phx_join') return;
          final topic = frame[2] as String;
          topics.add(topic);
          ws.add(
            jsonEncode([
              '1',
              '1',
              topic,
              'phx_reply',
              {'status': 'ok'},
            ]),
          );
          ws.add(
            jsonEncode([
              null,
              null,
              topic,
              'notification.created',
              {'id': topics.length},
            ]),
          );
        });
      });
      AuthSession session(String id) => AuthSession(
        accountId: id,
        accessToken: 'token-$id',
        refreshToken: 'refresh',
        sessionId: 'session-$id',
        accessExpiresIn: const Duration(minutes: 5),
        sessionExpiresAt: DateTime.utc(2030),
      );
      var current = session('a');
      final repository = UserChannelRepository(
        Uri.parse('http://127.0.0.1:${server.port}'),
        () async => current,
        (_) async {},
      );
      addTearDown(() async {
        repository.dispose();
        await server.close(force: true);
      });
      Future<UserChannelEvent> next() =>
          repository.events.first.timeout(const Duration(seconds: 6));
      var event = next();
      repository.setSession(current);
      repository.setSession(current);
      expect((await event).accountId, 'a');
      event = next();
      await sockets.last.close();
      expect((await event).accountId, 'a');
      event = next();
      current = session('b');
      repository.setSession(current);
      expect((await event).accountId, 'b');
      repository.setSession(null);
      await sockets.last.done.timeout(const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 1150));
      expect(topics, ['user:a', 'user:a', 'user:b']);
    },
  );
}
