import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../data/groups/groupApiClient.dart';
import '../../data/voice/voiceRepository.dart';

class VoiceChannelViewModel extends ChangeNotifier {
  VoiceChannelViewModel(
    this._repository,
    this.channelId, {
    lk.Room Function()? createRoom,
  }) : _createRoom = createRoom ?? lk.Room.new;
  final lk.Room Function() _createRoom;
  final VoiceRepository _repository;
  final String channelId;
  lk.Room? _room;
  bool _active = true;
  bool joining = false;
  bool switchingMic = false;
  String? error;
  bool get connected => _room?.connectionState == lk.ConnectionState.connected;
  bool get reconnecting =>
      _room?.connectionState == lk.ConnectionState.reconnecting;
  bool get microphone =>
      _room?.localParticipant?.isMicrophoneEnabled() ?? false;
  List<({String name, bool local})> get participants {
    final room = _room;
    if (room == null) return [];
    return [
      if (room.localParticipant case final p?)
        (name: p.name.isEmpty ? p.identity : p.name, local: true),
      for (final p in room.remoteParticipants.values)
        (name: p.name.isEmpty ? p.identity : p.name, local: false),
    ];
  }

  void _refresh() {
    if (_active) notifyListeners();
  }

  Future<void> join() async {
    if (joining || connected || reconnecting) return;
    joining = true;
    error = null;
    _refresh();
    try {
      await _releaseRoom();
      final access = await _repository.issueToken(channelId);
      if (!_active) return;
      final room = _createRoom();
      _room = room;
      room.addListener(_refresh);
      await room.connect(access.url, access.token);
      if (_active) await setMicrophone(true);
    } on GroupFailure catch (failure) {
      error = failure.message;
    } catch (_) {
      error = 'No se pudo conectar a la sala de voz. Comprueba la conexión e intenta de nuevo.';
      await _releaseRoom();
    } finally {
      joining = false;
      _refresh();
    }
  }

  Future<void> setMicrophone(bool enabled) async {
    if (!connected || switchingMic) return;
    switchingMic = true;
    error = null;
    _refresh();
    try {
      await _room?.localParticipant?.setMicrophoneEnabled(enabled);
    } catch (_) {
      error = 'No se pudo cambiar el micrófono. Revisa el permiso de audio.';
    } finally {
      switchingMic = false;
      _refresh();
    }
  }

  Future<void> _releaseRoom() async {
    final room = _room;
    _room = null;
    if (room == null) return;
    room.removeListener(_refresh);
    try {
      await room.disconnect();
    } finally {
      await room.dispose();
    }
  }

  @override
  void dispose() {
    _active = false;
    unawaited(_releaseRoom());
    super.dispose();
  }
}
