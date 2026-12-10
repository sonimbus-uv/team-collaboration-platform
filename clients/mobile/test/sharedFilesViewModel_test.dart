import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/ViewModels/files/sharedFilesViewModel.dart';
import 'package:mobile/data/files/channel_files_api.dart';

typedef _SharedPage = ({List<Map<String, dynamic>> items, String? next});

class _FakeSharedFilesApi extends Fake implements ChannelFilesApi {
  final List<({String groupId, Map<String, String> filters})> sharedCalls = [];
  final List<String> downloadCalls = [];
  final List<SelectedFile> savedFiles = [];

  Future<_SharedPage> Function(String groupId, Map<String, String> filters)?
  onShared;
  Future<SelectedFile> Function(String fileId)? onDownload;
  bool saveResult = true;

  @override
  Future<_SharedPage> shared(
    String groupId,
    Map<String, String> filters,
  ) async {
    sharedCalls.add((
      groupId: groupId,
      filters: Map<String, String>.from(filters),
    ));
    if (onShared != null) return onShared!(groupId, filters);
    return (items: <Map<String, dynamic>>[], next: null);
  }

  @override
  Future<SelectedFile> download(String fileId) async {
    downloadCalls.add(fileId);
    if (onDownload != null) return onDownload!(fileId);
    return SelectedFile('$fileId.png', Uint8List.fromList(const [1, 2, 3]));
  }

  @override
  Future<bool> save(SelectedFile file) async {
    savedFiles.add(file);
    return saveResult;
  }
}

Map<String, dynamic> _entry(
  String fileId, {
  String filename = 'archivo.pdf',
  String channelId = 'ch-1',
  String mediaType = 'application/pdf',
  int sizeBytes = 1024,
}) => {
  'file_id': fileId,
  'message_id': 'msg-$fileId',
  'channel_id': channelId,
  'author_id': 'user-1',
  'author_name': 'Ana López',
  'filename': filename,
  'media_type': mediaType,
  'size_bytes': sizeBytes,
  'shared_at': '2026-12-08T18:30:00Z',
};

void main() {
  group('SharedFilesViewModel filters and pagination', () {
    test(
      'applies filename, channel, media_type, and date filters and clears them',
      () async {
        final api = _FakeSharedFilesApi();
        final model = SharedFilesViewModel(
          api,
          groupId: 'group-1',
          channels: const [
            {'id': 'ch-1', 'name': 'general', 'type': 'text'},
            {'id': 'ch-voice', 'name': 'voz', 'type': 'voice'},
          ],
        );
        addTearDown(model.dispose);

        expect(model.textChannels.map((c) => c['id']), ['ch-1']);
        expect(model.channelName('ch-1'), 'general');
        expect(model.channelName('missing'), 'Canal');

        await model.selectChannel('ch-1');
        await model.selectMediaType(
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        );
        await model.selectDates(
          DateTimeRange(
            start: DateTime(2026, 12, 1),
            end: DateTime(2026, 12, 8),
          ),
        );
        await model.setSearchQuery('  especificación  ');

        expect(model.hasActiveFilters, isTrue);
        expect(api.sharedCalls.last.groupId, 'group-1');
        expect(api.sharedCalls.last.filters, {
          'channel_id': 'ch-1',
          'media_type': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          'filename': 'especificación',
          'from': '2026-12-01',
          'to': '2026-12-08',
        });

        await model.setSearchQuery('é' * 200);
        expect(
          utf8.encode(model.searchQuery).length,
          lessThanOrEqualTo(SharedFilesViewModel.maxFilenameQueryBytes),
        );

        await model.clearFilters();
        expect(model.hasActiveFilters, isFalse);
        expect(model.searchQuery, isEmpty);
        expect(api.sharedCalls.last.filters, isEmpty);
      },
    );

    test('advances automatically past empty pages with next_cursor and guards cycles', () async {
      final api = _FakeSharedFilesApi();
      api.onShared = (_, filters) async {
        return switch (filters['before']) {
          null => (items: <Map<String, dynamic>>[], next: 'cursor-1'),
          'cursor-1' => (items: [_entry('f-2')], next: 'cursor-2'),
          'cursor-2' => (items: <Map<String, dynamic>>[], next: 'cursor-2'),
          _ => (items: <Map<String, dynamic>>[], next: null),
        };
      };

      final model = SharedFilesViewModel(api, groupId: 'group-1');
      addTearDown(model.dispose);

      await model.load(reset: true);
      expect(model.entries.map((e) => e['file_id']), ['f-2']);
      expect(model.nextCursor, 'cursor-2');
      expect(model.hasMore, isTrue);

      await model.loadMore();
      expect(model.entries.map((e) => e['file_id']), ['f-2']);
      expect(model.nextCursor, isNull);
      expect(model.hasMore, isFalse);
    });
  });

  group('SharedFilesViewModel previews, downloads, and CU-24 EX-02', () {
    test(
      'reuses cached and in-flight preview bytes when downloading',
      () async {
        final api = _FakeSharedFilesApi();
        final pending = Completer<SelectedFile>();
        api.onDownload = (_) => pending.future;

        final model = SharedFilesViewModel(api, groupId: 'group-1');
        addTearDown(model.dispose);

        final previewFuture = model.fetchPreview('img-1');
        final downloadFuture = model.downloadFile('img-1');

        final image = SelectedFile(
          'captura.png',
          Uint8List.fromList(const [9, 8, 7]),
        );
        pending.complete(image);

        expect(await previewFuture, same(image));
        final firstResult = await downloadFuture;
        expect(firstResult.succeeded, isTrue);
        expect(firstResult.savedFilename, 'captura.png');
        expect(api.downloadCalls, ['img-1']);
        expect(api.savedFiles, [image]);

        api.saveResult = false;
        final cancelledResult = await model.downloadFile('img-1');
        expect(cancelledResult.cancelled, isTrue);
        expect(cancelledResult.errorMessage, isNull);
        expect(api.downloadCalls, ['img-1']);
      },
    );

    test(
      'removes unavailable file from list on 404 during download or preview',
      () async {
        final api = _FakeSharedFilesApi();
        api.onShared = (_, _) async =>
            (items: [_entry('f-gone'), _entry('f-keep')], next: null);
        api.onDownload = (_) async =>
            throw const FilesFailure('No disponible', statusCode: 404);

        final model = SharedFilesViewModel(api, groupId: 'group-1');
        addTearDown(model.dispose);

        await model.load(reset: true);
        expect(model.entries.map((e) => e['file_id']), ['f-gone', 'f-keep']);

        final result = await model.downloadFile('f-gone');
        expect(result.removedFromList, isTrue);
        expect(result.errorMessage, contains('retiró de la lista'));
        expect(model.entries.map((e) => e['file_id']), ['f-keep']);

        await expectLater(
          model.fetchPreview('f-keep'),
          throwsA(
            isA<FilesFailure>().having((e) => e.statusCode, 'statusCode', 404),
          ),
        );
        expect(model.entries, isEmpty);
      },
    );
  });

  group('SharedFilesViewModel formatting and catalog', () {
    test('exposes all supported MIME types and formats sizes and labels', () {
      expect(SharedFilesViewModel.supportedTypes, hasLength(13));
      expect(
        SharedFilesViewModel.shortTypeLabel(
          'application/vnd.oasis.opendocument.text',
        ),
        'ODT',
      );
      expect(SharedFilesViewModel.formatFileSize(512), '512 B');
      expect(SharedFilesViewModel.formatFileSize(2048), '2.0 KB');
      expect(SharedFilesViewModel.formatFileSize(2 * 1024 * 1024), '2.0 MB');
      expect(
        SharedFilesViewModel.formatSharedAt('2026-12-08T18:30:00Z'),
        matches(RegExp(r'^\d{2}/\d{2}/\d{4} \d{2}:\d{2}$')),
      );
    });
  });
}
