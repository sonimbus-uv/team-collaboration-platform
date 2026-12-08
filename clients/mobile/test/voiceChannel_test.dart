import 'dart:collection';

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
          GroupApiClient(client, Uri.https('core.example')),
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
      expect(vm.participants.single, (name: 'Cuenta B', local: false));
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
