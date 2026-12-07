import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/groups/groupRepository.dart';
import 'package:mobile/ViewModels/groups/createGroupViewModel.dart';
import 'package:mobile/ViewModels/groups/invitationPanelViewModel.dart';
import 'package:mobile/ViewModels/groups/joinGroupViewModel.dart';
import 'package:mobile/ViewModels/shell/mainMenuViewModel.dart';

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
  Future<List<Map<String, dynamic>>> groups() async => [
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
  Future<List<Map<String, dynamic>>> invitations(String id) async => [];
  @override
  Future<Map<String, dynamic>> createInvitation(
    String id,
    int seconds,
    int? uses,
  ) async {
    expect(uses, isNull);
    expect(seconds, 86400);
    return {'id': 'invite'};
  }

  @override
  Future<void> revokeInvitation(String id, String invite) async {
    expect(invite, 'invite');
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
  test('active invitations reflect creation and revocation', () async {
    final model = InvitationPanelViewModel(TestGroups(), 'g');
    addTearDown(model.dispose);
    await model.load();
    expect(model.items, isEmpty);
    await model.create(86400, 0);
    expect(model.items!.single['id'], 'invite');
    await model.revoke('invite');
    expect(model.items, isEmpty);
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
