import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/groups/groupRepository.dart';
import 'package:mobile/ViewModels/groups/createGroupViewModel.dart';
import 'package:mobile/ViewModels/groups/invitationPanelViewModel.dart';
import 'package:mobile/ViewModels/groups/joinGroupViewModel.dart';
import 'package:mobile/ViewModels/shell/mainMenuViewModel.dart';
import 'package:mobile/ui/groups/invitation-panel.dart';

class TestGroups extends Fake implements GroupRepository {
  final creation = Completer<Map<String, dynamic>>();
  final slowChannels = Completer<List<Map<String, dynamic>>>();
  int creates = 0;
  String? code;
  @override
  Future<Map<String, dynamic>> createGroup(String name, String description) {
    expect(name, 'Equipo');
    expect(description, 'Descripción');
    creates++;
    return creation.future;
  }

  @override
  Future<List<Map<String, dynamic>>> groups() async => memberships;
  List<Map<String, dynamic>> memberships = [
    {'id': 'a'},
    {'id': 'b'},
  ];
  @override
  Future<List<Map<String, dynamic>>> channels(String id) async => id == 'a'
      ? slowChannels.future
      : [
          {'id': 'canal-b'},
        ];
  @override
  Future<Map<String, dynamic>> joinGroup(String value) async {
    code = value;
    return {'id': 'b'};
  }

  @override
  Future<Map<String, dynamic>> createInvitation(
    String id, {
    int? seconds,
    int? maxUses,
    bool neverExpires = false,
  }) async {
    expect(maxUses, isNull);
    expect(seconds, isNull);
    expect(neverExpires, isTrue);
    return {
      'id': 'invite',
      'code': 'abc',
      'expires_at': null,
      'max_uses': null,
    };
  }
}

void main() {
  test(
    'creation validates, trims and suppresses a second submission',
    () async {
      final repo = TestGroups();
      final model = CreateGroupViewModel(repo);
      addTearDown(model.dispose);
      expect(await model.submit(' ', ' '), isNull);
      expect(model.error, isNotNull);
      final result = model.submit(' Equipo ', ' Descripción ');
      expect(model.busy, isTrue);
      expect(await model.submit('Equipo', 'Descripción'), isNull);
      repo.creation.complete({'id': 'g'});
      expect((await result)?['id'], 'g');
      expect(repo.creates, 1);
      expect(model.error, isNull);
      expect(model.busy, isFalse);
    },
  );
  test('joining trims a code without changing its case', () async {
    final repo = TestGroups();
    final model = JoinGroupViewModel(repo);
    addTearDown(model.dispose);
    expect(await model.submit(' '), isNull);
    expect(repo.code, isNull);
    expect(await model.submit(' aBc '), 'b');
    expect(repo.code, 'aBc');
  });
  test('a stale channel response cannot replace the selected group', () async {
    final repo = TestGroups();
    final model = MainMenuViewModel(repo);
    addTearDown(model.dispose);
    await model.load(preferredId: 'b');
    final stale = model.select('a');
    await model.select('b');
    repo.slowChannels.complete([
      {'id': 'old'},
    ]);
    await stale;
    expect(model.groupId, 'b');
    expect(model.channels.single['id'], 'canal-b');
  });
  test('reports follow the active group and its current membership', () async {
    final repo = TestGroups()
      ..memberships = [
        {'id': 'a', 'role': 'member'},
        {'id': 'b', 'role': 'admin'},
      ];
    repo.slowChannels.complete([]);
    final model = MainMenuViewModel(repo);
    addTearDown(model.dispose);
    expect(model.canViewReports, isFalse);
    await model.load(preferredId: 'b');
    expect(await model.refreshReportAccess('b'), isTrue);
    await model.select('a');
    expect(model.canViewReports, isFalse);
    expect(await model.refreshReportAccess('b'), isFalse);
    await model.select('b');
    repo.memberships = [
      {'id': 'b', 'role': 'member'},
    ];
    expect(await model.refreshReportAccess('b'), isFalse);
    expect(model.canViewReports, isFalse);
  });
  test('the invitation model exposes the permanent code', () async {
    final model = InvitationPanelViewModel(TestGroups(), 'g');
    addTearDown(model.dispose);
    await model.create();
    expect(model.generatedCode, 'abc');
  });
  testWidgets('mantener presionado el código lo copia sin abrir una lista', (
    tester,
  ) async {
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: InviteCodeDialog(repository: TestGroups(), groupId: 'g'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Códigos activos'), findsNothing);
    expect(find.text('Copiar código'), findsNothing);
    await tester.tap(find.text('abc'));
    expect(copied, isNull);
    await tester.longPress(find.text('abc'));
    await tester.pumpAndSettle();
    expect(copied, 'abc');
    expect(find.text('Código copiado.'), findsOneWidget);
  });
  test('an operation completing after disposal does not notify', () async {
    final repo = TestGroups();
    final model = CreateGroupViewModel(repo);
    int notifications = 0;
    model.addListener(() => notifications++);
    final pending = model.submit('Equipo', 'Descripción');
    model.dispose();
    repo.creation.complete({'id': 'g'});
    await pending;
    expect(notifications, 1);
  });
}
