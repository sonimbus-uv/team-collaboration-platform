import '../../data/files/channel_files_api.dart';
import '../../data/core/userChannelRepository.dart';

import '../../utilities/app_errors.dart';
import '../../utilities/input_validation.dart';

import '../../data/groups/groupApiClient.dart';
import '../../data/groups/group_permissions.dart';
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
        permissions = null;
        accessRevision++;
        await _loadGroup();
      }, _fallback);
    }, groupId: groupId);
  }
  int accessRevision = 0;
  final GroupRepository _repository;
  final String groupId;
  Map<String, dynamic>? group;
  GroupPermissions? permissions;
  bool get canOpen => permissions?.canOpenSettings == true;
  bool get admin => permissions?.canManageGroup == true;
  bool get archived => group?['archived_at'] != null;
  bool get editable => admin && !archived && !busy;
  static const _fallback =
      'No se pudo confirmar la operación. Vuelve a consultar el grupo.';
  final ChannelFilesApi? files;
  SelectedFile? image;
  String? imageError;

  Future<void> _loadGroup() async {
    image = null;
    imageError = null;
    final (detail, roles) = await (
      _repository.group(groupId),
      _repository.roles(groupId),
    ).wait;
    permissions = GroupPermissions(detail, roles);
    group = canOpen ? detail : null;
    final id = group?['image_id'];
    if (id is String && files != null) {
      try {
        image = await files!.download(id);
      } on FilesFailure catch (failure) {
        imageError = failure.message;
      } catch (failure, stack) {
        imageError = AppErrors.message(
          'groups.image',
          failure,
          stack,
          'No se pudo cargar la imagen del grupo.',
        );
      }
    }
  }

  Future<bool> load() => run(_loadGroup, _fallback);

  Future<bool> save(String name, String description) {
    if (!editable) return Future.value(false);
    return run(() async {
      final validation =
          textError(name, field: 'Nombre del grupo', min: 2, max: 100) ??
          textError(description, field: 'Descripción', max: 500);
      if (validation != null) throw GroupFailure(validation);
      group = await _repository.updateGroup(
        groupId,
        name.trim(),
        description.trim(),
      );
    }, _fallback);
  }

  Future<bool> delete(String confirmedName) => run(() async {
    if (confirmedName.isEmpty || confirmedName != group?['name']) {
      throw const GroupFailure(
        'Escribe el nombre exacto del grupo para eliminarlo.',
      );
    }
    await _repository.deleteGroup(groupId, confirmedName);
  }, _fallback);
  Future<bool> leave() => run(() => _repository.leaveGroup(groupId), _fallback);
}
