import '../../utilities/app_errors.dart';

import '../../data/core/userChannelRepository.dart';
import '../../data/groups/group_permissions.dart';
import '../../data/groups/groupApiClient.dart';
import '../../data/groups/groupRepository.dart';
import '../groups/groupOperationViewModel.dart';

class MainMenuViewModel extends GroupOperationViewModel {
  MainMenuViewModel(this._repository, {Stream<UserChannelEvent>? events}) {
    watchGroup(events, () async {
      final previous = _selection;
      final ok = await load(preferredId: groupId);
      if (!ok && previous == _selection) {
        groups = [];
        await select(null);
      }
    });
  }
  final GroupRepository? _repository;
  String? groupId;
  List<Map<String, dynamic>> groups = [], channels = [];
  String? channelError;
  bool loadingChannels = false;
  GroupPermissions? _permissions;
  int _selection = 0;

  bool get canManageChannels => _permissions?.canManageChannels == true;
  bool get canOpenSettings => _permissions?.canOpenSettings == true;
  bool get canInvite => _permissions?.canInvite == true;

  bool get canViewReports =>
      groupId != null &&
      groups.any((group) => group['id'] == groupId && group['role'] == 'admin');

  Future<bool> refreshReportAccess(String id) async {
    if (groupId != id || !canViewReports) return false;
    final selection = _selection;
    final updated = await _repository!.groups();
    if (selection != _selection) return false;
    groups = updated;
    if (!groups.any((group) => group['id'] == id)) {
      await select(null);
      return false;
    }
    changed();
    return canViewReports;
  }

  Future<bool> load({String? preferredId}) => run(() async {
    final repository = _repository;
    if (repository == null) return;
    final selection = _selection;
    groups = await repository.groups();
    if (selection != _selection) preferredId = groupId;
    preferredId ??= groupId;
    final selected = groups.any((group) => group['id'] == preferredId)
        ? preferredId
        : groups.firstOrNull?['id'] as String?;
    await select(selected);
  }, 'No se pudieron cargar los grupos.');
  Future<void> select(String? id) async {
    final version = ++_selection;
    groupId = id;
    channels = [];
    channelError = null;
    loadingChannels = id != null;
    _permissions = null;
    changed();
    if (id == null) return;
    try {
      final result = await _repository!.channels(id);
      if (version == _selection) channels = result;
    } on GroupFailure catch (failure) {
      if (version == _selection) channelError = failure.message;
    } catch (failure, stack) {
      final message = AppErrors.message(
        'channels.list',
        failure,
        stack,
        'No se pudieron cargar los canales.',
      );
      if (version == _selection) channelError = message;
    }
    if (version != _selection) return;
    loadingChannels = false;
    changed();

    try {
      final group = await _repository!.group(id);
      final roles = await _repository.roles(id);
      if (version != _selection) return;
      _permissions = GroupPermissions(group, roles);
      changed();
    } catch (failure, stack) {
      AppErrors.record('groups.permissions', failure, stack);
    }
  }

  Future<bool> leave(String id) async {
    final repository = _repository;
    if (repository == null || groupId != id) return false;
    final left = await run(
      () => repository.leaveGroup(id),
      'No se pudo abandonar el grupo.',
    );
    if (left) await load();
    return left;
  }

  Future<bool> checkInvitationAccess(String id) async {
    final repository = _repository;
    if (repository == null || groupId != id || !canInvite) return false;
    return run(() async {
      final (group, roles) = await (
        repository.group(id),
        repository.roles(id),
      ).wait;
      if (groupId != id)
        throw const GroupFailure('El grupo seleccionado cambió.');
      _permissions = GroupPermissions(group, roles);
      if (!canInvite)
        throw const GroupFailure('Tu rol no tiene permiso para invitar.');
    }, 'No se pudo comprobar el permiso para invitar.');
  }
}
