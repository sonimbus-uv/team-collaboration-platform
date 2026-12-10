enum ReportCoverage { none, partial, full }

typedef ReportDay = ({String date, ReportCoverage coverage, int? count});
typedef ActivityCounts = ({
  int messages,
  int tasksCreated,
  int taskStatusChanges,
});
typedef MemberActivity = ({String userId, ActivityCounts counts});
typedef TaskCounts = ({int pending, int inProgress, int done});

typedef _Json = Map<String, dynamic>;

extension on _Json {
  T field<T>(String key) {
    final value = this[key];
    if (!containsKey(key) || value is! T) {
      throw FormatException('Campo de reporte inválido: $key');
    }
    return value;
  }

  int? count(String key) {
    final value = field<int?>(key);
    if (value != null && value < 0)
      throw FormatException('Conteo inválido: $key');
    return value;
  }

  ReportCoverage get coverage => switch (field<String>('coverage')) {
    'none' => ReportCoverage.none,
    'partial' => ReportCoverage.partial,
    'full' => ReportCoverage.full,
    _ => throw const FormatException('Cobertura inválida'),
  };

  DateTime? instant(String key) {
    final raw = field<String?>(key);
    return raw == null ? null : DateTime.parse(raw);
  }

  ActivityCounts get activity => (
    messages: count('messages')!,
    tasksCreated: count('tasks_created')!,
    taskStatusChanges: count('task_status_changes')!,
  );
}

enum ReportExportFormat { csv, pdf }

typedef ReportSnapshot = ({
  String groupId,
  String kind,
  String token,
  DateTime expiresAt,
});

sealed class GroupReport {
  GroupReport.fromJson(_Json json, [this.snapshot])
    : startDate = json.field<String>('start_date'),
      endDate = json.field<String>('end_date'),
      timeZone = json.field<String>('time_zone');

  final ReportSnapshot? snapshot;
  final String startDate;
  final String endDate;
  final String timeZone;
}

class MessageReport extends GroupReport {
  MessageReport.fromJson(super.json, [super.snapshot])
    : collectionStartedAt = json.instant('collection_started_at'),
      days = [
        for (final day in json.field<List>('days').cast<_Json>())
          (
            date: day.field<String>('date'),
            coverage: day.coverage,
            count: day.count('count'),
          ),
      ],
      total = json.count('total'),
      super.fromJson();

  final DateTime? collectionStartedAt;
  final List<ReportDay> days;
  final int? total;
}

class ParticipationReport extends GroupReport {
  ParticipationReport.fromJson(super.json, [super.snapshot])
    : coverage = json.coverage,
      observedFrom = json.instant('observed_from'),
      observedUntil = json.instant('observed_until'),
      members = [
        for (final member in json.field<List>('members').cast<_Json>())
          (userId: member.field<String>('user_id'), counts: member.activity),
      ],
      unattributedMessages = json.count('unattributed_messages'),
      totals = json.field<_Json?>('totals')?.activity,
      super.fromJson();

  final ReportCoverage coverage;
  final DateTime? observedFrom;
  final DateTime? observedUntil;
  final List<MemberActivity> members;
  final int? unattributedMessages;
  final ActivityCounts? totals;
}

class TaskStateReport extends GroupReport {
  TaskStateReport.fromJson(super.json, [super.snapshot])
    : coverage = json.coverage,
      observedUntil = json.instant('observed_until'),
      statuses = _statuses(json.field<_Json?>('statuses')),
      total = json.count('total'),
      super.fromJson();

  final ReportCoverage coverage;
  final DateTime? observedUntil;
  final TaskCounts? statuses;
  final int? total;

  static TaskCounts? _statuses(_Json? data) => data == null
      ? null
      : (
          pending: data.count('pending')!,
          inProgress: data.count('in_progress')!,
          done: data.count('done')!,
        );
}
