import '../../data/groups/groupRepository.dart';
import 'groupOperationViewModel.dart';

class GroupAccessPanelViewModel extends GroupOperationViewModel {
  GroupAccessPanelViewModel(this._repository, this.groupId, this.moderation);
  final GroupRepository _repository;
  final String groupId;
  final bool moderation;
  List<Map<String, dynamic>> members = [], roleRows = [], bans = [];
  String myRole = '', query = '';
  bool writable = false, ready = false;
  static const _fallback =
      'No se pudo confirmar la operación. Actualiza los datos.';
  bool can(String permission) => roleRows.any(
    (row) => row['role'] == myRole && row['permissions'][permission] == true,
  );
  bool get editable => writable && !busy;
  bool canEditPermission(String permission) =>
      editable &&
      can('manage_roles') &&
      !{'manage_roles', 'manage_group'}.contains(permission);
  bool canModerate(String role) {
    const ranks = {'member': 0, 'moderator': 1, 'admin': 2};
    return editable &&
        can('moderate') &&
        (ranks[myRole] ?? -1) > (ranks[role] ?? 3);
  }

  String name(Map<String, dynamic> person) =>
      person['display_name'] as String? ?? person['user_id'] as String;
  void filter(String value) {
    query = value;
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
    final role = detail['role'] as String;
    final moderate = roles.any(
      (r) => r['role'] == role && r['permissions']['moderate'] == true,
    );
    final members = !moderation || moderate
        ? await api.members(id)
        : <Map<String, dynamic>>[];
    final bans = moderation && moderate
        ? await api.bans(id)
        : <Map<String, dynamic>>[];

    myRole = role;
    writable = detail['archived_at'] == null;
    this.members = members;
    roleRows = roles;
    this.bans = bans;
    ready = true;
  }, _fallback);
  Future<bool> changeRole(String userId, String role) =>
      run(() => _repository.changeMemberRole(groupId, userId, role), _fallback);
  Future<bool> moderateMember(String userId, bool ban, String reason) => run(
    () => _repository.moderateMember(groupId, userId, ban: ban, reason: reason),
    _fallback,
  );
  Future<bool> setPermission(String role, String permission, bool enabled) =>
      run(
        () => _repository.setRolePermission(groupId, role, permission, enabled),
        _fallback,
      );
  Future<bool> unban(String userId) =>
      run(() => _repository.unbanMember(groupId, userId), _fallback);
}
