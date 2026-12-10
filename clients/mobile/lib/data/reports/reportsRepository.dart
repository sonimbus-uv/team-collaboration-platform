import 'dart:typed_data';

import 'reportModels.dart';
import 'reportsApiClient.dart';

enum ReportType { messages, participation, tasks }

class ReportsRepository {
  const ReportsRepository(this._api);
  final ReportsApiClient _api;

  Future<Uint8List> export(ReportSnapshot copy, ReportExportFormat format) =>
      _api.export(copy, format);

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
