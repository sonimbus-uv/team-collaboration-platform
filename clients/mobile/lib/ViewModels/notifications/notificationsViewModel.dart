import 'dart:async';

import '../../data/core/userChannelRepository.dart';
import '../../data/groups/groupRepository.dart';
import '../groups/groupOperationViewModel.dart';

class NotificationsViewModel extends GroupOperationViewModel {
  NotificationsViewModel(this.repository, {Stream<UserChannelEvent>? events}) {
    _subscription = events?.listen(_onEvent);
  }

  StreamSubscription<UserChannelEvent>? _subscription;
  bool _refreshPending = false;

  void _onEvent(UserChannelEvent event) {
    if (event.name != 'notification.created' ||
        event.payload['version'] != 1 ||
        event.payload['payload'] is! Map)
      return;
    // Core supplies the global unread count, including rows outside this page.
    if (!_refreshPending) {
      _refreshPending = true;
      scheduleMicrotask(_refreshIfIdle);
    }
  }

  void _refreshIfIdle() {
    if (busy || !_refreshPending) return;
    _refreshPending = false;
    unawaited(
      run(
        () => _page(unread, preserveOlder: true),
        'No se pudo actualizar la bandeja.',
      ),
    );
  }

  @override
  Future<bool> run(Future<void> Function() action, String fallback) async {
    final ok = await super.run(action, fallback);
    _refreshIfIdle();
    return ok;
  }

  @override
  void dispose() {
    _refreshPending = false;
    _subscription?.cancel();
    super.dispose();
  }

  final GroupRepository repository;
  List<Map<String, dynamic>> items = [];
  bool unread = false, loaded = false;
  int unreadCount = 0;
  String? cursor;
  Future<void> _page(
    bool filter, {
    String? before,
    bool preserveOlder = false,
  }) async {
    final page = await repository.inbox(unread: filter, before: before);
    final rows = (page['data'] as List).cast<Map<String, dynamic>>();
    // Retain older pages only when the refreshed head overlaps the loaded list.
    if (preserveOlder && rows.isNotEmpty && page['next_cursor'] != null) {
      final overlap = items.indexWhere((row) => row['id'] == rows.last['id']);
      if (overlap >= 0) {
        final ids = rows.map((row) => row['id']).toSet();
        items = [
          ...rows,
          ...items.skip(overlap + 1).where((row) => !ids.contains(row['id'])),
        ];
        unreadCount = page['unread_count'] as int;
        return;
      }
    }
    items = before == null
        ? rows
        : [
            ...items,
            ...rows.where((r) => !items.any((n) => n['id'] == r['id'])),
          ];
    cursor = page['next_cursor'] as String?;
    unreadCount = page['unread_count'] as int;
    unread = filter;
    loaded = true;
  }

  Future<bool> load({bool? filter}) => run(
    () => _page(filter ?? unread),
    'No se pudieron cargar las notificaciones.',
  );
  Future<bool> more() => run(() async {
    if (cursor != null) await _page(unread, before: cursor);
  }, 'No se pudo cargar la página siguiente.');
  Future<bool> read(String id) => run(() async {
    final saved = await repository.readNotification(id);
    final wasUnread = items.any((r) => r['id'] == id && r['read_at'] == null);
    items = [
      for (final row in items)
        if (row['id'] != id) row else if (!unread) saved,
    ];
    if (wasUnread && unreadCount > 0) unreadCount--;
  }, 'No se pudo marcar la notificación como leída.');
  Future<bool> readAll() => run(() async {
    await repository.readAllNotifications();
    await _page(unread);
  }, 'No se pudo actualizar la bandeja. Vuelve a cargarla.');
}
