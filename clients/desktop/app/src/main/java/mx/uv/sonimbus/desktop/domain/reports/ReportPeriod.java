package mx.uv.sonimbus.desktop.domain.reports;

import java.time.LocalDate;
import java.time.temporal.ChronoUnit;

public record ReportPeriod(LocalDate start, LocalDate end) {

    public static boolean isValid(LocalDate start, LocalDate end) {
        return start != null && end != null && !end.isBefore(start)
                && start.getYear() >= 1 && end.getYear() <= 9999
                && ChronoUnit.DAYS.between(start, end) < 31;
    }

    public ReportPeriod {
        if (!isValid(start, end)) {
            throw new IllegalArgumentException("Expected an inclusive period of 1 to 31 days");
        }
    }
}
