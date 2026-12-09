import '../../data/groups/groupRepository.dart';
import '../groups/groupOperationViewModel.dart';

class NotificationsViewModel extends GroupOperationViewModel {
  NotificationsViewModel(this.repository);
  final GroupRepository repository;
  List<Map<String, dynamic>> items = [];
  bool unread = false, loaded = false;
  int unreadCount = 0;
  String? cursor;
  Future<void> _page(bool filter, {String? before}) async {
    final page = await repository.inbox(unread: filter, before: before);
    final rows = (page['data'] as List).cast<Map<String, dynamic>>();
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
