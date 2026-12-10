import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/authRepository.dart';
import 'groupApiClient.dart';

class GroupRepository {
  GroupRepository(this._auth, this._api);
  final AuthRepository _auth;
  final GroupApiClient _api;
  Future<http.Response> _coreRequest(
    String method,
    String path, {
    Map<String, Object?>? data,
    Set<int>? accepted,
  }) async {
    final session = await _auth.restoreSession();
    if (session == null) throw const GroupFailure('Tu sesión terminó.');
    return _api.request(
      method,
      path,
      token: session.accessToken,
      data: data,
      accepted: accepted,
    );
  }

  static List<Map<String, dynamic>> _rows(Object? data) =>
      (data as List).cast<Map<String, dynamic>>();
  Future<List<Map<String, dynamic>>> groups() => _groupList('groups');

  Future<Map<String, dynamic>> createGroup(
    String name,
    String description,
  ) async => _groupData(
    await _coreRequest(
      'POST',
      'groups',
      data: {
        'name': name,
        if (description.isNotEmpty) 'description': description,
      },
      accepted: {201},
    ),
  );

  Future<Map<String, dynamic>> group(String id) async =>
      _groupData(await _coreRequest('GET', 'groups/$id'));

  Future<Map<String, dynamic>> updateGroup(
    String id,
    String name,
    String description, {
    String? imageId,
  }) async => _groupData(
    await _coreRequest(
      'PATCH',
      'groups/$id',
      data: {
        'name': name,
        'description': description,
        if (imageId != null) 'image_id': imageId,
      },
    ),
  );

  Future<Map<String, dynamic>> archiveGroup(String id) async =>
      _groupData(await _coreRequest('POST', 'groups/$id/archive'));

  Future<void> deleteGroup(String id, String confirmedName) async {
    await _coreRequest('DELETE', 'groups/$id', data: {'name': confirmedName});
  }

  Map<String, dynamic> _groupData(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes))['data']
          as Map<String, dynamic>;

  Future<List<Map<String, dynamic>>> _groupList(String path) async {
    final response = await _coreRequest('GET', path);
    return _rows(jsonDecode(utf8.decode(response.bodyBytes))['data']);
  }

  Future<List<Map<String, dynamic>>> projects(
    String groupId, {
    required bool archived,
  }) => _groupList('groups/$groupId/projects?archived=$archived');

  Future<Map<String, dynamic>> project(String id) async =>
      _groupData(await _coreRequest('GET', 'projects/$id'));

  Future<Map<String, dynamic>> saveProject(
    String groupId,
    String? id,
    Map<String, Object?> fields,
  ) async => _groupData(
    await _coreRequest(
      id == null ? 'POST' : 'PATCH',
      id == null ? 'groups/$groupId/projects' : 'projects/$id',
      data: fields,
      accepted: {id == null ? 201 : 200},
    ),
  );

  Future<void> archiveProject(String id, {required bool confirm}) async {
    await _coreRequest(
      'POST',
      'projects/$id/archive',
      data: {'confirm': confirm},
    );
  }

  Future<String?> currentAccountId() async =>
      (await _auth.restoreSession())?.accountId;
  Future<List<Map<String, dynamic>>> tasks(String projectId) =>
      _groupList('projects/$projectId/tasks');
  Future<Map<String, dynamic>> task(String id) async =>
      _groupData(await _coreRequest('GET', 'tasks/$id'));
  Future<Map<String, dynamic>> createTask(
    String projectId,
    Map<String, Object?> fields,
  ) async => _groupData(
    await _coreRequest(
      'POST',
      'projects/$projectId/tasks',
      data: fields,
      accepted: {201},
    ),
  );
  Future<Map<String, dynamic>> editTask(
    String id,
    Map<String, Object?> fields,
  ) async => _groupData(await _coreRequest('PATCH', 'tasks/$id', data: fields));
  Future<Map<String, dynamic>> assignTask(
    String id,
    int version,
    String? userId,
  ) async => _groupData(
    await _coreRequest(
      'PUT',
      'tasks/$id/assignee',
      data: {'version': version, 'assignee_id': userId},
    ),
  );
  Future<Map<String, dynamic>> setTaskStatus(
    String id,
    int version,
    String status,
  ) async => _groupData(
    await _coreRequest(
      'PUT',
      'tasks/$id/status',
      data: {'version': version, 'status': status},
    ),
  );
  Future<void> deleteTask(String id) async {
    await _coreRequest('DELETE', 'tasks/$id');
  }

  Future<Map<String, dynamic>?> visibleProfile() async {
    final response = await _coreRequest(
      'GET',
      'me/profile',
      accepted: {200, 404},
    );
    return response.statusCode == 404 ? null : _groupData(response);
  }

  Future<Map<String, dynamic>> saveVisibleName(String name) async => _groupData(
    await _coreRequest('PUT', 'me/profile', data: {'display_name': name}),
  );
  Future<Map<String, dynamic>> inbox({
    required bool unread,
    String? before,
  }) async {
    final uri = Uri(
      path: 'me/notifications',
      queryParameters: {
        'unread': unread.toString(),
        if (before != null) 'before': before,
      },
    );
    final response = await _coreRequest('GET', uri.toString());
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> readNotification(String id) async =>
      _groupData(await _coreRequest('POST', 'me/notifications/$id/read'));
  Future<void> readAllNotifications() async {
    await _coreRequest('POST', 'me/notifications/read-all');
  }

  Future<List<Map<String, dynamic>>> members(String id) =>
      _groupList('groups/$id/members');
  Future<List<Map<String, dynamic>>> roles(String id) =>
      _groupList('groups/$id/roles');
  Future<List<Map<String, dynamic>>> bans(String id) =>
      _groupList('groups/$id/bans');

  Future<void> changeMemberRole(String id, String userId, String role) async {
    await _coreRequest(
      'PATCH',
      'groups/$id/members/$userId',
      data: {'role': role},
    );
  }

  Future<void> setRolePermission(
    String id,
    String role,
    String permission,
    bool enabled,
  ) async {
    await _coreRequest(
      'PUT',
      'groups/$id/roles/$role/permissions',
      data: {
        'permissions': {permission: enabled},
      },
    );
  }

  Future<void> moderateMember(
    String id,
    String userId, {
    required bool ban,
    required String reason,
  }) async {
    final action = ban ? 'ban' : 'expel';
    await _coreRequest(
      'POST',
      'groups/$id/members/$userId/$action',
      data: {if (reason.isNotEmpty) 'reason': reason},
      accepted: {204},
    );
  }

  Future<void> unbanMember(String id, String userId) async {
    await _coreRequest('DELETE', 'groups/$id/bans/$userId');
  }

  Future<List<Map<String, dynamic>>> invitations(String groupId) async {
    final response = await _coreRequest('GET', 'groups/$groupId/invitations');
    return _rows(jsonDecode(utf8.decode(response.bodyBytes))['data']);
  }

  Future<Map<String, dynamic>> createInvitation(
    String groupId,
    int seconds,
    int? maxUses,
  ) async => _groupData(
    await _coreRequest(
      'POST',
      'groups/$groupId/invitations',
      data: {'expires_in': seconds, 'max_uses': maxUses},
      accepted: {201},
    ),
  );

  Future<void> revokeInvitation(String groupId, String invitationId) async {
    await _coreRequest('DELETE', 'groups/$groupId/invitations/$invitationId');
  }

  Future<Map<String, dynamic>> joinGroup(String code) async => _groupData(
    await _coreRequest(
      'POST',
      'invitations/join',
      data: {'code': code},
      accepted: {200, 201},
    ),
  );

  Future<void> leaveGroup(String groupId) async {
    await _coreRequest('DELETE', 'groups/$groupId/members/me');
  }

  Future<List<Map<String, dynamic>>> channels(String id) =>
      _groupList('groups/$id/channels');
  Future<void> createChannel(
    String groupId,
    String name,
    String description,
    String type,
    String minRole,
  ) async {
    await _coreRequest(
      'POST',
      'groups/$groupId/channels',
      data: {
        'name': name,
        'description': description,
        'type': type,
        'min_role': minRole,
      },
      accepted: {201},
    );
  }

  Future<void> updateChannel(
    String groupId,
    String id,
    String name,
    String description,
  ) async {
    await _coreRequest(
      'PATCH',
      'groups/$groupId/channels/$id',
      data: {'name': name, 'description': description},
    );
  }

  Future<void> deleteChannel(String groupId, String id) async {
    await _coreRequest('DELETE', 'groups/$groupId/channels/$id');
  }
}
