import 'dart:math' as math;

import '../../data/reports/reportModels.dart';

class ReportScale {
  const ReportScale(this.maximum);
  final int maximum;
  double fraction(int? count) =>
      maximum == 0 || count == null ? 0 : count / maximum;
}

extension MessagePresentation on MessageReport {
  ReportScale get chartScale => ReportScale(
    days.fold<int>(0, (peak, day) => math.max(peak, day.count ?? 0)),
  );
  bool get hasPartialDays =>
      days.any((day) => day.coverage == ReportCoverage.partial);
}

extension ParticipationPresentation on ParticipationReport {
  ReportScale get chartScale => ReportScale(
    members.fold<int>(unattributedMessages ?? 0, (peak, member) {
      final counts = member.counts;
      return math.max(
        peak,
        math.max(
          counts.messages,
          math.max(counts.tasksCreated, counts.taskStatusChanges),
        ),
      );
    }),
  );
}

extension TaskPresentation on TaskStateReport {
  Map<String, int>? get stateCounts {
    final counts = statuses;
    if (coverage == ReportCoverage.none || total == null || counts == null)
      return null;
    return {
      'Pendientes': counts.pending,
      'En progreso': counts.inProgress,
      'Terminadas': counts.done,
    };
  }

  ReportScale get chartScale => ReportScale(total ?? 0);
}
