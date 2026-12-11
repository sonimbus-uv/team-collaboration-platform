package mx.uv.sonimbus.desktop.ui.reports;

import java.time.Instant;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import javafx.scene.chart.BarChart;
import javafx.scene.chart.CategoryAxis;
import javafx.scene.chart.NumberAxis;
import javafx.scene.chart.XYChart;
import javafx.scene.control.Tooltip;
import mx.uv.sonimbus.desktop.domain.reports.Report;
import mx.uv.sonimbus.desktop.domain.reports.ReportType;

final class ReportPresentation {

    static final DateTimeFormatter DATE = DateTimeFormatter.ofPattern("dd/MM/yyyy");
    private static final DateTimeFormatter CHART_DATE = DateTimeFormatter.ofPattern("dd/MM");
    private static final DateTimeFormatter TIMESTAMP = DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm");
    private static final String NO_DATA = "—";
    private static final List<String> ACTIVITY = List.of("Mensajes", "Tareas creadas", "Cambios de estado");
    private static final List<String> STATUSES = List.of("Pendientes", "En progreso", "Completadas");

    record Metric(String label, long value) {}

    record ViewData(List<String> columns, List<List<String>> rows, List<Metric> metrics, String summary, String details,
                    boolean dailyChart, XYChart.Series<String, Number> series) {
        BarChart<String, Number> chart() {
            CategoryAxis categoriesAxis = new CategoryAxis();
            categoriesAxis.setAnimated(false);
            categoriesAxis.setTickLabelGap(7);
            categoriesAxis.setLabel(dailyChart ? "Días con cobertura (día/mes)" : "Categoría");
            double max = series.getData().stream().mapToDouble(point -> point.getYValue().doubleValue())
                    .max().orElse(0);
            double step = Math.max(1, Math.ceil(max / 5));
            NumberAxis countAxis = new NumberAxis(0, (Math.floor(max / step) + 1) * step, step);
            countAxis.setAnimated(false);
            countAxis.setMinorTickVisible(false);
            countAxis.setLabel("Cantidad");
            BarChart<String, Number> chart = new BarChart<>(categoriesAxis, countAxis);
            chart.getStyleClass().add("report-chart");
            chart.setAnimated(false);
            chart.setLegendVisible(false);
            chart.setCategoryGap(dailyChart ? 14 : 26);
            chart.setMinWidth(Math.max(360, 76 + series.getData().size() * (dailyChart ? 58 : 128)));
            for (var point : series.getData()) {
                point.nodeProperty().addListener((observable, previous, bar) -> {
                    if (bar != null) {
                        String caption = point.getXValue() + " · " + point.getYValue();
                        Tooltip.install(bar, new Tooltip(caption));
                    }
                });
            }
            chart.getData().add(series);
            return chart;
        }
    }

    private ReportPresentation() {
    }

    static String title(ReportType type) {
        return switch (type) {
            case MESSAGES -> "Mensajes por periodo";
            case PARTICIPATION -> "Participación por miembro";
            case TASKS -> "Tareas por estado";
        };
    }

    static String explanation(ReportType type) {
        return switch (type) {
            case MESSAGES -> "Cuenta los mensajes enviados cada día en el grupo.";
            case PARTICIPATION -> "Muestra quién envió mensajes, creó tareas o cambió su estado durante el periodo.";
            case TASKS -> "Cuenta las tareas de todos los proyectos vigentes del grupo al cierre de «Hasta». "
                    + "Si eliges hoy, el corte es hasta ahora.";
        };
    }

    static ViewData present(Report report, Map<String, String> memberNames) {
        return switch (report) {
            case Report.Messages messages -> messages(messages);
            case Report.Participation participation -> participation(participation, memberNames);
            case Report.Tasks tasks -> tasks(tasks);
        };
    }

    private static ViewData messages(Report.Messages report) {
        var rows = new ArrayList<List<String>>();
        var series = new XYChart.Series<String, Number>();
        for (Report.Day day : report.days()) {
            String date = DATE.format(day.date());
            rows.add(List.of(date, coverage(day.coverage()), count(day.count())));
            if (day.count() != null) {
                series.getData().add(new XYChart.Data<>(CHART_DATE.format(day.date()), day.count()));
            }
        }
        rows.add(List.of("Total", NO_DATA, count(report.total())));
        String details = report.collectionStartedAt() == null ? "La recopilación de mensajes aún no ha iniciado."
                : "Recopilación desde el " + timestamp(report, report.collectionStartedAt())
                + ". Un 0 indica que hubo cobertura y no se registraron mensajes.";
        List<Metric> metrics = report.total() == null ? List.of()
                : List.of(new Metric("Mensajes registrados", report.total()));
        return new ViewData(List.of("Fecha", "Cobertura", "Mensajes"), rows, metrics,
                "Sin datos para estas fechas", details, true, series);
    }

    private static ViewData participation(Report.Participation report, Map<String, String> memberNames) {
        var rows = new ArrayList<List<String>>();
        report.members().forEach(member -> rows.add(activityRow(
                member.displayName() != null && !member.displayName().isBlank()
                        ? member.displayName()
                        : memberNames.getOrDefault(member.userId(), unidentifiedMember(member.userId())),
                member.activity())));
        if (report.unattributedMessages() != null) {
            rows.add(List.of("Mensajes sin autor", count(report.unattributedMessages()), NO_DATA, NO_DATA));
        }
        rows.add(activityRow("Total", report.totals()));
        var series = new XYChart.Series<String, Number>();
        if (report.totals() != null) {
            addCounts(series, ACTIVITY, List.of(report.totals().messages(),
                    report.totals().tasksCreated(), report.totals().taskStatusChanges()));
        }
        String details = report.observedFrom() == null || report.observedUntil() == null
                ? "El periodo no coincide con la cobertura conjunta de mensajes y tareas. Prueba con fechas recientes."
                : coverage(report.coverage()) + ". Actividad observada del " + timestamp(report, report.observedFrom())
                    + " al " + timestamp(report, report.observedUntil()) + ".";
        List<Metric> metrics = report.totals() == null ? List.of()
                : List.of(new Metric("Mensajes", report.totals().messages()),
                        new Metric("Tareas creadas", report.totals().tasksCreated()),
                        new Metric("Cambios de estado", report.totals().taskStatusChanges()));
        return new ViewData(List.of("Miembro", ACTIVITY.get(0), ACTIVITY.get(1), ACTIVITY.get(2)),
                rows, metrics, "Sin datos para estas fechas", details, false, series);
    }

    private static ViewData tasks(Report.Tasks report) {
        var rows = new ArrayList<List<String>>();
        var series = new XYChart.Series<String, Number>();
        if (report.statuses() == null) {
            STATUSES.forEach(status -> rows.add(List.of(status, NO_DATA)));
        } else {
            var counts = List.of(report.statuses().pending(), report.statuses().inProgress(), report.statuses().done());
            addCounts(series, STATUSES, counts);
            for (int index = 0; index < STATUSES.size(); index++) {
                rows.add(List.of(STATUSES.get(index), count(counts.get(index))));
            }
        }
        rows.add(List.of("Total", count(report.total())));
        String details = report.observedUntil() == null
                ? "El corte de «Hasta» es futuro o anterior al primer registro de tareas del grupo. Elige Hoy o una fecha reciente."
                : coverage(report.coverage()) + ". Todos los proyectos vigentes del grupo al "
                        + taskCutoff(report) + ".";
        List<Metric> metrics = report.total() == null ? List.of()
                : List.of(new Metric("Tareas al corte", report.total()));
        return new ViewData(List.of("Estado", "Tareas"), rows, metrics, "Sin datos para este corte", details, false, series);
    }

    private static String taskCutoff(Report.Tasks report) {
        return report.coverage() == Report.Coverage.FULL
                ? DATE.format(report.period().end())
                : timestamp(report, report.observedUntil());
    }

    private static String unidentifiedMember(String id) {
        return "Miembro " + id.substring(0, Math.min(8, id.length()));
    }

    private static List<String> activityRow(String label, Report.Activity activity) {
        return activity == null ? List.of(label, NO_DATA, NO_DATA, NO_DATA)
                : List.of(label, count(activity.messages()), count(activity.tasksCreated()),
                        count(activity.taskStatusChanges()));
    }

    private static void addCounts(XYChart.Series<String, Number> series, List<String> labels, List<Long> counts) {
        for (int index = 0; index < labels.size(); index++) {
            series.getData().add(new XYChart.Data<>(labels.get(index), counts.get(index)));
        }
    }

    private static String count(Long value) {
        return value == null ? NO_DATA : value.toString();
    }

    private static String coverage(Report.Coverage value) {
        return switch (value) {
            case NONE -> "Sin cobertura";
            case PARTIAL -> "Cobertura parcial";
            case FULL -> "Cobertura completa";
        };
    }

    private static String timestamp(Report report, Instant instant) {
        return TIMESTAMP.withZone(report.timeZone()).format(instant);
    }
}
