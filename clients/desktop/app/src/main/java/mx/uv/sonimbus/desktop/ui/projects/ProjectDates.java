package mx.uv.sonimbus.desktop.ui.projects;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.time.format.FormatStyle;
import java.util.Locale;

final class ProjectDates {

    private static final DateTimeFormatter DISPLAY = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
            .withLocale(Locale.forLanguageTag("es-MX"));
    private static final ZoneId DEFAULT_PROJECT_ZONE = ZoneId.of("America/Mexico_City");

    private ProjectDates() {
    }

    static LocalDate fromDate(String value) {
        return value == null ? null : LocalDate.parse(value);
    }

    static LocalDate today() {
        return LocalDate.now(DEFAULT_PROJECT_ZONE);
    }

    static String date(String value) {
        return value == null ? "Sin fecha" : DISPLAY.format(fromDate(value));
    }

    static String timestamp(String value) {
        return DISPLAY.format(Instant.parse(value).atZone(ZoneId.systemDefault()));
    }
}
