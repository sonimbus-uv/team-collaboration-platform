import 'package:flutter/material.dart';
import 'package:mobile/ui/projects/projects.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/groups/groupApiClient.dart';
import 'package:mobile/data/groups/groupRepository.dart';
import 'package:mobile/ViewModels/projects/projectsViewModel.dart';

class Store extends Fake implements GroupRepository {
  final rows = <Map<String, dynamic>>[];
  bool allowed = true;
  @override
  Future<Map<String, dynamic>> group(String id) async => {'role': 'member'};
  @override
  Future<List<Map<String, dynamic>>> roles(String id) async => [
    {
      'role': 'member',
      'permissions': {'manage_projects': allowed},
    },
  ];
  @override
  Future<List<Map<String, dynamic>>> projects(
    String groupId, {
    required bool archived,
  }) async => rows
      .where(
        (p) =>
            p['group_id'] == groupId &&
            p['deleted_at'] == null &&
            (p['archived_at'] != null) == archived,
      )
      .toList();
  @override
  Future<Map<String, dynamic>> project(String id) async =>
      rows.singleWhere((p) => p['id'] == id);
  @override
  Future<Map<String, dynamic>> saveProject(
    String groupId,
    String? id,
    Map<String, Object?> fields,
  ) async {
    if (id != null) rows.removeWhere((p) => p['id'] == id);
    final row = <String, dynamic>{
      'group_id': groupId,
      'id': id ?? 'one',
      ...fields,
    };
    rows.add(row);
    return row;
  }

  @override
  Future<void> finalizeProject(String id, {required bool confirm}) async {
    if (!confirm) throw const OpenProjectTasks(2);
    (await project(id))['archived_at'] = '2026-12-07';
  }

  @override
  Future<List<Map<String, dynamic>>> trashedProjects(String groupId) async =>
      rows
          .where(
            (row) => row['group_id'] == groupId && row['deleted_at'] != null,
          )
          .toList();

  @override
  Future<void> deleteProject(String id) async {
    (await project(id))['deleted_at'] = '2026-12-07';
  }

  @override
  Future<Map<String, dynamic>> restoreProject(String id, String name) async =>
      (await project(id))..addAll({
        'name': name,
        'deleted_at': null,
        'archived_at': null,
        'target_date': null,
      });

  @override
  Future<List<Map<String, dynamic>>> tasks(String projectId) async => [];
  @override
  Future<List<Map<String, dynamic>>> members(String id) async => [];
  @override
  Future<String?> currentAccountId() async => 'account';
}

void main() {
  testWidgets('el formulario guarda y abre el detalle real del proyecto', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ProjectsAndTasksScreen(repository: Store(), groupId: 'group'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear proyecto'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Entrega móvil');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Detalle del proyecto'), findsOneWidget);
    expect(find.text('Entrega móvil'), findsOneWidget);
    await tester.tap(find.text('Finalizar'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Finalizar'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('2 tareas pendientes'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Detalle del proyecto'), findsOneWidget);
  });
  test('dos miembros consultan un proyecto persistido, con permisos y finalización confirmada', () async {
    final store = Store();
    final a = ProjectsViewModel(store, 'group');
    final b = ProjectsViewModel(store, 'group');
    await a.load();
    expect(await a.save('Entrega', '', '2026-02-31'), false);
    expect(await a.save('Entrega', 'Primera', '2099-12-10'), true);
    expect(await a.save('Entrega final', '', '', id: 'one'), true);
    store.allowed = false;
    await b.load();
    expect(b.canManage, false);
    await b.open('one');
    expect(b.selected?['name'], 'Entrega final');
    expect(b.selected?['target_date'], null);
    expect(await b.save('Cambio', '', '', id: 'one'), false);
    expect(await a.finalize('one'), false);
    expect(a.openTasks?.count, 2);
    expect(await a.finalize('one', confirm: true), true);
    await b.load();
    expect(b.projects, isEmpty);
    await b.load(show: ProjectScope.finalized);
    expect(b.projects.single['id'], 'one');
    final other = ProjectsViewModel(store, 'otro');
    await other.load(show: ProjectScope.finalized);
    expect(other.projects, isEmpty);
    expect(await b.delete('one'), false);
    store.allowed = true;
    await a.load(show: ProjectScope.finalized);
    expect(await a.delete('one'), true);
    await a.load(show: ProjectScope.trash);
    expect(a.projects.single['id'], 'one');
    expect(await a.restore('one', 'Entrega restaurada'), true);
    await a.load(show: ProjectScope.active);
    expect(a.projects.single['name'], 'Entrega restaurada');
  });
}
