import '../../utilities/input_validation.dart';

import '../../data/groups/groupApiClient.dart';
import '../../data/groups/groupRepository.dart';
import '../../data/groups/group_permissions.dart';
import 'groupOperationViewModel.dart';

class GroupAccessPanelViewModel extends GroupOperationViewModel {
  GroupAccessPanelViewModel(this._repository, this.groupId, this.moderation);
  final GroupRepository _repository;
  final String groupId;
  final bool moderation;
  List<Map<String, dynamic>> members = [], bans = [];
  String query = '';
  GroupPermissions? _permissions;
  bool ready = false;
  static const _fallback =
      'No se pudo confirmar la operación. Actualiza los datos.';
  bool get canViewModeration => _permissions?.canModerate == true;
  bool get canModifyModeration =>
      canViewModeration && _permissions?.archived == false && !busy;
  bool canModerate(String? role) =>
      canModifyModeration && _permissions!.outranks(role);

  bool canChangeRole(String? role) =>
      !busy &&
      _permissions?.canManageRoles == true &&
      _permissions!.outranks(role);

  String name(Map<String, dynamic> person) =>
      person['display_name'] as String? ?? person['user_id'] as String;
  void filter(String value) {
    query = value.trim();
    changed();
  }

  Iterable<Map<String, dynamic>> get matches => members.where(
    (m) =>
        name(m).toLowerCase().contains(query.toLowerCase()) ||
        m['user_id'].toString().contains(query),
  );
  Future<bool> load() => run(() async {
    ready = false;
    final api = _repository, id = groupId;
    final detail = await api.group(id);
    final roles = await api.roles(id);
    final permissions = GroupPermissions(detail, roles);
    final members = !moderation || permissions.canModerate
        ? await api.members(id)
        : <Map<String, dynamic>>[];
    final bans = moderation && permissions.canModerate
        ? await api.bans(id)
        : <Map<String, dynamic>>[];

    _permissions = permissions;
    this.members = members;
    this.bans = bans;
    ready = true;
  }, _fallback);
  Future<bool> changeRole(String userId, String role) {
    final member = members
        .where((person) => person['user_id'] == userId)
        .firstOrNull;
    if (member == null ||
        !canChangeRole(member['role'] as String?) ||
        member['role'] == role) {
      return Future.value(false);
    }
    return run(() async {
      members = await _repository.members(groupId);
      final current = members
          .where((person) => person['user_id'] == userId)
          .firstOrNull;
      if (current == null ||
          !_permissions!.outranks(current['role'] as String?)) {
        throw const GroupFailure(
          'Solo puedes cambiar el rol de un integrante con un rol inferior.',
        );
      }
      if (current['role'] != role)
        await _repository.changeMemberRole(groupId, userId, role);
    }, _fallback);
  }

  Future<bool> moderateMember(String userId, bool ban, String reason) {
    final target = members
        .where((person) => person['user_id'] == userId)
        .firstOrNull;
    if (!canModerate(target?['role'] as String?)) return Future.value(false);
    return run(() async {
      final validation = textError(reason, field: 'Motivo', max: 500);
      if (validation != null) throw GroupFailure(validation);
      await _repository.moderateMember(
        groupId,
        userId,
        ban: ban,
        reason: reason.trim(),
      );
    }, _fallback);
  }

  Future<bool> unban(String userId) => canModifyModeration
      ? run(() => _repository.unbanMember(groupId, userId), _fallback)
      : Future.value(false);
}
