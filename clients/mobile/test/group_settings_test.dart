import 'dart:typed_data';

import 'package:mobile/data/files/channel_files_api.dart';
import 'package:mobile/ViewModels/groups/groupSettingsViewModel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/groups/groupRepository.dart';
import 'package:mobile/ui/groups/group-settings.dart';
import 'package:mobile/ui/theme/app-theme.dart';

class GroupApi extends Fake implements GroupRepository {
  GroupApi(String role) : data = {'name': 'Original', 'role': role};
  final Map<String, dynamic> data;
  String? deleted;
  bool lastAdministrator = false;
  int departures = 0;
  @override
  Future<bool> isLastGroupAdministrator(String id) async => lastAdministrator;
  @override
  Future<void> leaveGroup(String id) async {
    departures++;
  }

  @override
  Future<List<Map<String, dynamic>>> channels(String id) async => [
    {'id': 'private', 'type': 'text', 'min_role': 'admin'},
    {'id': 'general', 'type': 'text', 'min_role': 'member'},
  ];

  @override
  Future<Map<String, dynamic>> group(String id) async => Map.of(data);

  @override
  Future<List<Map<String, dynamic>>> members(String id) async => [];

  @override
  Future<List<Map<String, dynamic>>> bans(String id) async => [];

  @override
  Future<List<Map<String, dynamic>>> roles(String id) async => [
    for (final role in ['member', 'moderator', 'admin'])
      {
        'role': role,
        'permissions': {
          'manage_group': role == 'admin',
          'manage_roles': role == 'admin',
          'moderate': role != 'member',
        },
      },
  ];

  @override
  Future<Map<String, dynamic>> updateGroup(
    String id,
    String name,
    String description, {
    String? imageId,
  }) async {
    data.addAll({
      'name': name,
      'description': description,
      if (imageId != null) 'image_id': imageId,
    });
    return Map.of(data);
  }

  @override
  Future<Map<String, dynamic>> archiveGroup(String id) async {
    data['archived_at'] = '2026-01-01';
    return Map.of(data);
  }

  @override
  Future<void> deleteGroup(String id, String confirmedName) async {
    deleted = confirmedName;
  }
}

Future<void> open(WidgetTester tester, GroupApi api) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) =>
                  GroupSettingsScreen(repository: api, groupId: 'group-id'),
            ),
          ),
          child: const Text('Abrir'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
}

class ImageFiles extends Fake implements ChannelFilesApi {
  final photo = SelectedFile('group.png', Uint8List.fromList([1]));
  @override
  Future<SelectedFile?> pick() async => photo;
  @override
  Future<String> upload(String channelId, SelectedFile file) async {
    expect(channelId, 'general');
    expect(file, same(photo));
    return 'file-id';
  }

  @override
  Future<SelectedFile> download(String id) async {
    expect(id, 'file-id');
    return photo;
  }
}

void main() {
  testWidgets('el último administrador recibe la advertencia antes de salir', (
    tester,
  ) async {
    final api = GroupApi('admin')..lastAdministrator = true;
    await open(tester, api);
    await tester.tap(find.text('Abandonar grupo'));
    await tester.pumpAndSettle();
    expect(find.text('Designa a otro administrador'), findsOneWidget);
    expect(find.text('Abandonar'), findsNothing);
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(api.departures, 0);
    api.lastAdministrator = false;
    await tester.tap(find.text('Abandonar grupo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abandonar'));
    await tester.pumpAndSettle();
    expect(api.departures, 1);
  });
  test(
    'editing general fields preserves the image visible to moderators',
    () async {
      final api = GroupApi('admin')..data['image_id'] = 'file-id';
      final files = ImageFiles();
      final editor = GroupSettingsViewModel(api, 'group', files: files);
      await editor.load();
      expect(editor.image, same(files.photo));
      expect(await editor.save('Original', ''), isTrue);
      expect(api.data['image_id'], 'file-id');
      editor.dispose();
      api.data['role'] = 'moderator';
      final reader = GroupSettingsViewModel(api, 'group', files: files);
      expect(await reader.load(), isTrue);
      expect(reader.image, same(files.photo));
      expect(reader.editable, isFalse);
      reader.dispose();
    },
  );
  testWidgets('a member cannot open group settings directly', (tester) async {
    await open(tester, GroupApi('member'));
    expect(
      find.text('Tu rol no tiene acceso a la configuración del grupo.'),
      findsOneWidget,
    );
    expect(find.text('Original'), findsNothing);
    expect(find.text('Actualizar datos'), findsNothing);
    expect(find.text('Archivar grupo'), findsNothing);
    expect(find.text('Eliminar grupo'), findsNothing);
  });

  testWidgets('a moderator can open moderation without editing general data', (
    tester,
  ) async {
    await open(tester, GroupApi('moderator'));
    expect(find.text('Actualizar datos'), findsNothing);
    await tester.tap(find.text('Moderación'));
    await tester.pumpAndSettle();
    expect(find.text('Personas bloqueadas'), findsOneWidget);
  });

  testWidgets(
    'admin enables editing explicitly and confirms deletion with the saved name',
    (tester) async {
      final api = GroupApi('admin');
      await open(tester, api);
      expect(find.text('Invitaciones'), findsNothing);
      expect(find.text('Canales'), findsNothing);
      expect(find.text('Miembros'), findsOneWidget);
      expect(find.text('Volver al grupo'), findsNothing);
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text('Elegir imagen'), findsNothing);
      expect(find.text('Archivar grupo'), findsNothing);
      expect(find.text('Actualizar datos'), findsNothing);
      expect(find.text('Descartar'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).readOnly,
        isTrue,
      );
      await tester.tap(find.text('Editar datos'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Borrador');
      await tester.ensureVisible(find.text('Descartar'));
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();
      expect(find.text('Original'), findsOneWidget);
      await tester.ensureVisible(find.text('Editar datos'));
      await tester.tap(find.text('Editar datos'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Nuevo');
      await tester.enterText(find.byType(TextField).at(1), 'Descripción nueva');
      await tester.ensureVisible(find.text('Actualizar datos'));
      await tester.tap(find.text('Actualizar datos'));
      await tester.pumpAndSettle();
      expect(api.data['name'], 'Nuevo');
      expect(api.data['description'], 'Descripción nueva');
      expect(find.text('Actualizar datos'), findsNothing);
      expect(find.text('Descartar'), findsNothing);
      await tester.ensureVisible(find.text('Eliminar grupo'));
      await tester.tap(find.text('Eliminar grupo'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Eliminar'))
            .onPressed,
        isNull,
      );
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Nuevo',
      );
      await tester.pump();
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(api.deleted, 'Nuevo');
      expect(find.text('Abrir'), findsOneWidget);
    },
  );
}
