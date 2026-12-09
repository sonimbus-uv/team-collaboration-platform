import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/groups/groupRepository.dart';
import 'package:mobile/ui/groups/group-access-panel.dart';

class AccessApi extends Fake implements GroupRepository {
  AccessApi(this.role, {this.archived = false});
  final String role;
  final bool archived;
  final actions = <String>[];
  @override
  Future<Map<String, dynamic>> group(String id) async => {
    'role': role,
    'archived_at': archived ? 'date' : null,
  };
  @override
  Future<List<Map<String, dynamic>>> roles(String id) async => [
    for (final r in ['member', 'moderator', 'admin'])
      {
        'role': r,
        'permissions': {
          'manage_roles': r == 'admin',
          'moderate': r != 'member',
        },
      },
  ];
  @override
  Future<List<Map<String, dynamic>>> members(String id) async => [
    for (final r in ['admin', 'moderator', 'member'])
      {'role': r, 'user_id': r, 'display_name': 'User $r'},
  ];
  @override
  Future<List<Map<String, dynamic>>> bans(String id) async => [];
  @override
  Future<void> moderateMember(
    String id,
    String userId, {
    required bool ban,
    required String reason,
  }) async {
    actions.add('$userId:$ban:$reason');
  }
}

void main() {
  Future<void> open(
    WidgetTester t,
    AccessApi api, {
    bool moderation = true,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GroupAccessPanel(
            repository: api,
            groupId: 'g',
            moderation: moderation,
            onChanged: () async {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('member sees the roster and cannot change roles', (t) async {
    await open(t, AccessApi('member'), moderation: false);
    expect(find.text('User admin'), findsOneWidget);
    expect(find.byTooltip('Cambiar rol'), findsNothing);
  });
  testWidgets('moderator can only target lower roles and must confirm a ban', (
    t,
  ) async {
    final api = AccessApi('moderator');
    await open(t, api);
    expect(find.byTooltip('Moderar integrante'), findsOneWidget);
    await t.tap(find.byTooltip('Moderar integrante'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bloquear'));
    await t.pumpAndSettle();
    expect(api.actions, isEmpty);
    await t.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Prueba',
    );
    await t.tap(find.text('Confirmar'));
    await t.pumpAndSettle();
    expect(api.actions, ['member:true:Prueba']);
  });
  testWidgets('archived group keeps moderation read-only', (t) async {
    await open(t, AccessApi('admin', archived: true));
    expect(find.byTooltip('Moderar integrante'), findsNothing);
    expect(find.text('Personas bloqueadas'), findsOneWidget);
  });
  testWidgets('role without moderation permission sees an explanation', (
    t,
  ) async {
    await open(t, AccessApi('member'));
    expect(find.text('Tu rol no tiene permiso para moderar.'), findsOneWidget);
    expect(find.text('Personas bloqueadas'), findsNothing);
  });
}
