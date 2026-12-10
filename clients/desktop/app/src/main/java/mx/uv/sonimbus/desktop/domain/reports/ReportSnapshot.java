package mx.uv.sonimbus.desktop.domain.reports;

import java.util.Objects;
import java.util.UUID;

public record ReportSnapshot(UUID groupId, ReportType type, Report report, String token) {
    public ReportSnapshot {
        Objects.requireNonNull(groupId);
        Objects.requireNonNull(type);
        Objects.requireNonNull(report);
        if (token == null || token.isBlank()) {
            throw new IllegalArgumentException("Missing report snapshot token");
        }
    }

    @Override
    public String toString() {
        return "ReportSnapshot[type=" + type + "]";
    }
}
