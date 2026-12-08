import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/ViewModels/text/textChannelViewModel.dart';
import 'package:mobile/data/files/channel_files_api.dart';

typedef Row = Map<String, dynamic>;

class ChatServer extends Fake implements ChannelFilesApi {
  final listeners = <void Function(Row)>[];
  final rows = <Row>[];
  Completer<List<Row>>? snapshot;
  @override
  Future<List<Row>> messages(String channelId, {String? around}) async =>
      snapshot == null ? rows.reversed.toList() : await snapshot!.future;
  @override
  Future<ChatChannel> open(
    String channelId,
    void Function(Row) listener,
  ) async {
    listeners.add(listener);
    return Session(this, listener);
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
    final row = <String, dynamic>{'id': id, 'content': text};
    server.rows.add(row);
    for (final receive in server.listeners) {
      receive(row);
    }
    return row;
  }
}

void main() {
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
}
