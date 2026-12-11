import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/ViewModels/shell/mainMenuViewModel.dart';
import 'package:mobile/ViewModels/projects/tasksViewModel.dart';
import 'package:mobile/ViewModels/groups/groupSettingsViewModel.dart';
import 'package:mobile/data/core/userChannelRepository.dart';

import 'projectTasks_test.dart' show TaskStore;

class Store extends TaskStore {
  String? role = 'admin';
  String name = 'Grupo';
  @override
  Future<TaskRow> group(String id) async {
    if (role == null) throw StateError('access denied');
    return {'id': id, 'name': name, 'role': role};
  }

  @override
  Future<List<TaskRow>> groups() async => [if (role != null) await group('g')];
  @override
  Future<List<TaskRow>> channels(String id) async => [];

  @override
  Future<List<TaskRow>> roles(String id) async => [
    {
      'role': 'admin',
      'permissions': {
        'manage_group': true,
        'manage_roles': true,
        'moderate': true,
      },
    },
  ];
}

void main() {
  late Store store;
  late StreamController<UserChannelEvent> events;
  setUp(() {
    store = Store();
    events = StreamController.broadcast(sync: true);
  });
  tearDown(() => events.close());
  Future<void> emit(String name, Map<String, dynamic> payload) async {
    events.add((
      accountId: 'A',
      name: name,
      payload: {'type': name, 'version': 1, 'payload': payload},
    ));
    await Future<void>.delayed(Duration.zero);
  }

  test(
    'group rename, role downgrade and expulsion refresh the shell and settings',
    () async {
      final shell = MainMenuViewModel(store, events: events.stream);
      final settings = GroupSettingsViewModel(
        store,
        'g',
        events: events.stream,
      );
      addTearDown(shell.dispose);
      addTearDown(settings.dispose);
      await shell.load();
      await settings.load();
      expect(shell.canViewReports, isTrue);
      store.name = 'Nuevo';
      await emit('group.updated', {'id': 'g'});
      expect(settings.group?['name'], 'Nuevo');
      store.role = 'member';
      await emit('member.role.changed', {'group_id': 'g'});
      expect(shell.canViewReports, isFalse);
      expect(shell.canOpenSettings, isFalse);
      expect(settings.canOpen, isFalse);
      expect(settings.editable, isFalse);
      store.role = null;
      await emit('moderation.applied', {'group_id': 'g', 'action': 'ban'});
      expect(shell.groupId, isNull);
      expect(settings.group, isNull);
    },
  );
  test('task events update the selected detail only in its project', () async {
    final vm = TasksViewModel(store, 'g', 'p', events: events.stream);
    addTearDown(vm.dispose);
    await vm.load();
    await store.createTask('p', {'title': 'Nueva'});
    await emit('task.created', {'group_id': 'g', 'project_id': 'p'});
    expect(vm.rows.single['title'], 'Nueva');
    await vm.open('t');
    await store.editTask('t', {'version': 1, 'title': 'Actualizada'});
    await emit('task.updated', {'group_id': 'g', 'project_id': 'otro'});
    expect(vm.selected?['title'], 'Nueva');
    await emit('task.updated', {'group_id': 'g', 'project_id': 'p'});
    expect(vm.selected?['title'], 'Actualizada');
    await store.deleteTask('t');
    await emit('task.deleted', {'group_id': 'g', 'project_id': 'p'});
    expect(vm.selected, isNull);
    expect(vm.rows, isEmpty);
  });
}
