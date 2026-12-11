import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/ViewModels/text/textChannelViewModel.dart';
import 'package:mobile/data/files/channel_files_api.dart';
import 'package:mobile/ui/text/text-channel.dart';
import 'package:mobile/ui/theme/app-theme.dart';

typedef Row = Map<String, dynamic>;

class ChatServer extends Fake implements ChannelFilesApi {
  final listeners = <void Function(Row)>[];
  final rows = <Row>[];
  bool loseAck = false;
  Session? lastSession;
  final sentIds = <String>[];
  Completer<List<Row>>? snapshot;
  SelectedFile? pickedFile;
  Object? pickError;
  int uploadCalls = 0;
  String nextUploadId = 'file-1';
  SelectedFile? downloadedFile;
  Object? downloadError;
  bool saveResult = true;
  final savedFiles = <SelectedFile>[];
  @override
  Future<void> checkGateway() async {}
  @override
  Future<String?> currentAccountId() async => "A";
  @override
  Future<SelectedFile?> pick() async {
    if (pickError != null) throw pickError!;
    return pickedFile;
  }

  @override
  Future<String> upload(String channelId, SelectedFile file) async {
    uploadCalls++;
    return nextUploadId;
  }

  @override
  Future<SelectedFile> download(String fileId) async {
    if (downloadError != null) throw downloadError!;
    return downloadedFile ??
        SelectedFile('$fileId.pdf', Uint8List.fromList(const [1, 2, 3]));
  }

  @override
  Future<bool> save(SelectedFile file) async {
    savedFiles.add(file);
    return saveResult;
  }

  @override
  Future<({List<Row> items, String? next})> history(
    String channelId, {
    String? around,
    String? before,
  }) async => (
    items: snapshot == null ? rows.reversed.toList() : await snapshot!.future,
    next: null,
  );
  @override
  Future<ChatChannel> open(
    String channelId,
    void Function(Row) listener,
  ) async {
    listeners.add(listener);
    return lastSession = Session(this, listener);
  }
}

class PagedServer extends ChatServer {
  final olderPage = Completer<List<Row>>();
  @override
  Future<({List<Row> items, String? next})> history(
    String channelId, {
    String? around,
    String? before,
  }) async {
    if (before == null)
      return (
        items: [
          {'id': '3', 'content': 'reciente'},
        ],
        next: '3',
      );
    expect(before, '3');
    return (items: await olderPage.future, next: null);
  }
}

class Session extends Fake implements ChatChannel {
  Session(this.server, this.listener);
  final ChatServer server;
  final void Function(Row) listener;
  final done = Completer<void>();
  @override
  Future<void> get closed => done.future;
  @override
  bool get connected => !done.isCompleted;
  @override
  Future<void> close() async {
    server.listeners.remove(listener);
    done.complete();
  }

  @override
  Future<Row> send(
    String id,
    String text, {
    String? fileId,
    String? replyTo,
  }) async {
    server.sentIds.add(id);
    for (final prior in server.rows) {
      if (prior['id'] == id) return prior;
    }
    final row = <String, dynamic>{
      'id': id,
      'content': text,
      'file_id': fileId,
      'reply_to': replyTo,
    };
    server.rows.add(row);
    for (final receive in server.listeners) {
      receive(row);
    }
    if (server.loseAck) {
      server.loseAck = false;
      throw TimeoutException('ack');
    }
    return row;
  }
}

void main() {
  testWidgets('el chat vacío abre la ficha y permite empezar a escribir', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: TextChannelView(
          api: ChatServer(),
          channelId: 'general',
          channelDescription: '',
          saveDetails: (_, _) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Todavía no hay mensajes'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    final info = find.widgetWithIcon(IconButton, Icons.info_outline);
    await tester.tap(info);
    await tester.pumpAndSettle();
    expect(find.text('Sin descripción.'), findsOneWidget);
    expect(find.text('Editar canal'), findsOneWidget);
    await tester.tap(find.text('Añadir descripción'));
    await tester.pumpAndSettle();
    final description = tester.widget<TextField>(find.byType(TextField).last);
    expect(description.autofocus, isTrue);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Escribir mensaje'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode?.hasFocus,
      isTrue,
    );
  });
  testWidgets(
    'el chat usa el avatar del autor y mantiene una inicial como alternativa',
    (tester) async {
      final server = ChatServer()
        ..rows.addAll([
          {
            'id': 'one',
            'author': {'id': 'B', 'display_name': 'Ana'},
            'content': 'Hola',
          },
          {
            'id': 'two',
            'author_id': 'C',
            'author': {'id': 'C', 'display_name': 'Beatriz'},
            'content': 'Buenos días',
          },
        ]);
      final avatars = Completer<Map<String, String>>();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: TextChannelView(
            api: server,
            channelId: 'general',
            loadAvatars: () => avatars.future,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('A'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      avatars.complete({'B': 'wave'});
      await tester.pumpAndSettle();
      expect(find.text('🌊'), findsOneWidget);
      expect(find.text('A'), findsNothing);
      expect(find.text('B'), findsOneWidget);
    },
  );
  testWidgets(
    'reconecta, recupera los mensajes omitidos una sola vez y cancela el reintento al salir',
    (tester) async {
      final server = ChatServer();
      final model = TextChannelViewModel(server, 'general');
      await model.load();
      await model.send('antes');
      await server.lastSession!.close();
      await tester.pump();
      server.rows.add({'id': 'offline', 'content': 'durante el corte'});
      expect(model.needsReload, true);
      await tester.pump(const Duration(seconds: 1));
      expect(model.messages.map((m) => m.text), ['antes', 'durante el corte']);
      expect(server.listeners, hasLength(1));
      await server.lastSession!.close();
      model.dispose();
      await tester.pump(const Duration(seconds: 31));
      expect(server.listeners, isEmpty);
    },
  );
  test(
    'pagina hacia atrás y aplica una reacción recibida durante la consulta',
    () async {
      final server = PagedServer();
      final model = TextChannelViewModel(server, 'general');
      await model.load();
      final pending = model.older();
      server.listeners.single({'message_id': '1', 'emoji': '👍', 'count': 1});
      server.olderPage.complete([
        {
          'id': '2',
          'content': 'respuesta',
          'reply_to': '1',
          'reply_preview': {'content': 'original'},
        },
        {'id': '1', 'content': 'original'},
      ]);
      await pending;
      expect(model.messages.map((m) => m.id), ['1', '2', '3']);
      expect(model.messages.first.reactions['👍'], 1);
      expect(model.cursor, isNull);
      server.listeners.single({'id': '1', 'deleted': true});
      expect(model.messages[1].replyTo, 'Mensaje original no disponible');
      model.dispose();
    },
  );
  test(
    'reintentar tras perder la confirmación conserva el identificador',
    () async {
      final server = ChatServer()..loseAck = true;
      final model = TextChannelViewModel(server, 'general');
      await model.load();
      expect(await model.send('Hola'), false);
      expect(await model.send('Hola'), true);
      expect(server.sentIds.toSet(), hasLength(1));
      expect(model.messages, hasLength(1));
      model.dispose();
    },
  );
  test('la reacción reemplaza el total y eliminar quita el adjunto', () async {
    final server = ChatServer();
    final model = TextChannelViewModel(server, 'general');
    await model.load();
    final receive = server.listeners.single;
    receive({
      'id': '1',
      'content': 'archivo',
      'file_id': 'ref',
      'author_id': 'A',
    });
    expect(model.messages.single.fileId, 'ref');
    expect(model.messages.single.isSelf, true);
    for (final count in [1, 2, 1]) {
      receive({'message_id': '1', 'emoji': '👍', 'count': count});
      expect(model.messages.single.reactions['👍'], count);
    }
    receive({'id': '1', 'deleted': true});
    expect(model.messages.single.deleted, true);
    expect(model.messages.single.fileId, isNull);
    expect(model.messages.single.reactions, isEmpty);
    model.dispose();
  });
  test('dos sesiones reciben el mensaje una vez y al volver se recupera el historial', () async {
    final server = ChatServer();
    final a = TextChannelViewModel(server, 'general');
    final b = TextChannelViewModel(server, 'general');
    await Future.wait([a.load(), b.load()]);
    expect(await a.send('Hola B'), isTrue);
    expect(await b.send('Hola A'), isTrue);
    for (final client in [a, b]) {
      expect(client.messages.map((m) => m.text), ['Hola B', 'Hola A']);
      client.dispose();
    }
    final reopened = TextChannelViewModel(server, 'general');
    await reopened.load();
    expect(reopened.messages.map((m) => m.text), ['Hola B', 'Hola A']);
    reopened.dispose();
  });
  test('combina historial y eventos recibidos mientras se carga', () async {
    final server = ChatServer()..snapshot = Completer<List<Row>>();
    final model = TextChannelViewModel(server, 'general');
    final pending = model.load();
    final incoming = {'id': '2', 'content': 'nuevo'};
    server.listeners.single(incoming);
    server.snapshot!.complete([
      incoming,
      {'id': '1', 'content': 'anterior'},
    ]);
    await pending;
    expect(model.messages.map((m) => m.text), ['anterior', 'nuevo']);
    model.dispose();
  });

  test(
    'adjunta, sube una sola vez y envía file_id aunque el texto esté vacío',
    () async {
      final server = ChatServer()
        ..pickedFile = SelectedFile(
          'minuta.pdf',
          Uint8List.fromList(const [1, 2, 3]),
        )
        ..nextUploadId = 'uploaded-1';
      final model = TextChannelViewModel(server, 'general');
      await model.load();

      await model.pick();
      expect(model.attachment?.name, 'minuta.pdf');

      expect(await model.send('   '), isTrue);
      expect(server.uploadCalls, 1);
      expect(model.attachment, isNull);
      expect(model.messages.single.fileId, 'uploaded-1');
      expect(model.messages.single.text, isEmpty);
      model.dispose();
    },
  );

  test('reintentar envío con adjunto tras timeout conserva file_id sin volver a subir', () async {
    final server = ChatServer()
      ..pickedFile = SelectedFile(
        'diagrama.png',
        Uint8List.fromList(const [4, 5, 6]),
      )
      ..nextUploadId = 'uploaded-2'
      ..loseAck = true;
    final model = TextChannelViewModel(server, 'general');
    await model.load();
    await model.pick();

    expect(await model.send('Mira esto'), isFalse);
    expect(server.uploadCalls, 1);
    expect(model.attachment?.name, 'diagrama.png');

    expect(await model.send('Mira esto'), isTrue);
    expect(server.uploadCalls, 1);
    expect(server.sentIds.toSet(), hasLength(1));
    expect(model.messages.single.fileId, 'uploaded-2');
    expect(model.attachment, isNull);
    model.dispose();
  });

  test('pick expone FilesFailure en notice y clearAttachment limpia', () async {
    final server = ChatServer()
      ..pickError = const FilesFailure('El tamaño máximo es de 25 MB.');
    final model = TextChannelViewModel(server, 'general');

    await model.pick();
    expect(model.notice, 'El tamaño máximo es de 25 MB.');
    expect(model.attachment, isNull);

    server
      ..pickError = null
      ..pickedFile = SelectedFile(
        'notas.txt',
        Uint8List.fromList(const [10, 20]),
      );
    await model.pick();
    expect(model.attachment?.name, 'notas.txt');
    model.clearAttachment();
    expect(model.attachment, isNull);
    model.dispose();
  });

  test(
    'download devuelve nombre al guardar, null al cancelar y reporta errores',
    () async {
      final server = ChatServer()
        ..downloadedFile = SelectedFile(
          'acta.pdf',
          Uint8List.fromList(const [1, 2]),
        );
      final model = TextChannelViewModel(server, 'general');

      expect(await model.download('f-1'), 'acta.pdf');
      expect(model.downloadingFiles, isEmpty);
      expect(model.notice, isNull);

      server.saveResult = false;
      expect(await model.download('f-1'), isNull);
      expect(model.notice, isNull);

      server.downloadError = const FilesFailure(
        'El archivo o canal ya no está disponible.',
        statusCode: 404,
      );
      expect(await model.download('f-1'), isNull);
      expect(model.notice, 'El archivo o canal ya no está disponible.');
      expect(TextChannelViewModel.formatFileSize(1536), '1.5 KB');
      model.dispose();
    },
  );
}
