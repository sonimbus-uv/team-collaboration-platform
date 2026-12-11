import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/data/files/channel_files_api.dart';
import 'package:mobile/data/groups/groupApiClient.dart';
import 'package:mobile/data/groups/groupRepository.dart';
import 'package:mobile/data/reports/reportsRepository.dart';
import 'package:mobile/ui/profile/profile.dart';
import 'package:mobile/ui/shell/main-menu.dart';
import 'package:mobile/ui/shell/workspace_widgets.dart';
import 'package:mobile/ui/theme/app-theme.dart';
import 'package:mobile/ui/theme/theme-controller.dart';
import 'package:mobile/ui/theme/theme-scope.dart';

class _Auth extends Fake implements AuthRepository {
  AuthProfile savedProfile = (displayName: 'Ana', avatarId: 'wave');
  ContactEmail contact = (
    email: 'ana@example.test',
    verified: true,
    pending: null,
  );

  @override
  Future<AuthProfile> profile() async => savedProfile;

  @override
  Future<AuthProfile> updateProfile(String name, String? avatar) async =>
      savedProfile = (displayName: name, avatarId: avatar);

  @override
  Future<ContactEmail> contactEmail() async => contact;

  @override
  Future<String?> requestContactCode(String email) async =>
      'verification-attempt';

  @override
  Future<void> verifyContact(String id, String code) async {
    contact = (email: contact.pending, verified: true, pending: null);
  }
}

class _Reports extends Fake implements ReportsRepository {}

class _Files extends Fake implements ChannelFilesApi {
  @override
  Future<ChatChannel> open(
    String channelId,
    void Function(Map<String, dynamic>) onMessage,
  ) async => throw const FilesFailure('Chat de prueba sin conexión.');

  @override
  Future<({List<Map<String, dynamic>> items, String? next})> shared(
    String groupId,
    Map<String, String> filters,
  ) async => (
    items: [
      {
        'file_id': 'doc',
        'filename': 'Acta.txt',
        'media_type': 'text/plain',
        'channel_id': 'text',
        'size_bytes': 120,
      },
    ],
    next: null,
  );
}

class _Groups extends Fake implements GroupRepository {
  bool manageChannels = false;
  bool unavailable = false;
  final memberships = {'g': 'Equipo A'};
  int channelDeletes = 0;
  final channelRows = <Map<String, dynamic>>[
    {'id': 'text', 'type': 'text', 'name': 'general', 'description': 'Avisos'},
  ];
  Map<String, dynamic> row = {
    'id': 't',
    'project_id': 'p',
    'title': 'Preparar entrega',
    'assignee_id': 'ana',
    'status': 'pending',
    'version': 1,
  };

  @override
  Future<List<Map<String, dynamic>>> groups() async {
    if (unavailable)
      throw const GroupFailure('No se pudieron consultar los grupos.');
    return [for (final id in memberships.keys) await group(id)];
  }

  @override
  Future<Map<String, dynamic>> group(String id) async => {
    'id': id,
    'name': memberships[id],
    'role': manageChannels ? 'admin' : 'member',
  };
  @override
  Future<Map<String, dynamic>> createGroup(
    String name,
    String description,
  ) async {
    memberships['new'] = name;
    return group('new');
  }

  @override
  Future<Map<String, dynamic>> joinGroup(String code) async {
    expect(code, 'MiCodigo_123');
    memberships['joined'] = 'Equipo de la invitación';
    return group('joined');
  }

  @override
  Future<List<Map<String, dynamic>>> roles(String id) async => [
    {
      'role': manageChannels ? 'admin' : 'member',
      'permissions': {'manage_channels': manageChannels},
    },
  ];
  @override
  Future<List<Map<String, dynamic>>> channels(String id) async => channelRows;
  @override
  Future<void> updateChannel(
    String groupId,
    String id,
    String name,
    String description,
  ) async {
    expect(id, 'text');
    channelRows.single.addAll({'name': name, 'description': description});
  }

  @override
  Future<void> deleteChannel(String groupId, String id) async {
    channelDeletes++;
    channelRows.removeWhere((channel) => channel['id'] == id);
  }

  @override
  Future<Map<String, String>> memberAvatars(String id) async => {};
  @override
  Future<List<Map<String, dynamic>>> projects(
    String id, {
    required bool archived,
  }) async => [await project('p')];
  @override
  Future<Map<String, dynamic>> project(String id) async => {
    'id': id,
    'name': 'Entrega',
  };
  @override
  Future<List<Map<String, dynamic>>> members(String id) async => [
    {'user_id': 'ana', 'display_name': 'Ana'},
  ];
  @override
  Future<String?> currentAccountId() async => 'ana';
  @override
  Future<List<Map<String, dynamic>>> tasks(String projectId) async => [row];
  @override
  Future<Map<String, dynamic>> task(String id) async => row;
  @override
  Future<Map<String, dynamic>> setTaskStatus(
    String id,
    int version,
    String status,
  ) async {
    expect(id, row['id']);
    expect(version, row['version']);
    return row = {...row, 'status': status, 'version': version + 1};
  }
}

void main() {
  Future<void> openWorkspace(WidgetTester tester, _Groups groups) async {
    tester.view.physicalSize = const Size(410, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = ThemeController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ThemeScope(
        controller: controller,
        child: MaterialApp(
          theme: AppTheme.dark,
          home: MainShellScreen(
            auth: _Auth(),
            reports: _Reports(),
            files: _Files(),
            repository: groups,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final create in [true, false]) {
    testWidgets(
      'la bienvenida permite ${create ? 'crear' : 'unirse a'} un grupo y abre el espacio',
      (tester) async {
        final groups = _Groups()..memberships.clear();
        await openWorkspace(tester, groups);
        expect(find.textContaining('¡Bienvenido a'), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        if (create) {
          await tester.tap(find.text('Mi perfil'));
          await tester.pumpAndSettle();
          expect(find.text('Datos del perfil'), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
          await tester.tap(find.text('Crear un grupo'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byType(TextField).first,
            'Mi primer equipo',
          );
          await tester.tap(find.widgetWithText(ElevatedButton, 'Crear grupo'));
        } else {
          await tester.tap(find.text('Unirme con un código'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextFormField), 'MiCodigo_123');
          await tester.tap(find.widgetWithText(ElevatedButton, 'Unirse'));
        }
        await tester.pumpAndSettle();
        expect(
          find.text(create ? 'Mi primer equipo' : 'Equipo de la invitación'),
          findsOneWidget,
        );
        expect(find.text('Canales de texto'), findsOneWidget);
        expect(find.textContaining('¡Bienvenido a'), findsNothing);
      },
    );
  }

  testWidgets(
    'varios grupos abren el primero y permiten seleccionar el siguiente',
    (tester) async {
      final groups = _Groups()..memberships['g2'] = 'Equipo B';
      await openWorkspace(tester, groups);
      expect(find.text('Equipo A'), findsOneWidget);
      expect(find.text('Canales de texto'), findsOneWidget);
      expect(find.text('Crear un grupo'), findsNothing);
      await tester.tap(find.text('Equipo A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Equipo B'));
      await tester.pumpAndSettle();
      expect(find.text('Equipo B'), findsOneWidget);
    },
  );

  testWidgets(
    'una consulta fallida muestra Reintentar en lugar de la bienvenida',
    (tester) async {
      final groups = _Groups()..unavailable = true;
      await openWorkspace(tester, groups);
      expect(find.text('Crear un grupo'), findsNothing);
      groups.unavailable = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Equipo A'), findsOneWidget);
    },
  );

  for (final allowed in [false, true]) {
    testWidgets('información y permisos del canal, puede gestionar=$allowed', (
      tester,
    ) async {
      final groups = _Groups()..manageChannels = allowed;
      final controller = ThemeController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ThemeScope(
          controller: controller,
          child: MaterialApp(
            theme: AppTheme.light,
            home: MainShellScreen(
              auth: _Auth(),
              reports: _Reports(),
              files: _Files(),
              repository: groups,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('# general'));
      await tester.pumpAndSettle();
      expect(find.text('Información del canal'), findsNothing);
      await tester.tap(find.text('# general'));
      await tester.pumpAndSettle();
      expect(find.text('Información del canal'), findsOneWidget);
      expect(find.text('Avisos'), findsOneWidget);
      if (allowed) {
        await tester.tap(find.text('Editar canal'));
        await tester.pumpAndSettle();
        expect(find.text('Cancelar'), findsOneWidget);
        final fields = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(TextField),
        );
        await tester.enterText(fields.first, 'entregas');
        await tester.enterText(fields.last, 'Coordinar entregas');
        await tester.tap(find.text('Guardar'));
        await tester.pumpAndSettle();
        expect(find.text('# entregas'), findsOneWidget);
        expect(groups.channelRows.single['description'], 'Coordinar entregas');
      } else {
        expect(find.text('Editar canal'), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final channel = find.text(allowed ? '# entregas' : '# general');
      await tester.drag(channel, const Offset(-160, 0));
      await tester.pumpAndSettle();
      if (!allowed) {
        expect(find.text('Eliminar'), findsNothing);
        return;
      }
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('historial de mensajes'), findsOneWidget);
      expect(groups.channelDeletes, 0);
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(groups.channelDeletes, 1);
      expect(channel, findsNothing);
    });
  }
  testWidgets('abre las secciones del grupo y actualiza una tarea real', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(410, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final groups = _Groups();
    final controller = ThemeController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ThemeScope(
        controller: controller,
        child: MaterialApp(
          theme: AppTheme.dark,
          home: MainShellScreen(
            auth: _Auth(),
            reports: _Reports(),
            files: _Files(),
            repository: groups,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Equipo A'), findsOneWidget);
    expect(find.text('Canales de texto'), findsOneWidget);
    expect(find.text('Canales de voz'), findsOneWidget);
    expect(find.widgetWithText(WorkspaceRow, 'Proyectos'), findsOneWidget);
    expect(
      find.widgetWithText(NavigationDestination, 'Proyectos'),
      findsOneWidget,
    );
    expect(find.widgetWithText(NavigationDestination, 'Tareas'), findsNothing);
    expect(find.text('Recursos del grupo'), findsNothing);
    expect(find.text('Proyectos y tareas'), findsNothing);
    expect(find.byTooltip('Crear canal de texto'), findsNothing);
    expect(find.byTooltip('Crear canal de voz'), findsNothing);
    await tester.tap(find.text('Equipo A'));
    await tester.pumpAndSettle();
    expect(find.text('Configuración del grupo'), findsNothing);
    expect(find.text('Invitar personas'), findsNothing);
    expect(find.text('Abandonar grupo'), findsOneWidget);
    Navigator.of(tester.element(find.text('Mis grupos'))).pop();
    await tester.pumpAndSettle();

    Future<void> openTab(String label) async {
      await tester.tap(find.widgetWithText(NavigationDestination, label));
      await tester.pumpAndSettle();
    }

    await openTab('Canales');
    expect(find.text('# general').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Buscar canales'), findsNothing);
    expect(find.byTooltip('Notificaciones'), findsNothing);

    await openTab('Archivos');
    expect(find.text('Acta.txt').hitTestable(), findsOneWidget);

    await openTab('Proyectos');
    await tester.tap(find.text('Entrega').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Detalle del proyecto').hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Detalle del proyecto'), findsNothing);
    await openTab('Inicio');
    await tester.tap(find.widgetWithText(WorkspaceRow, 'Proyectos'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );
    await tester.tap(find.text('Entrega').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Preparar entrega').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Cambiar estado de Preparar entrega'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Completada'));
    await tester.pumpAndSettle();
    expect(groups.row['status'], 'done');
    expect(find.text('Completada').hitTestable(), findsOneWidget);

    await openTab('Perfil');
    expect(find.text('Mi perfil').hitTestable(), findsOneWidget);
    expect(
      find
          .byWidgetPredicate((widget) => widget is Text && widget.data == 'Ana')
          .hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Cerrar sesión'), findsNothing);
    expect(find.text('ana@example.test').hitTestable(), findsOneWidget);
    expect(find.text('Verificar correo'), findsNothing);
    expect(find.text('Correo de contacto'), findsNothing);
    expect(find.text('Vinculación con Google'), findsOneWidget);
  });

  testWidgets('edita el único perfil y actualiza la verificación al volver', (
    tester,
  ) async {
    final auth = _Auth()
      ..contact = (email: null, verified: false, pending: 'ana@example.test');
    final controller = ThemeController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ThemeScope(
        controller: controller,
        child: MaterialApp(
          theme: AppTheme.light,
          home: ProfileScreen(repository: auth),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Perfil visible en Core'), findsNothing);
    expect(find.text('Nombre en Sonimbus'), findsNothing);
    expect(find.text('ana@example.test'), findsOneWidget);
    expect(find.text('Guardar perfil'), findsNothing);
    expect(find.text('Descartar'), findsNothing);
    expect(find.byType(TextField), findsNothing);

    Future<void> tap(String text) async {
      final control = find.text(text);
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    await tap('Editar perfil');
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Verificar correo'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Borrador');
    await tap('Descartar');
    expect(auth.savedProfile.displayName, 'Ana');
    expect(find.text('Guardar perfil'), findsNothing);

    await tap('Editar perfil');
    await tester.enterText(find.byType(TextField), 'Ana López');
    await tester.ensureVisible(find.byTooltip('Sol'));
    await tester.tap(find.byTooltip('Sol'));
    await tap('Guardar perfil');
    expect(auth.savedProfile, (displayName: 'Ana López', avatarId: 'sun'));
    expect(find.text('Ana López'), findsOneWidget);
    expect(find.text('Descartar'), findsNothing);
    expect(find.text('Perfil actualizado.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Perfil actualizado.'), findsNothing);

    await tap('Verificar correo');
    await tap('Enviar código');
    await tester.enterText(find.byType(EditableText), '12345678');
    await tap('Verificar correo');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('ana@example.test'), findsOneWidget);
    expect(find.text('Verificar correo'), findsNothing);
    expect(find.text('Pendiente de verificar'), findsNothing);
  });
}
