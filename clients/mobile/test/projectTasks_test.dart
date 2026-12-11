import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/groups/groupApiClient.dart';
import 'package:mobile/data/groups/groupRepository.dart';
import 'package:mobile/ui/projects/projectTasks.dart';
import 'package:mobile/ViewModels/projects/tasksViewModel.dart';

class TaskStore extends Fake implements GroupRepository {
  TaskRow? row;
  String currentRole = 'admin';
  bool finalized = false;
  @override
  Future<String?> currentAccountId() async => 'A';
  @override
  Future<TaskRow> group(String id) async => {'role': currentRole};
  @override
  Future<TaskRow> project(String id) async => {
    'id': id,
    'archived_at': finalized ? '2026-12-11' : null,
  };
  @override
  Future<List<TaskRow>> roles(String id) async => [
    {
      'role': 'admin',
      'permissions': {'manage_projects': true},
    },
  ];
  @override
  Future<List<TaskRow>> members(String id) async => [
    {'user_id': 'B', 'display_name': 'Cuenta B'},
  ];
  @override
  Future<List<TaskRow>> tasks(String id) async => [if (row != null) row!];
  @override
  Future<TaskRow> task(String id) async => row!;
  @override
  Future<TaskRow> createTask(String id, Map<String, Object?> fields) async =>
      row = {
        'id': 't',
        'project_id': id,
        'version': 1,
        'status': 'pending',
        'created_by': 'A',
        ...fields,
      };
  @override
  Future<TaskRow> editTask(String id, Map<String, Object?> fields) async {
    if (fields['version'] != row!['version'])
      throw const GroupFailure('Otra cuenta modificó la tarea.');
    return row = {...row!, ...fields, 'version': (row!['version'] as int) + 1};
  }

  @override
  Future<TaskRow> assignTask(String id, int version, String? assignee) =>
      editTask(id, {'version': version, 'assignee_id': assignee});
  @override
  Future<TaskRow> setTaskStatus(String id, int version, String status) =>
      editTask(id, {'version': version, 'status': status});
  @override
  Future<void> deleteTask(String id) async {
    row = null;
  }
}

void main() {
  test('solo el responsable o admin edita, y un proyecto finalizado queda en lectura', () async {
    final store = TaskStore()..currentRole = 'member';
    final model = TasksViewModel(store, 'g', 'p');
    addTearDown(model.dispose);
    await model.load();
    expect(await model.save(null, 'Nueva tarea', '', ''), isTrue);
    expect(
      await model.save(
        model.selected,
        'No se puede editar sin asignación',
        '',
        '',
      ),
      isFalse,
    );
    store.row!['assignee_id'] = 'A';
    await model.open('t');
    expect(model.canChangeStatus, isTrue);
    expect(model.canAssign, isFalse);
    expect(model.canDelete, isFalse);
    expect(await model.status(model.selected!, 'in_progress'), isTrue);
    store.finalized = true;
    await model.load();
    expect(model.canChangeStatus, isFalse);
    expect(await model.status(model.selected!, 'done'), isFalse);
  });
  testWidgets(
    'Crear tarea abre un formulario y guarda en el proyecto abierto',
    (tester) async {
      final store = TaskStore();
      await tester.pumpWidget(
        MaterialApp(
          home: ProjectTasks(
            repository: store,
            groupId: 'g',
            projectId: 'p',
            name: 'Entrega',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Crear tarea'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField).first,
        'Validar entrega',
      );
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Detalle de la tarea'), findsOneWidget);
      expect(store.row!['project_id'], 'p');
      expect(store.row!['title'], 'Validar entrega');
    },
  );
  test(
    'una edición obsoleta preserva el estado remoto hasta recargar',
    () async {
      final store = TaskStore();
      final vm = TasksViewModel(store, 'g', 'p');
      await vm.load();
      await vm.save(null, 'Entrega', '', '');
      await vm.assign(vm.selected!, 'B');
      final previous = vm.selected!;
      await store.setTaskStatus('t', previous['version'], 'in_progress');
      expect(await vm.save(previous, 'Anterior', '', ''), false);
      expect(store.row!['title'], 'Entrega');
      await vm.open('t');
      expect(vm.selected!['status'], 'in_progress');
      expect(await vm.status(vm.selected!, 'done'), true);
      expect(await vm.remove(vm.selected!), true);
      expect(vm.rows, isEmpty);
      vm.dispose();
    },
  );
}
