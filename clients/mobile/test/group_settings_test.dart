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
  @override
  Future<List<Map<String, dynamic>>> channels(String id) async => [
    {'id': 'private', 'type': 'text', 'min_role': 'admin'},
    {'id': 'general', 'type': 'text', 'min_role': 'member'},
  ];

  @override
  Future<Map<String, dynamic>> group(String id) async => Map.of(data);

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
  test(
    'admin saves the Files id and a member sees the image on reopening',
    () async {
      final api = GroupApi('admin');
      final files = ImageFiles();
      final editor = GroupSettingsViewModel(api, 'group', files: files);
      await editor.load();
      expect(await editor.chooseImage(), isTrue);
      expect(api.data['image_id'], isNull);
      expect(await editor.save('Original', ''), isTrue);
      expect(api.data['image_id'], 'file-id');
      editor.dispose();
      api.data['role'] = 'member';
      final reader = GroupSettingsViewModel(api, 'group', files: files);
      expect(await reader.load(), isTrue);
      expect(reader.image, same(files.photo));
      expect(await reader.chooseImage(), isFalse);
      reader.dispose();
    },
  );
  testWidgets('a member can read the group and has no management actions', (
    tester,
  ) async {
    await open(tester, GroupApi('member'));
    expect(find.text('Original'), findsOneWidget);
    expect(find.text('Guardar cambios'), findsNothing);
    expect(find.text('Archivar grupo'), findsNothing);
    expect(find.text('Eliminar grupo'), findsNothing);
  });

  testWidgets(
    'admin edits, archives and confirms deletion with the saved name',
    (tester) async {
      final api = GroupApi('admin');
      await open(tester, api);
      await tester.enterText(find.byType(TextField).first, 'Nuevo');
      await tester.ensureVisible(find.text('Guardar cambios'));
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      expect(api.data['name'], 'Nuevo');
      await tester.ensureVisible(find.text('Archivar grupo'));
      await tester.tap(find.text('Archivar grupo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archivar'));
      await tester.pumpAndSettle();
      expect(find.text('Grupo archivado · Solo lectura'), findsOneWidget);
      expect(find.text('Guardar cambios'), findsNothing);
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
