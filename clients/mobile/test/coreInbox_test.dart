import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/ViewModels/notifications/notificationsViewModel.dart';
import 'package:mobile/ViewModels/profile/visibleProfileViewModel.dart';
import 'package:mobile/data/groups/groupRepository.dart';

class MemoryStore extends Fake implements GroupRepository {
  final rows = [
    for (final id in ['1', '2']) <String, dynamic>{'id': id, 'read_at': null},
  ];
  String? name;
  @override
  Future<Map<String, dynamic>?> visibleProfile() async =>
      name == null ? null : {'display_name': name};
  @override
  Future<Map<String, dynamic>> saveVisibleName(String value) async {
    name = value;
    return {'display_name': value};
  }

  @override
  Future<Map<String, dynamic>> inbox({
    required bool unread,
    String? before,
  }) async {
    final unreadRows = rows.where((r) => r['read_at'] == null);
    return {
      'data': (unread ? unreadRows : rows)
          .map((r) => Map<String, dynamic>.of(r))
          .toList(),
      'unread_count': unreadRows.length,
      'next_cursor': null,
    };
  }

  @override
  Future<Map<String, dynamic>> readNotification(String id) async {
    final row = rows.singleWhere((r) => r['id'] == id);
    row['read_at'] = 'today';
    return row;
  }

  @override
  Future<void> readAllNotifications() async {
    for (final row in rows) {
      row['read_at'] = 'today';
    }
  }
}

void main() {
  test(
    'lectura individual y colectiva persisten al reabrir la bandeja',
    () async {
      final store = MemoryStore();
      final vm = NotificationsViewModel(store);
      await vm.load(filter: true);
      expect(vm.unreadCount, 2);
      await vm.read('1');
      expect(vm.items.single['id'], '2');
      expect(vm.unreadCount, 1);
      await vm.readAll();
      expect(vm.items, isEmpty);
      vm.dispose();
      final reopened = NotificationsViewModel(store);
      await reopened.load();
      expect(reopened.unreadCount, 0);
      expect(reopened.items.every((r) => r['read_at'] != null), true);
    },
  );
  test('perfil inicialmente ausente y nombre persistido', () async {
    final store = MemoryStore();
    final vm = VisibleProfileViewModel(store);
    await vm.load();
    expect(vm.loaded, true);
    expect(vm.profile, isNull);
    expect(await vm.save('  '), false);
    expect(await vm.save(' Ana '), true);
    await vm.load();
    expect(vm.profile?['display_name'], 'Ana');
  });
}
