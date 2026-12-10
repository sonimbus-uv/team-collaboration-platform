import '../../data/files/channel_files_api.dart';
import '../../data/core/userChannelRepository.dart';

import 'package:flutter/material.dart' show StringCharacters;

import '../../data/groups/groupApiClient.dart';
import '../../data/groups/groupRepository.dart';
import 'groupOperationViewModel.dart';

class GroupSettingsViewModel extends GroupOperationViewModel {
  GroupSettingsViewModel(
    this._repository,
    this.groupId, {
    this.files,
    Stream<UserChannelEvent>? events,
  }) {
    watchGroup(events, () async {
      await run(() async {
        group = null;
        accessRevision++;
        await _loadGroup();
      }, _fallback);
    }, groupId: groupId);
  }
  int accessRevision = 0;
  final GroupRepository _repository;
  final String groupId;
  Map<String, dynamic>? group;
  bool get admin => group?['role'] == 'admin';
  bool get archived => group?['archived_at'] != null;
  bool get editable => admin && !archived && !busy;
  static const _fallback =
      'No se pudo confirmar la operación. Vuelve a consultar el grupo.';
  final ChannelFilesApi? files;
  SelectedFile? _storedImage, _chosenImage;
  String? _uploadedId;
  String? imageError;
  SelectedFile? get image => _chosenImage ?? _storedImage;

  void discardImage() {
    _chosenImage = null;
    _uploadedId = null;
    changed();
  }

  Future<void> _loadGroup() async {
    _storedImage = null;
    _chosenImage = null;
    _uploadedId = null;
    imageError = null;
    group = await _repository.group(groupId);
    final id = group?['image_id'];
    if (id is String && files != null) {
      try {
        _storedImage = await files!.download(id);
      } on Exception {
        imageError = 'No se pudo cargar la imagen del grupo.';
      }
    }
  }

  Future<bool> load() => run(_loadGroup, _fallback);

  Future<bool> chooseImage() async {
    if (!editable || files == null) return false;
    return run(() async {
      try {
        final picked = await files!.pick();
        if (picked == null) return;
        if (!picked.isImage)
          throw const GroupFailure('Elige una imagen PNG, JPEG o WebP.');
        _chosenImage = picked;
        _uploadedId = null;
        imageError = null;
      } on FilesFailure catch (error) {
        throw GroupFailure(error.message);
      }
    }, 'No se pudo elegir la imagen.');
  }

  Future<bool> save(String name, String description) => run(() async {
    if (name.trim().characters.length < 2)
      throw const GroupFailure('Escribe al menos 2 caracteres para el nombre.');
    final chosen = _chosenImage;
    if (chosen != null && _uploadedId == null) {
      final channels = await _repository.channels(groupId);
      final channel = channels
          .where((c) => c['type'] == 'text' && c['min_role'] == 'member')
          .firstOrNull;
      if (channel == null)
        throw const GroupFailure(
          'Se necesita un canal de texto abierto a miembros para guardar la imagen.',
        );
      try {
        _uploadedId = await files!.upload(channel['id'] as String, chosen);
      } on FilesFailure catch (error) {
        throw GroupFailure(error.message);
      }
    }
    group = await _repository.updateGroup(
      groupId,
      name.trim(),
      description.trim(),
      imageId: _uploadedId,
    );
    if (chosen != null) {
      _storedImage = chosen;
      _chosenImage = null;
      _uploadedId = null;
    }
  }, _fallback);
  Future<bool> archive() => run(() async {
    group = await _repository.archiveGroup(groupId);
  }, _fallback);
  Future<bool> delete(String confirmedName) =>
      run(() => _repository.deleteGroup(groupId, confirmedName), _fallback);
  Future<bool> leave() => run(() => _repository.leaveGroup(groupId), _fallback);
}
