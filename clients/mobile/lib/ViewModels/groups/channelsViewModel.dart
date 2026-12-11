import '../../utilities/input_validation.dart';

import '../../data/groups/groupRepository.dart';
import '../../data/groups/group_permissions.dart';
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
    canManage = GroupPermissions(group, roles).canManageChannels;
    loaded = true;
  }, 'No se pudieron cargar los canales.');

  Future<bool> save({
    String? id,
    required String name,
    required String description,
    required String type,
  }) => run(() async {
    if (!canManage)
      throw const GroupFailure(
        'No puedes modificar los canales de este grupo.',
      );
    final trimmed = name.trim();
    final validation =
        textError(trimmed, field: 'Nombre del canal', min: 1, max: 80) ??
        textError(description, field: 'Descripción', max: 500);
    if (validation != null) throw GroupFailure(validation);
    if (!RegExp(r'^[A-Za-zÀ-ÖØ-öø-ÿĀ-ſ0-9() -]+$').hasMatch(trimmed)) {
      throw const GroupFailure(
        'Usa de 1 a 80 caracteres: letras, números, espacios, guiones o paréntesis.',
      );
    }
    if (id == null) {
      if (type != 'text' && type != 'voice') {
        throw const GroupFailure('Elige crear un canal de texto o de voz.');
      }
      await _repository.createChannel(
        groupId,
        trimmed,
        description.trim(),
        type,
        'member',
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
