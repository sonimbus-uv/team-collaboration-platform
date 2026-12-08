import 'package:flutter/material.dart' show StringCharacters;

import '../../data/groups/groupRepository.dart';
import '../../data/groups/groupApiClient.dart';
import 'groupOperationViewModel.dart';

class ChannelsViewModel extends GroupOperationViewModel {
  ChannelsViewModel(this._repository, this.groupId);
  final GroupRepository _repository;
  final String groupId;
  List<Map<String, dynamic>> channels = [];
  bool canManage = false;
  bool loaded = false;
  Future<bool> load() => run(() async {
    loaded = false;
    canManage = false;
    final group = await _repository.group(groupId);
    final roles = await _repository.roles(groupId);
    channels = await _repository.channels(groupId);
    canManage =
        group['archived_at'] == null &&
        roles.any(
          (r) =>
              r['role'] == group['role'] &&
              r['permissions']['manage_channels'] == true,
        );
    loaded = true;
  }, 'No se pudieron cargar los canales.');

  Future<bool> save({
    String? id,
    required String name,
    required String description,
    required String type,
    required String minRole,
  }) => run(() async {
    if (!canManage)
      throw const GroupFailure(
        'No puedes modificar los canales de este grupo.',
      );
    final trimmed = name.trim();
    if (!RegExp(r'^[a-z0-9-]{1,80}$').hasMatch(trimmed)) {
      throw const GroupFailure(
        'Usa entre 1 y 80 letras minúsculas, números o guiones.',
      );
    }
    if (description.characters.length > 500)
      throw const GroupFailure('La descripción admite hasta 500 caracteres.');
    if (id == null) {
      await _repository.createChannel(
        groupId,
        trimmed,
        description.trim(),
        type,
        minRole,
      );
    } else {
      await _repository.updateChannel(groupId, id, trimmed, description.trim());
    }
  }, 'No se pudo confirmar el cambio. Actualiza la lista antes de reintentar.');

  Future<bool> delete(String id) => run(() async {
    if (!canManage)
      throw const GroupFailure('No puedes eliminar canales de este grupo.');
    await _repository.deleteChannel(groupId, id);
    channels = channels.where((c) => c['id'] != id).toList();
  }, 'No se pudo confirmar la eliminación. Actualiza la lista.');
}
