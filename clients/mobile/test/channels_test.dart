import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/data/groups/groupApiClient.dart';
import 'package:mobile/data/groups/groupRepository.dart';
import 'package:mobile/ViewModels/groups/channelsViewModel.dart';
import 'package:mobile/ui/groups/channels-panel.dart';

class _Session extends Fake implements AuthSession {
  @override
  String get accessToken => 'access';
}

class _Auth extends Fake implements AuthRepository {
  @override
  Future<AuthSession?> restoreSession() async => _Session();
}

class _Core {
  bool archived = false;
  bool manage = true;
  final requests = <http.Request>[];
  final rows = <Map<String, dynamic>>[];
  late final repository = GroupRepository(
    _Auth(),
    GroupApiClient(MockClient(handle), Uri.parse('https://localhost')),
  );
  Future<http.Response> handle(http.Request request) async {
    expect(request.headers['Authorization'], 'Bearer access');
    requests.add(request);
    Object? data;
    var status = 200;
    final path = request.url.path;
    if (path == '/api/v1/groups/g') {
      data = {'role': 'moderator', 'archived_at': archived ? 'today' : null};
    } else if (path.endsWith('/roles')) {
      data = [
        {
          'role': 'moderator',
          'permissions': {'manage_channels': manage},
        },
      ];
    } else {
      switch (request.method) {
        case 'GET':
          data = rows;
        case 'POST':
          final fields = jsonDecode(request.body) as Map<String, dynamic>;
          if (rows.any((r) => r['name'] == fields['name'])) {
            return http.Response(
              '{"type":"/problems/conflict"}',
              409,
              headers: {'content-type': 'application/problem+json'},
            );
          }
          data = {'id': 'c', ...fields};
          rows.add(data as Map<String, dynamic>);
          status = 201;
        case 'PATCH':
          expect(path, '/api/v1/groups/g/channels/c');
          final fields = jsonDecode(request.body) as Map<String, dynamic>;
          expect(fields.keys, unorderedEquals(['name', 'description']));
          rows.single.addAll(fields);
          data = rows.single;
        case 'DELETE':
          expect(path, '/api/v1/groups/g/channels/c');
          rows.clear();
          return http.Response('', 204);
        default:
          fail('Unexpected request');
      }
    }
    return http.Response(jsonEncode({'data': data}), status);
  }
}

void main() {
  test(
    'channel operations keep creation fields immutable and handle conflict',
    () async {
      final core = _Core();
      final vm = ChannelsViewModel(core.repository, 'g');
      addTearDown(vm.dispose);
      await vm.load();
      Future<bool> save(String name, {String? id}) =>
          vm.save(id: id, name: name, description: 'Equipo', type: 'voice');
      expect(await save('Nombre / inválido'), false);
      expect(core.requests.where((r) => r.method == 'POST'), isEmpty);
      expect(await save('Sala de voz'), true);
      expect(core.rows.single['type'], 'voice');
      expect(core.rows.single['min_role'], 'member');
      expect(await save('Sala de voz'), false);
      expect(vm.error, contains('Ya existe'));
      expect(await save('audio', id: 'c'), true);
      await vm.load();
      expect(vm.channels.single['name'], 'audio');
      expect(await vm.delete('c'), true);
      expect(vm.channels, isEmpty);
    },
  );
  for (final type in ['text', 'voice']) {
    testWidgets(
      'el botón fija el tipo $type y el canal queda abierto a miembros',
      (tester) async {
        final core = _Core();
        final model = ChannelsViewModel(core.repository, 'g');
        addTearDown(model.dispose);
        await model.load();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showChannelEditor(
                    context,
                    model: model,
                    initialType: type,
                  ),
                  child: const Text('Abrir'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Abrir'));
        await tester.pumpAndSettle();
        expect(find.byType(TextFormField), findsNWidgets(2));
        expect(find.text('Tipo de canal'), findsNothing);
        expect(find.text('Rol mínimo'), findsNothing);
        await tester.enterText(
          find.byType(TextFormField).first,
          'Sala del grupo',
        );
        await tester.tap(find.text('Crear'));
        await tester.pumpAndSettle();
        expect(core.rows.single['type'], type);
        expect(core.rows.single['min_role'], 'member');
        expect(core.rows.single['description'], '');
      },
    );
  }
  for (final archived in [true, false]) {
    testWidgets(
      archived
          ? 'archived group is read-only'
          : 'member without permission can browse',
      (tester) async {
        final core = _Core()
          ..manage = archived
          ..archived = archived;
        core.rows.add({
          'id': 'c',
          'type': 'text',
          'name': 'general',
          'min_role': 'member',
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ChannelsPanel(repository: core.repository, groupId: 'g'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('general'), findsOneWidget);
        expect(find.text('Crear canal'), findsNothing);
        expect(find.byTooltip('Opciones del canal'), findsNothing);
      },
    );
  }
}
