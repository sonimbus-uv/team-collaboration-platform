import '../../data/core/userChannelRepository.dart';

import 'package:flutter/material.dart' show StringCharacters;

import '../../data/groups/groupApiClient.dart';
import '../../data/groups/groupRepository.dart';
import 'groupOperationViewModel.dart';

class GroupSettingsViewModel extends GroupOperationViewModel {
  GroupSettingsViewModel(
    this._repository,
    this.groupId, {
    Stream<UserChannelEvent>? events,
  }) {
    watchGroup(events, () async {
      await run(() async {
        group = null;
        accessRevision++;
        group = await _repository.group(groupId);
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
  Future<bool> load() => run(() async {
    group = await _repository.group(groupId);
  }, _fallback);
  Future<bool> save(String name, String description) => run(() async {
    if (name.trim().characters.length < 2)
      throw const GroupFailure('Escribe al menos 2 caracteres para el nombre.');
    group = await _repository.updateGroup(
      groupId,
      name.trim(),
      description.trim(),
    );
  }, _fallback);
  Future<bool> archive() => run(() async {
    group = await _repository.archiveGroup(groupId);
  }, _fallback);
  Future<bool> delete(String confirmedName) =>
      run(() => _repository.deleteGroup(groupId, confirmedName), _fallback);
  Future<bool> leave() => run(() => _repository.leaveGroup(groupId), _fallback);
}
