package mx.uv.sonimbus.desktop.domain.reports;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;

public sealed interface Report permits Report.Messages, Report.Participation, Report.Tasks {

    ReportPeriod period();

    ZoneId timeZone();

    enum Coverage {
        NONE,
        PARTIAL,
        FULL
    }

    record Day(LocalDate date, Coverage coverage, Long count) {
    }

    record Messages(ReportPeriod period, ZoneId timeZone, Instant collectionStartedAt,
                    List<Day> days, Long total) implements Report {
        public Messages {
            days = List.copyOf(days);
        }
    }

    record Activity(long messages, long tasksCreated, long taskStatusChanges) {
    }

    record Member(String userId, String displayName, Activity activity) {
        public Member(String userId, Activity activity) {
            this(userId, null, activity);
        }
    }

    record Participation(ReportPeriod period, ZoneId timeZone, Coverage coverage, Instant observedFrom,
                         Instant observedUntil, List<Member> members, Long unattributedMessages,
                         Activity totals) implements Report {
        public Participation {
            members = List.copyOf(members);
        }
    }

    record TaskStatuses(long pending, long inProgress, long done) {
    }

    record Tasks(ReportPeriod period, ZoneId timeZone, Coverage coverage, Instant observedUntil,
                 TaskStatuses statuses, Long total) implements Report {
    }
}
