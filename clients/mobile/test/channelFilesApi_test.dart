import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/data/files/channel_files_api.dart';

class _FakeAuthRepository extends Fake implements AuthRepository {
  _FakeAuthRepository({this.session, this.refreshedSession});

  AuthSession? session;
  AuthSession? refreshedSession;
  final List<String> rejectedTokens = [];

  @override
  Future<AuthSession?> restoreSession() async => session;

  @override
  Future<void> checkRejectedToken(String token) async {
    rejectedTokens.add(token);
    if (session?.accessToken == token) {
      session = refreshedSession;
    }
  }
}

AuthSession _session(String token) => AuthSession(
  accessToken: token,
  refreshToken: 'refresh-$token',
  accessExpiresIn: const Duration(minutes: 15),
  sessionExpiresAt: DateTime.utc(2030, 1, 1),
  sessionId: '087137be-e8fe-41e8-843c-395940af4465',
  accountId: '8bf62d74-dc56-4521-990d-b97502564f14',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const filesChannel = MethodChannel('sonimbus/files');
  final gateway = Uri.parse('https://gateway.example.test');
  final core = Uri.parse('https://core.example.test');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(filesChannel, null);
  });

  group('ChannelFilesApi.upload', () {
    test('sends multipart file and returns file_id on 201', () async {
      final auth = _FakeAuthRepository(session: _session('token-1'));
      final client = MockClient.streaming((request, bodyStream) async {
        expect(request.method, 'POST');
        expect(request.url, gateway.resolve('/api/v1/channels/ch-1/files'));
        expect(request.headers['Authorization'], 'Bearer token-1');
        expect(
          request.headers['content-type'],
          contains('multipart/form-data'),
        );

        final payload = utf8.decode(await bodyStream.toBytes());
        expect(payload, contains('name="file"'));
        expect(payload, contains('filename="reporte.pdf"'));
        expect(payload, contains('%PDF-1.7'));

        final body = utf8.encode(
          jsonEncode({
            'data': {'file_id': 'file-uuid-123'},
          }),
        );
        return http.StreamedResponse(Stream.value(body), 201);
      });
      addTearDown(client.close);

      final api = ChannelFilesApi(auth, client, gateway, core);
      final fileId = await api.upload(
        'ch-1',
        SelectedFile(
          'reporte.pdf',
          Uint8List.fromList(utf8.encode('%PDF-1.7')),
        ),
      );

      expect(fileId, 'file-uuid-123');
    });

    test(
      'retries once on 401 when refresh yields a new access token',
      () async {
        final auth = _FakeAuthRepository(
          session: _session('expired-token'),
          refreshedSession: _session('fresh-token'),
        );
        final seenTokens = <String?>[];
        final client = MockClient.streaming((request, bodyStream) async {
          seenTokens.add(request.headers['Authorization']);
          final bodyText = utf8.decode(await bodyStream.toBytes());
          expect(bodyText, contains('hola'));
          if (seenTokens.length == 1) {
            return http.StreamedResponse(const Stream.empty(), 401);
          }
          return http.StreamedResponse(
            Stream.value(
              utf8.encode(
                jsonEncode({
                  'data': {'file_id': 'file-after-refresh'},
                }),
              ),
            ),
            201,
          );
        });
        addTearDown(client.close);

        final api = ChannelFilesApi(auth, client, gateway, core);
        final fileId = await api.upload(
          'ch-1',
          SelectedFile('nota.txt', Uint8List.fromList(utf8.encode('hola'))),
        );

        expect(fileId, 'file-after-refresh');
        expect(seenTokens, ['Bearer expired-token', 'Bearer fresh-token']);
        expect(auth.rejectedTokens, ['expired-token']);
      },
    );

    test('stops without retrying when 401 ends the session', () async {
      final auth = _FakeAuthRepository(
        session: _session('revoked-token'),
        refreshedSession: null,
      );
      var attempts = 0;
      final client = MockClient.streaming((request, bodyStream) async {
        attempts++;
        await bodyStream.toBytes();
        return http.StreamedResponse(const Stream.empty(), 401);
      });
      addTearDown(client.close);

      final api = ChannelFilesApi(auth, client, gateway, core);
      await expectLater(
        api.upload(
          'ch-1',
          SelectedFile('nota.txt', Uint8List.fromList(utf8.encode('hola'))),
        ),
        throwsA(
          isA<FilesFailure>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
      expect(attempts, 1);
      expect(auth.rejectedTokens, ['revoked-token']);
    });

    for (final entry in {
      400: false,
      403: false,
      413: false,
      415: false,
      503: true,
    }.entries) {
      test('maps HTTP ${entry.key} to FilesFailure', () async {
        final auth = _FakeAuthRepository(session: _session('token-1'));
        final client = MockClient.streaming((request, bodyStream) async {
          await bodyStream.toBytes();
          return http.StreamedResponse(const Stream.empty(), entry.key);
        });
        addTearDown(client.close);

        final api = ChannelFilesApi(auth, client, gateway, core);
        await expectLater(
          api.upload(
            'ch-1',
            SelectedFile('doc.pdf', Uint8List.fromList(const [1, 2, 3])),
          ),
          throwsA(
            isA<FilesFailure>()
                .having((e) => e.statusCode, 'statusCode', entry.key)
                .having((e) => e.retryable, 'retryable', entry.value),
          ),
        );
      });
    }

    test('rejects invalid files locally before making HTTP requests', () async {
      final auth = _FakeAuthRepository(session: _session('token-1'));
      var networkCalls = 0;
      final client = MockClient((_) async {
        networkCalls++;
        return http.Response('{}', 201);
      });
      addTearDown(client.close);

      final api = ChannelFilesApi(auth, client, gateway, core);
      final validBytes = Uint8List.fromList(const [1, 2, 3]);

      await expectLater(
        api.upload('ch-1', SelectedFile('script.exe', validBytes)),
        throwsA(isA<FilesFailure>()),
      );
      await expectLater(
        api.upload('ch-1', SelectedFile('empty.txt', Uint8List(0))),
        throwsA(isA<FilesFailure>()),
      );
      await expectLater(
        api.upload('ch-1', SelectedFile('dir/nested.pdf', validBytes)),
        throwsA(isA<FilesFailure>()),
      );
      await expectLater(
        api.upload('ch-1', SelectedFile('${'a' * 252}.pdf', validBytes)),
        throwsA(isA<FilesFailure>()),
      );
      await expectLater(
        api.upload(
          'ch-1',
          SelectedFile('grande.zip', Uint8List(ChannelFilesApi.maxBytes + 1)),
        ),
        throwsA(isA<FilesFailure>()),
      );

      expect(networkCalls, 0);
    });
  });

  group('ChannelFilesApi.download', () {
    test('decodes UTF-8 Content-Disposition filename and bytes', () async {
      final auth = _FakeAuthRepository(session: _session('token-1'));
      final expectedBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url, gateway.resolve('/api/v1/files/file-1'));
        expect(request.headers['Authorization'], 'Bearer token-1');
        return http.Response.bytes(
          expectedBytes,
          200,
          headers: {
            'content-disposition':
                "attachment; filename*=UTF-8''especificaci%C3%B3n%20final.png",
          },
        );
      });
      addTearDown(client.close);

      final api = ChannelFilesApi(auth, client, gateway, core);
      final downloaded = await api.download('file-1');

      expect(downloaded.name, 'especificación final.png');
      expect(downloaded.bytes, expectedBytes);
      expect(downloaded.isImage, isTrue);
    });

    test('falls back safely on malformed Content-Disposition', () async {
      final auth = _FakeAuthRepository(session: _session('token-1'));
      final client = MockClient(
        (_) async => http.Response.bytes(
          const [1, 2, 3],
          200,
          headers: {
            'content-disposition': "attachment; filename*=UTF-8''%E0%A4%A",
          },
        ),
      );
      addTearDown(client.close);

      final api = ChannelFilesApi(auth, client, gateway, core);
      final downloaded = await api.download('file-1');

      expect(downloaded.name, 'archivo');
    });

    test('retries once on 401 and exposes 403/404 status flags', () async {
      final auth = _FakeAuthRepository(
        session: _session('old-token'),
        refreshedSession: _session('new-token'),
      );
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        if (calls == 1) return http.Response('', 401);
        expect(request.headers['Authorization'], 'Bearer new-token');
        return http.Response('', 404);
      });
      addTearDown(client.close);

      final api = ChannelFilesApi(auth, client, gateway, core);
      await expectLater(
        api.download('missing-id'),
        throwsA(
          isA<FilesFailure>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.isNotFound, 'isNotFound', isTrue)
              .having((e) => e.isUnavailable, 'isUnavailable', isTrue),
        ),
      );
      expect(calls, 2);
    });
  });

  group('ChannelFilesApi.shared', () {
    test('sends all CU-24 query parameters and decodes UTF-8 JSON', () async {
      final auth = _FakeAuthRepository(session: _session('token-1'));
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/groups/group-1/files');
        expect(request.url.queryParameters, {
          'before': 'cursor-1',
          'channel_id': 'chan-1',
          'media_type': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          'filename': 'especificación',
          'from': '2026-12-01',
          'to': '2026-12-09',
        });
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'data': [
                {
                  'file_id': 'f-1',
                  'message_id': 'm-1',
                  'channel_id': 'chan-1',
                  'author_id': 'u-1',
                  'author_name': 'Ana López',
                  'filename': 'especificación.docx',
                  'media_type': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                  'size_bytes': 2048,
                  'shared_at': '2026-12-08T18:00:00Z',
                },
              ],
              'next_cursor': 'cursor-2',
            }),
          ),
          200,
        );
      });
      addTearDown(client.close);

      final api = ChannelFilesApi(auth, client, gateway, core);
      final page = await api.shared('group-1', {
        'before': 'cursor-1',
        'channel_id': 'chan-1',
        'media_type': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'filename': 'especificación',
        'from': '2026-12-01',
        'to': '2026-12-09',
      });

      expect(page.next, 'cursor-2');
      expect(page.items, hasLength(1));
      expect(page.items.single['author_name'], 'Ana López');
      expect(page.items.single['filename'], 'especificación.docx');
    });

    test('maps HTTP 422 invalid filters to FilesFailure', () async {
      final auth = _FakeAuthRepository(session: _session('token-1'));
      final client = MockClient((_) async => http.Response('{}', 422));
      addTearDown(client.close);

      final api = ChannelFilesApi(auth, client, gateway, core);
      await expectLater(
        api.shared('group-1', {'from': '2026-12-10', 'to': '2026-12-01'}),
        throwsA(
          isA<FilesFailure>()
              .having((e) => e.statusCode, 'statusCode', 422)
              .having((e) => e.retryable, 'retryable', isFalse),
        ),
      );
    });
  });

  group('ChannelFilesApi.pick and save', () {
    test(
      'pick validates allowed extensions and handles cancellation',
      () async {
        final auth = _FakeAuthRepository(session: _session('token-1'));
        final client = MockClient((_) async => http.Response('', 200));
        addTearDown(client.close);
        final api = ChannelFilesApi(auth, client, gateway, core);

        const extensions = [
          'png',
          'jpg',
          'jpeg',
          'webp',
          'pdf',
          'txt',
          'csv',
          'docx',
          'xlsx',
          'pptx',
          'odt',
          'ods',
          'odp',
          'zip',
        ];

        for (final ext in extensions) {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(filesChannel, (call) async {
                expect(call.method, 'pick');
                return {
                  'filename': 'archivo.$ext',
                  'bytes': Uint8List.fromList(const [1, 2, 3]),
                };
              });
          final picked = await api.pick();
          expect(picked?.name, 'archivo.$ext');
        }

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(filesChannel, (_) async => null);
        expect(await api.pick(), isNull);
      },
    );

    test('pick maps Android PlatformException codes to FilesFailure', () async {
      final auth = _FakeAuthRepository(session: _session('token-1'));
      final client = MockClient((_) async => http.Response('', 200));
      addTearDown(client.close);
      final api = ChannelFilesApi(auth, client, gateway, core);

      for (final entry in {
        'busy': 'Ya hay un selector de archivos abierto.',
        'no-file-picker':
            'Este dispositivo no tiene un selector de archivos disponible.',
        'file-too-large': 'El tamaño máximo es de 25 MB.',
        'file-io': 'No se pudo leer o guardar el archivo en el dispositivo.',
      }.entries) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(filesChannel, (_) async {
              throw PlatformException(code: entry.key);
            });
        await expectLater(
          api.pick(),
          throwsA(
            isA<FilesFailure>().having(
              (e) => e.message,
              'message',
              entry.value,
            ),
          ),
        );
      }
    });

    test(
      'save distinguishes saved, cancelled, and PlatformException',
      () async {
        final auth = _FakeAuthRepository(session: _session('token-1'));
        final client = MockClient((_) async => http.Response('', 200));
        addTearDown(client.close);
        final api = ChannelFilesApi(auth, client, gateway, core);
        final file = SelectedFile('acta.pdf', Uint8List.fromList(const [1, 2]));

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(filesChannel, (call) async {
              expect(call.method, 'save');
              expect(call.arguments, {
                'filename': 'acta.pdf',
                'bytes': Uint8List.fromList(const [1, 2]),
              });
              return true;
            });
        expect(await api.save(file), isTrue);

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(filesChannel, (_) async => null);
        expect(await api.save(file), isFalse);

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(filesChannel, (_) async {
              throw PlatformException(code: 'invalid-file');
            });
        await expectLater(
          api.save(file),
          throwsA(
            isA<FilesFailure>().having(
              (e) => e.message,
              'message',
              'El archivo no es válido para guardarse.',
            ),
          ),
        );
      },
    );
  });
}
