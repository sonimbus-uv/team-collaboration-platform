import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter/foundation.dart';

import '../../data/files/channel_files_api.dart';

class SharedFilesViewModel extends ChangeNotifier {
  SharedFilesViewModel(this.api, {this._groupId, this._channels = const []});

  final ChannelFilesApi api;

  final List<Map<String, dynamic>> _entries = [];
  String? _groupId;
  List<Map<String, dynamic>> _channels;
  String? _channelId;
  String? _mediaType;
  String? _nextCursor;
  DateTimeRange? _dates;
  String? _error;
  bool _loading = false;
  bool _disposed = false;
  int _request = 0;

  List<Map<String, dynamic>> get entries => List.unmodifiable(_entries);
  String? get groupId => _groupId;
  List<Map<String, dynamic>> get channels => _channels;
  Iterable<Map<String, dynamic>> get textChannels =>
      _channels.where((channel) => channel['type'] == 'text');
  String? get channelId => _channelId;
  String? get mediaType => _mediaType;
  String? get nextCursor => _nextCursor;
  DateTimeRange? get dates => _dates;
  String? get error => _error;
  bool get loading => _loading;
  bool get hasMore => _nextCursor != null && !_loading;
  bool get isEmptyState =>
      !_loading && _error == null && _entries.isEmpty && _nextCursor == null;

  void updateContext({
    required String? groupId,
    required List<Map<String, dynamic>> channels,
  }) {
    final groupChanged = _groupId != groupId;
    _groupId = groupId;
    _channels = channels;
    if (groupChanged) {
      _channelId = null;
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
    try {
      final page = await api.shared(currentGroupId, {
        'before': ?_nextCursor,
        'channel_id': ?_channelId,
        'media_type': ?_mediaType,
        if (selectedDates != null) 'from': _day(selectedDates.start),
        if (selectedDates != null) 'to': _day(selectedDates.end),
      });
      if (_disposed || request != _request) return;
      _entries.addAll(page.items);
      _nextCursor = page.next;
    } catch (_) {
      if (!_disposed && request == _request) {
        _error = 'No se pudieron cargar los archivos.';
      }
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

  Future<void> selectDates(DateTimeRange? value) {
    _dates = value;
    return load(reset: true);
  }

  Future<void> clearDates() => selectDates(null);

  Future<void> retry() => load(reset: _entries.isEmpty);

  Future<void> loadMore() => load(reset: false);

  Future<SelectedFile> fetchPreview(String fileId) => api.download(fileId);

  Future<String?> downloadAndSave(String fileId) async {
    try {
      final file = await api.download(fileId);
      if (_disposed) return null;
      await api.save(file);
      return null;
    } catch (_) {
      return 'No se pudo descargar el archivo.';
    }
  }

  String channelName(String id) =>
      _channels
          .where((channel) => channel['id'] == id)
          .map((channel) => channel['name'] as String)
          .firstOrNull ??
      'Canal';

  static String _day(DateTime value) =>
      value.toIso8601String().split('T').first;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
