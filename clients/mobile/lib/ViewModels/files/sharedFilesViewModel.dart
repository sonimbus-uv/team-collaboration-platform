import '../../utilities/app_errors.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateTimeRange;

import '../../data/files/channel_files_api.dart';

typedef FileTypeOption = ({String label, String mediaType});

class FileDownloadResult {
  const FileDownloadResult({
    this.savedFilename,
    this.cancelled = false,
    this.removedFromList = false,
    this.errorMessage,
  });

  final String? savedFilename;
  final bool cancelled;
  final bool removedFromList;
  final String? errorMessage;

  bool get succeeded => savedFilename != null;
}

class SharedFilesViewModel extends ChangeNotifier {
  SharedFilesViewModel(this.api, {this._groupId, this._channels = const []});

  static const int maxFilenameQueryBytes = 255;
  static const int _maxEmptyPages = 20;

  static const List<FileTypeOption> supportedTypes = [
    (label: 'PNG', mediaType: 'image/png'),
    (label: 'JPEG', mediaType: 'image/jpeg'),
    (label: 'WebP', mediaType: 'image/webp'),
    (label: 'PDF', mediaType: 'application/pdf'),
    (label: 'TXT', mediaType: 'text/plain'),
    (label: 'CSV', mediaType: 'text/csv'),
    (
      label: 'DOCX',
      mediaType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    ),
    (
      label: 'XLSX',
      mediaType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    ),
    (
      label: 'PPTX',
      mediaType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    ),
    (label: 'ODT', mediaType: 'application/vnd.oasis.opendocument.text'),
    (label: 'ODS', mediaType: 'application/vnd.oasis.opendocument.spreadsheet'),
    (
      label: 'ODP',
      mediaType: 'application/vnd.oasis.opendocument.presentation',
    ),
    (label: 'ZIP', mediaType: 'application/zip'),
  ];

  final ChannelFilesApi api;

  final List<Map<String, dynamic>> _entries = [];
  final Map<String, SelectedFile> _previewCache = {};
  final Map<String, Future<SelectedFile>> _inFlightPreviews = {};
  final Set<String> _downloadingFiles = {};
  String? _groupId;
  List<Map<String, dynamic>> _channels;
  String? _channelId;
  String? _mediaType;
  String _searchQuery = '';
  String? _nextCursor;
  DateTimeRange? _dates;
  String? _error;
  bool _loading = false;
  bool _disposed = false;
  int _request = 0;

  List<Map<String, dynamic>> get entries => List.unmodifiable(_entries);
  Set<String> get downloadingFiles => Set.unmodifiable(_downloadingFiles);
  String? get groupId => _groupId;
  List<Map<String, dynamic>> get channels => _channels;
  Iterable<Map<String, dynamic>> get textChannels =>
      _channels.where((channel) => channel['type'] == 'text');
  String? get channelId => _channelId;
  String? get mediaType => _mediaType;
  String get searchQuery => _searchQuery;
  String? get nextCursor => _nextCursor;
  DateTimeRange? get dates => _dates;
  String? get error => _error;
  bool get loading => _loading;
  bool get hasMore => _nextCursor != null && !_loading;
  bool get hasActiveFilters =>
      _channelId != null ||
      _mediaType != null ||
      _dates != null ||
      _searchQuery.isNotEmpty;
  bool get isEmptyState =>
      !_loading && _error == null && _entries.isEmpty && _nextCursor == null;

  bool isDownloading(String fileId) => _downloadingFiles.contains(fileId);

  void updateContext({
    required String? groupId,
    required List<Map<String, dynamic>> channels,
  }) {
    final groupChanged = _groupId != groupId;
    _groupId = groupId;
    _channels = channels;
    if (groupChanged) {
      _channelId = null;
      _previewCache.clear();
      _inFlightPreviews.clear();
      load(reset: true, notifyBeforeFetch: false);
    }
  }

  Future<void> load({
    required bool reset,
    bool notifyBeforeFetch = true,
  }) async {
    final request = ++_request;
    final currentGroupId = _groupId;
    if (reset) {
      _entries.clear();
      _nextCursor = null;
    }
    _loading = currentGroupId != null;
    _error = null;
    if (notifyBeforeFetch) _notify();
    if (currentGroupId == null) return;

    final selectedDates = _dates;
    var cursor = _nextCursor;
    var emptyPages = 0;
    try {
      while (true) {
        final page = await api.shared(currentGroupId, {
          'before': ?cursor,
          'channel_id': ?_channelId,
          'media_type': ?_mediaType,
          if (_searchQuery.isNotEmpty) 'filename': _searchQuery,
          if (selectedDates != null) 'from': _day(selectedDates.start),
          if (selectedDates != null) 'to': _day(selectedDates.end),
        });
        if (_disposed || request != _request) return;

        final next = page.next;
        final reachedCycle = next != null && next == cursor;
        cursor = reachedCycle ? null : next;

        if (page.items.isNotEmpty ||
            cursor == null ||
            ++emptyPages >= _maxEmptyPages) {
          _entries.addAll(page.items);
          _nextCursor = cursor;
          break;
        }
        _nextCursor = cursor;
      }
    } on FilesFailure catch (failure) {
      if (!_disposed && request == _request) {
        _error = failure.message;
      }
    } catch (failure, stack) {
      final message = AppErrors.message(
        'files.list',
        failure,
        stack,
        'No se pudieron cargar los archivos.',
      );
      if (!_disposed && request == _request) _error = message;
    } finally {
      if (!_disposed && request == _request) {
        _loading = false;
        _notify();
      }
    }
  }

  Future<void> selectChannel(String? value) {
    _channelId = value;
    return load(reset: true);
  }

  Future<void> selectMediaType(String? value) {
    _mediaType = value;
    return load(reset: true);
  }

  Future<void> setSearchQuery(String query) {
    final normalized = _truncateUtf8(query.trim(), maxFilenameQueryBytes);
    if (_searchQuery == normalized) return Future.value();
    _searchQuery = normalized;
    return load(reset: true);
  }

  Future<void> selectDates(DateTimeRange? value) {
    _dates = value;
    return load(reset: true);
  }

  Future<void> clearDates() => selectDates(null);

  Future<void> clearFilters() {
    _channelId = null;
    _mediaType = null;
    _dates = null;
    _searchQuery = '';
    return load(reset: true);
  }

  Future<void> retry() => load(reset: _entries.isEmpty);

  Future<void> loadMore() => load(reset: false);

  Future<SelectedFile> fetchPreview(String fileId) {
    final cached = _previewCache[fileId];
    if (cached != null) return Future.value(cached);
    final pending = _inFlightPreviews[fileId];
    if (pending != null) return pending;

    final request = _loadPreview(fileId);
    _inFlightPreviews[fileId] = request;
    return request.whenComplete(() {
      if (identical(_inFlightPreviews[fileId], request)) {
        _inFlightPreviews.remove(fileId);
      }
    });
  }

  Future<SelectedFile> _loadPreview(String fileId) async {
    try {
      final file = await api.download(fileId);
      if (!_disposed) {
        _previewCache[fileId] = file;
      }
      return file;
    } on FilesFailure catch (failure) {
      if (failure.isUnavailable) {
        _removeUnavailable(fileId);
        throw FilesFailure(
          'El archivo ya no está disponible y se retiró de la lista.',
          statusCode: failure.statusCode,
        );
      }
      rethrow;
    } catch (failure, stack) {
      throw FilesFailure(
        AppErrors.message(
          'files.preview',
          failure,
          stack,
          'No se pudo cargar la vista previa.',
        ),
      );
    }
  }

  Future<FileDownloadResult> downloadFile(String fileId) async {
    if (!_downloadingFiles.add(fileId)) {
      return const FileDownloadResult();
    }
    _notify();
    try {
      final file =
          _previewCache[fileId] ??
          await (_inFlightPreviews[fileId] ?? api.download(fileId));
      if (_disposed) return const FileDownloadResult();
      final saved = await api.save(file);
      if (!saved) return const FileDownloadResult(cancelled: true);
      return FileDownloadResult(savedFilename: file.name);
    } on FilesFailure catch (failure) {
      if (failure.isUnavailable) {
        _removeUnavailable(fileId);
        return const FileDownloadResult(
          removedFromList: true,
          errorMessage:
              'El archivo ya no está disponible y se retiró de la lista.',
        );
      }
      return FileDownloadResult(errorMessage: failure.message);
    } catch (failure, stack) {
      return FileDownloadResult(
        errorMessage: AppErrors.message(
          'files.download',
          failure,
          stack,
          'No se pudo descargar el archivo.',
        ),
      );
    } finally {
      _downloadingFiles.remove(fileId);
      _notify();
    }
  }

  Future<String?> downloadAndSave(String fileId) async =>
      (await downloadFile(fileId)).errorMessage;

  void _removeUnavailable(String fileId) {
    _previewCache.remove(fileId);
    final previousLength = _entries.length;
    _entries.removeWhere((entry) => entry['file_id'] == fileId);
    if (_entries.length != previousLength) {
      _notify();
    }
  }

  String channelName(String id) =>
      _channels
          .where((channel) => channel['id'] == id)
          .map((channel) => channel['name'] as String)
          .firstOrNull ??
      'Canal';

  static String shortTypeLabel(String mediaType) {
    for (final option in supportedTypes) {
      if (option.mediaType == mediaType) return option.label;
    }
    final subtype = mediaType.split('/').last;
    return subtype.isEmpty ? 'ARCHIVO' : subtype.toUpperCase();
  }

  static String formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static String formatSharedAt(String? isoTimestamp) {
    if (isoTimestamp == null || isoTimestamp.isEmpty) return '';
    final parsed = DateTime.tryParse(isoTimestamp)?.toLocal();
    if (parsed == null) return isoTimestamp;
    final day = parsed.day.toString().padLeft(2, '0');
    final month = parsed.month.toString().padLeft(2, '0');
    final hour = parsed.hour.toString().padLeft(2, '0');
    final minute = parsed.minute.toString().padLeft(2, '0');
    return '$day/$month/${parsed.year} $hour:$minute';
  }

  static String _truncateUtf8(String value, int maxBytes) {
    if (utf8.encode(value).length <= maxBytes) return value;
    final buffer = StringBuffer();
    var usedBytes = 0;
    for (final rune in value.runes) {
      final char = String.fromCharCode(rune);
      final charBytes = utf8.encode(char).length;
      if (usedBytes + charBytes > maxBytes) break;
      buffer.write(char);
      usedBytes += charBytes;
    }
    return buffer.toString();
  }

  static String _day(DateTime value) =>
      value.toIso8601String().split('T').first;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _previewCache.clear();
    _inFlightPreviews.clear();
    super.dispose();
  }
}
