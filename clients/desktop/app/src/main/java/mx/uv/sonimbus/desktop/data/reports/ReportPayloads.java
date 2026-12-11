package mx.uv.sonimbus.desktop.data.reports;

import com.fasterxml.jackson.databind.JsonNode;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.function.Function;
import mx.uv.sonimbus.desktop.domain.reports.Report;
import mx.uv.sonimbus.desktop.domain.reports.ReportPeriod;
import mx.uv.sonimbus.desktop.domain.reports.ReportType;

final class ReportPayloads {

    private ReportPayloads() {
    }

    static Report decode(ReportType type, JsonNode body) {
        ReportPeriod period = new ReportPeriod(LocalDate.parse(text(body, "start_date")),
                LocalDate.parse(text(body, "end_date")));
        ZoneId zone = ZoneId.of(text(body, "time_zone"));
        return switch (type) {
            case MESSAGES -> new Report.Messages(period, zone, instant(body, "collection_started_at"),
                    list(body, "days", ReportPayloads::day), nullableCount(body, "total"));
            case PARTICIPATION -> new Report.Participation(period, zone, coverage(body),
                    instant(body, "observed_from"), instant(body, "observed_until"),
                    list(body, "members", ReportPayloads::member), nullableCount(body, "unattributed_messages"),
                    optionalObject(body, "totals", ReportPayloads::activity));
            case TASKS -> new Report.Tasks(period, zone, coverage(body), instant(body, "observed_until"),
                    optionalObject(body, "statuses", ReportPayloads::statuses), nullableCount(body, "total"));
        };
    }

    private static Report.Day day(JsonNode node) {
        return new Report.Day(LocalDate.parse(text(node, "date")), coverage(node), nullableCount(node, "count"));
    }

    private static Report.Member member(JsonNode node) {
        return new Report.Member(text(node, "user_id"), node.path("display_name").textValue(), activity(node));
    }

    private static Report.Activity activity(JsonNode node) {
        return new Report.Activity(count(node.required("messages")), count(node.required("tasks_created")),
                count(node.required("task_status_changes")));
    }

    private static Report.TaskStatuses statuses(JsonNode node) {
        return new Report.TaskStatuses(count(node.required("pending")), count(node.required("in_progress")),
                count(node.required("done")));
    }

    private static Report.Coverage coverage(JsonNode node) {
        return Report.Coverage.valueOf(text(node, "coverage").toUpperCase(Locale.ROOT));
    }

    private static String text(JsonNode node, String field) {
        JsonNode value = node.required(field);
        if (!value.isTextual() || value.textValue().isBlank()) {
            throw new IllegalArgumentException("Expected text in " + field);
        }
        return value.textValue();
    }

    private static Instant instant(JsonNode node, String field) {
        return node.required(field).isNull() ? null : Instant.parse(text(node, field));
    }

    private static Long nullableCount(JsonNode node, String field) {
        JsonNode value = node.required(field);
        return value.isNull() ? null : count(value);
    }

    private static long count(JsonNode value) {
        if (!value.isIntegralNumber() || !value.canConvertToLong() || value.longValue() < 0) {
            throw new IllegalArgumentException("Expected a nonnegative count");
        }
        return value.longValue();
    }

    private static <T> T optionalObject(JsonNode node, String field, Function<JsonNode, T> read) {
        JsonNode value = node.required(field);
        return value.isNull() ? null : read.apply(value);
    }

    private static <T> List<T> list(JsonNode node, String field, Function<JsonNode, T> read) {
        JsonNode array = node.required(field);
        if (!array.isArray()) {
            throw new IllegalArgumentException("Expected a list in " + field);
        }
        List<T> values = new ArrayList<>(array.size());
        array.forEach(item -> values.add(read.apply(item)));
        return values;
    }
}
