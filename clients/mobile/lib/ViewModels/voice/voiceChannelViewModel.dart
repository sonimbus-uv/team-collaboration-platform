import '../../utilities/app_errors.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../data/groups/groupApiClient.dart';
import '../../data/voice/voicePresence.dart';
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
  VoicePresence? _presence;
  List<({String id, String name, bool local, bool mic, bool camera})>
  get participants {
    final room = _room;
    if (room == null) return [];
    final core = _presence?.members ?? const <String, VoiceMember>{};
    final media = <String, lk.Participant>{
      if (room.localParticipant case final p?) p.identity: p,
      for (final p in room.remoteParticipants.values) p.identity: p,
    };
    return [
      for (final id in {...media.keys, ...core.keys})
        (
          id: id,
          name:
              core[id]?.name ??
              (media[id]!.name.isEmpty ? id : media[id]!.name),
          local:
              id == room.localParticipant?.identity ||
              id == _presence?.accountId,
          mic: media[id]?.isMicrophoneEnabled() ?? core[id]!.mic,
          camera: media[id]?.isCameraEnabled() ?? core[id]!.camera,
        ),
    ];
  }

  void _roomChanged() {
    if (connected && _presence == null) {
      final presence = _repository.presence(channelId, _refresh);
      _presence = presence;
      presence.setMic(microphone);
      unawaited(presence.connect());
    } else if (!connected && !reconnecting) {
      _presence?.close();
      _presence = null;
    }
    _presence?.setMic(microphone);
    _refresh();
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
      room.addListener(_roomChanged);
      await room.connect(access.url, access.token);
      if (_active) {
        _roomChanged();
        await setMicrophone(true);
      }
    } on GroupFailure catch (failure) {
      error = failure.message;
    } catch (failure, stack) {
      error = AppErrors.message(
        'voice.join',
        failure,
        stack,
        'No se pudo conectar a la sala de voz.',
      );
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
    } catch (failure, stack) {
      AppErrors.record('voice.microphone', failure, stack);
      error = 'No se pudo cambiar el micrófono. Revisa el permiso de audio.';
    } finally {
      _presence?.setMic(microphone);
      switchingMic = false;
      _refresh();
    }
  }

  Future<void> _releaseRoom() async {
    _presence?.close();
    _presence = null;
    final room = _room;
    _room = null;
    if (room == null) return;
    room.removeListener(_roomChanged);
    try {
      try {
        await room.disconnect();
      } finally {
        await room.dispose();
      }
    } catch (failure, stack) {
      AppErrors.record('voice.close', failure, stack);
    }
  }

  @override
  void dispose() {
    _active = false;
    unawaited(_releaseRoom());
    super.dispose();
  }
}
