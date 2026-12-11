import '../../utilities/app_errors.dart';

import 'dart:async';

import '../../data/core/userChannelRepository.dart';

import 'package:flutter/foundation.dart';

import '../../data/groups/groupApiClient.dart';

abstract class GroupOperationViewModel extends ChangeNotifier {
  bool busy = false;
  String? error;
  bool _disposed = false;

  StreamSubscription<UserChannelEvent>? _events;
  Future<void> Function()? _pendingRefresh;

  @protected
  void watchGroup(
    Stream<UserChannelEvent>? events,
    Future<void> Function() refresh, {
    String? groupId,
    String? projectId,
    bool includeGroupTasks = false,
  }) {
    _events = events?.listen((event) {
      final data = event.payload['payload'];
      if (event.payload['version'] != 1 || data is! Map) return;
      const groups = {
        'group.updated',
        'group.deleted',
        'group.archived',
        'member.role.changed',
        'member.left',
        'moderation.applied',
      };
      const tasks = {'task.created', 'task.updated', 'task.deleted'};
      if (!groups.contains(event.name) &&
          !(tasks.contains(event.name) &&
              (includeGroupTasks ||
                  (projectId != null && data['project_id'] == projectId)))) {
        return;
      }
      final id = data['group_id'] ?? data['id'];
      if (id is! String || (groupId != null && groupId != id)) return;
      _pendingRefresh = refresh;
      scheduleMicrotask(_drainRefresh);
    });
  }

  void _drainRefresh() {
    if (_disposed || busy) return;
    final refresh = _pendingRefresh;
    _pendingRefresh = null;
    if (refresh != null) unawaited(refresh());
  }

  void changed() {
    if (!_disposed) notifyListeners();
  }

  @protected
  Future<bool> run(Future<void> Function() action, String fallback) async {
    if (busy || _disposed) return false;
    busy = true;
    error = null;
    changed();
    try {
      await action();
      return true;
    } on GroupFailure catch (failure) {
      error = failure.message;
      return false;
    } catch (failure, stack) {
      error = AppErrors.message('groups.operation', failure, stack, fallback);
      return false;
    } finally {
      busy = false;
      changed();
      if (_pendingRefresh != null) scheduleMicrotask(_drainRefresh);
    }
  }

  void clearError() {
    error = null;
    changed();
  }

  @override
  void dispose() {
    _disposed = true;
    _pendingRefresh = null;
    _events?.cancel();
    super.dispose();
  }
}
