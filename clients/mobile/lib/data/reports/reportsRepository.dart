import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'reportModels.dart';
import 'reportsApiClient.dart';

enum ReportType { messages, participation, tasks }

class ReportsRepository {
  const ReportsRepository(this._api);
  final ReportsApiClient _api;

  Future<Uint8List> export(ReportSnapshot copy, ReportExportFormat format) =>
      _api.export(copy, format);

  Future<bool> saveDocument(
    Uint8List bytes,
    String filename,
    ReportExportFormat format,
  ) async {
    const files = MethodChannel('sonimbus/files');
    return await files.invokeMethod<bool>('save', {
          'bytes': bytes,
          'filename': filename,
          'mimeType': format == ReportExportFormat.pdf
              ? 'application/pdf'
              : 'text/csv',
        }) ??
        false;
  }

  Future<GroupReport> query(
    ReportType type,
    String groupId,
    DateTime start,
    DateTime end,
  ) => switch (type) {
    ReportType.messages => _api.messages(groupId, start, end),
    ReportType.participation => _api.participation(groupId, start, end),
    ReportType.tasks => _api.tasks(groupId, start, end),
  };
}
