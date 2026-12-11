class GroupPermissions {
  GroupPermissions(Map<String, dynamic> group, List<Map<String, dynamic>> roles)
    : role = group['role'] as String?,
      archived = group['archived_at'] != null,
      _permissions =
          roles
                  .where((entry) => entry['role'] == group['role'])
                  .firstOrNull?['permissions']
              as Map<String, dynamic>?;

  final String? role;
  final bool archived;
  final Map<String, dynamic>? _permissions;

  bool _allows(String permission) => _permissions?[permission] == true;

  bool get canManageGroup => role == 'admin' && _allows('manage_group');
  bool get canModerate =>
      (role == 'admin' || role == 'moderator') && _allows('moderate');
  bool get canOpenSettings => canManageGroup || canModerate || canManageRoles;
  bool get canManageChannels => !archived && _allows('manage_channels');
  bool get canInvite => !archived && _allows('invite_members');
  bool get canManageRoles =>
      !archived && role == 'admin' && _allows('manage_roles');

  bool outranks(String? targetRole) {
    const rank = {'member': 0, 'moderator': 1, 'admin': 2};
    return (rank[role] ?? -1) > (rank[targetRole] ?? 3);
  }
}
