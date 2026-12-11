import 'dart:collection';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mobile/data/voice/voicePresence.dart';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/data/groups/groupApiClient.dart';
import 'package:mobile/data/voice/voiceRepository.dart';
import 'package:mobile/ViewModels/voice/voiceChannelViewModel.dart';

class SignedIn extends Fake implements AuthRepository {
  @override
  Future<AuthSession?> restoreSession() async => AuthSession(
    accessToken: 'access',
    refreshToken: 'refresh',
    accessExpiresIn: const Duration(minutes: 5),
    sessionExpiresAt: DateTime.utc(2030),
    sessionId: 'session',
    accountId: 'a',
  );
}

class Remote extends Fake implements lk.RemoteParticipant {
  @override
  String get identity => 'b';
  @override
  bool isMicrophoneEnabled() => false;
  @override
  bool isCameraEnabled() => false;
  @override
  String get name => 'Cuenta B';
}

class TestRoom extends Fake implements lk.Room {
  final peers = <String, lk.RemoteParticipant>{};
  @override
  UnmodifiableMapView<String, lk.RemoteParticipant> get remoteParticipants =>
      UnmodifiableMapView(peers);
  @override
  lk.LocalParticipant? get localParticipant => null;
  @override
  lk.ConnectionState connectionState = lk.ConnectionState.disconnected;
  late VoidCallback changed;
  @override
  void addListener(VoidCallback callback) => changed = callback;
  @override
  void removeListener(VoidCallback callback) {}
  @override
  Future<void> connect(
    String url,
    String token, {
    lk.ConnectOptions? connectOptions,
    lk.RoomOptions? roomOptions,
    lk.FastConnectOptions? fastConnectOptions,
  }) async {
    connectionState = lk.ConnectionState.connected;
  }

  @override
  Future<void> disconnect() async {
    connectionState = lk.ConnectionState.disconnected;
  }

  @override
  Future<bool> dispose() async => true;
}

void main() {
  test(
    'Core presence tracks sessions, publishes mic changes and leaves on close',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final joined = Completer<void>(),
          updated = Completer<void>(),
          left = Completer<void>();
      late WebSocket peer;
      const topic = 'voice:team';
      Map<String, dynamic> meta(String ref, bool mic) => {
        'phx_ref': ref,
        'display_name': 'Cuenta B',
        'mic': mic,
        'camera': false,
      };
      void push(String event, Map data) =>
          peer.add(jsonEncode([null, null, topic, event, data]));
      server.listen((request) async {
        expect(request.uri.path, '/socket/websocket');
        peer = await WebSocketTransformer.upgrade(
          request,
          protocolSelector: (_) => 'phoenix',
        );
        peer.listen((raw) {
          final frame = jsonDecode(raw as String);
          expect(frame[2], topic);
          if (frame[3] == 'phx_join') {
            expect(frame[4], {'mic': false, 'camera': false});
            peer.add(
              jsonEncode([
                '1',
                '1',
                topic,
                'phx_reply',
                {'status': 'ok', 'response': {}},
              ]),
            );
            push('presence_state', {
              'b': {
                'metas': [meta('first', false)],
              },
            });
            joined.complete();
          } else if (frame[3] == 'voice.update') {
            expect(frame[4], {'mic': true});
            updated.complete();
          }
        }, onDone: left.complete);
      });
      final changes = StreamController<void>.broadcast(sync: true);
      final presence = VoicePresence(
        Uri.parse('http://127.0.0.1:${server.port}'),
        SignedIn(),
        'team',
        () => changes.add(null),
      );
      addTearDown(() async {
        presence.close();
        await changes.close();
      });
      final initial = changes.stream.first;
      final listening = presence.connect();
      await joined.future;
      await initial;
      expect(presence.members['b']?.mic, false);
      presence.setMic(true);
      await updated.future;
      Future<void> diff(Map joins, Map leaves) async {
        final next = changes.stream.first;
        push('presence_diff', {'joins': joins, 'leaves': leaves});
        await next;
      }

      await diff({
        'b': {
          'metas': [meta('second', true)],
        },
      }, {});
      expect(presence.members.length, 1);
      expect(presence.members['b']?.mic, true);
      await diff({}, {
        'b': {
          'metas': [meta('first', false)],
        },
      });
      expect(presence.members.containsKey('b'), true);
      await diff({}, {
        'b': {
          'metas': [meta('second', true)],
        },
      });
      expect(presence.members, isEmpty);
      presence.close();
      await listening;
      await left.future;
    },
  );
  test(
    'las entradas y salidas de LiveKit actualizan la lista y salir desconecta',
    () async {
      final room = TestRoom();
      final client = MockClient(
        (req) async => http.Response(
          '{"data":{"url":"wss://media.example","token":"room"}}',
          200,
        ),
      );
      final vm = VoiceChannelViewModel(
        VoiceRepository(
          SignedIn(),
          GroupApiClient(client, Uri.http('127.0.0.1:1')),
        ),
        'team',
        createRoom: () => room,
      );
      await vm.join();
      expect(vm.connected, true);
      var notifications = 0;
      vm.addListener(() => notifications++);
      room.peers['b'] = Remote();
      room.changed();
      expect(vm.participants.single, (
        id: 'b',
        name: 'Cuenta B',
        local: false,
        mic: false,
        camera: false,
      ));
      room.peers.clear();
      room.changed();
      expect(vm.participants, isEmpty);
      expect(notifications, 2);
      vm.dispose();
      expect(room.connectionState, lk.ConnectionState.disconnected);
    },
  );
  test('solicita a Core acceso al canal con la sesión de Auth', () async {
    final client = MockClient((req) async {
      expect(req.method, 'POST');
      expect(req.url.path, '/api/v1/channels/team/voice-token');
      expect(req.headers['Authorization'], 'Bearer access');
      return http.Response(
        '{"data":{"url":"wss://media.example","token":"room"}}',
        200,
      );
    });
    final repo = VoiceRepository(
      SignedIn(),
      GroupApiClient(client, Uri.https('core.example')),
    );
    expect(await repo.issueToken('team'), (
      url: 'wss://media.example',
      token: 'room',
    ));
  });
  test('Core deniega el acceso antes de abrir el micrófono', () async {
    final client = MockClient((_) async => http.Response('', 403));
    final vm = VoiceChannelViewModel(
      VoiceRepository(
        SignedIn(),
        GroupApiClient(client, Uri.https('core.example')),
      ),
      'team',
    );
    await vm.join();
    expect(vm.connected, false);
    expect(vm.microphone, false);
    expect(vm.participants, isEmpty);
    expect(vm.error, isNotNull);
    vm.dispose();
  });
}
