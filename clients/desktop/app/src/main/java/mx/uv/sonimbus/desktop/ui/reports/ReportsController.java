package mx.uv.sonimbus.desktop.ui.reports;

import java.io.File;
import java.io.IOException;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.time.format.ResolverStyle;
import java.util.List;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
import java.util.logging.Logger;
import javafx.beans.property.ReadOnlyStringWrapper;
import javafx.fxml.FXML;
import javafx.geometry.Pos;
import javafx.scene.Node;
import javafx.scene.control.Button;
import javafx.scene.control.ComboBox;
import javafx.scene.control.DatePicker;
import javafx.scene.control.Label;
import javafx.scene.control.MenuButton;
import javafx.scene.control.TableCell;
import javafx.scene.control.TableColumn;
import javafx.scene.control.TableRow;
import javafx.scene.control.TableView;
import javafx.scene.control.TitledPane;
import javafx.scene.control.Tooltip;
import javafx.scene.layout.HBox;
import javafx.scene.layout.FlowPane;
import javafx.scene.layout.StackPane;
import javafx.scene.layout.VBox;
import javafx.stage.FileChooser;
import javafx.util.StringConverter;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.reports.ReportFiles;
import mx.uv.sonimbus.desktop.domain.reports.ReportException;
import mx.uv.sonimbus.desktop.domain.reports.Report;
import mx.uv.sonimbus.desktop.domain.reports.ReportExportFormat;
import mx.uv.sonimbus.desktop.domain.reports.ReportGateway;
import mx.uv.sonimbus.desktop.domain.reports.ReportPeriod;
import mx.uv.sonimbus.desktop.domain.reports.ReportSnapshot;
import mx.uv.sonimbus.desktop.domain.reports.ReportType;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.common.CoreMessages;
import mx.uv.sonimbus.desktop.ui.navigation.Parameterized;

public final class ReportsController implements Parameterized<ReportsController.Params> {

    public record Params(UUID groupId) {
        public Params(String groupId) {
            this(UUID.fromString(groupId));
        }
    }

    private static final Logger LOGGER = Logger.getLogger(ReportsController.class.getName());
    private static final DateTimeFormatter INPUT_DATE = DateTimeFormatter.ofPattern("dd/MM/uuuu")
            .withResolverStyle(ResolverStyle.STRICT);
    private static final String INVALID_DATE = "Ingresa ambas fechas en formato dd/mm/aaaa.";
    private static final String INVALID_RANGE = "La fecha «Hasta» debe ser igual o posterior a «Desde».";
    private static final String INVALID_PERIOD = "Ingresa un periodo de 1 a 31 días, contando ambas fechas.";

    private final ReportGateway reports;
    private final BackgroundTasks tasks;
    private final CoreApi core;
    private Params params;
    private ReportSnapshot snapshot;
    private boolean busy;

    @FXML private ComboBox<ReportType> reportTypeCombo;
    @FXML private DatePicker startDatePicker;
    @FXML private DatePicker endDatePicker;
    @FXML private Button queryButton;
    @FXML private Button todayButton;
    @FXML private Button weekButton;
    @FXML private Button monthButton;
    @FXML private MenuButton exportMenuButton;
    @FXML private HBox errorBox;
    @FXML private Label errorLabel;
    @FXML private Label reportTitleLabel;
    @FXML private Label reportRangeLabel;
    @FXML private Label reportSummaryLabel;
    @FXML private Label reportDetailsLabel;
    @FXML private Label statusLabel;
    @FXML private Label emptyLabel;
    @FXML private Label typeHelpLabel;
    @FXML private VBox resultsBox;
    @FXML private VBox reportTableSection;
    @FXML private FlowPane metricCards;
    @FXML private TitledPane chartSection;
    @FXML private StackPane chartPane;
    @FXML private TableView<List<String>> reportTable;

    public ReportsController(ReportGateway reports, BackgroundTasks tasks, CoreApi core) {
        this.reports = reports;
        this.tasks = tasks;
        this.core = core;
    }

    @FXML
    private void initialize() {
        reportTypeCombo.getItems().setAll(ReportType.values());
        reportTypeCombo.setConverter(new StringConverter<>() {
            @Override
            public String toString(ReportType type) {
                return type == null ? "" : ReportPresentation.title(type);
            }

            @Override
            public ReportType fromString(String text) {
                return reportTypeCombo.getItems().stream()
                        .filter(type -> ReportPresentation.title(type).equals(text)).findFirst().orElse(null);
            }
        });
        configureDate(startDatePicker);
        configureDate(endDatePicker);
        reportTable.setRowFactory(table -> new TableRow<>() {
            @Override
            protected void updateItem(List<String> row, boolean empty) {
                super.updateItem(row, empty);
                getStyleClass().remove("report-total");
                if (!empty && !table.getItems().isEmpty() && row == table.getItems().getLast()) {
                    getStyleClass().add("report-total");
                }
            }
        });
        reportDetailsLabel.visibleProperty().bind(reportDetailsLabel.textProperty().isNotEmpty());
        reportDetailsLabel.managedProperty().bind(reportDetailsLabel.visibleProperty());
        statusLabel.visibleProperty().bind(statusLabel.textProperty().isNotEmpty());
        statusLabel.managedProperty().bind(statusLabel.visibleProperty());
        reportTypeCombo.valueProperty().addListener((observable, previous, current) -> {
            typeHelpLabel.setText(current == null ? "" : ReportPresentation.explanation(current));
            filtersChanged();
        });
        reportTypeCombo.setValue(ReportType.MESSAGES);
        selectRecentDays(7);
        updateControls();
    }

    @Override
    public Class<Params> parametersType() {
        return Params.class;
    }

    @Override
    public void setParameters(Params params) {
        this.params = params;
        filtersChanged();
    }

    @FXML
    private void onToday() {
        selectRecentDays(1);
    }

    @FXML
    private void onLastWeek() {
        selectRecentDays(7);
    }

    @FXML
    private void onLastMonth() {
        selectRecentDays(30);
    }

    private void selectRecentDays(int days) {
        LocalDate today = LocalDate.now();
        setDate(startDatePicker, today.minusDays(days - 1L));
        setDate(endDatePicker, today);
    }

    private static void setDate(DatePicker picker, LocalDate date) {
        picker.setValue(date);
        picker.getEditor().setText(INPUT_DATE.format(date));
    }

    @FXML
    private void onQuery() {
        if (params == null || busy) {
            return;
        }
        ReportType type = reportTypeCombo.getValue();
        if (type == null) {
            showError("Selecciona el tipo de reporte.");
            return;
        }

        LocalDate start;
        LocalDate end;
        try {
            start = readDate(startDatePicker.getEditor().getText());
            end = readDate(endDatePicker.getEditor().getText());
        } catch (DateTimeParseException error) {
            showError(INVALID_DATE);
            return;
        }
        if (start == null || end == null) {
            showError(INVALID_DATE);
            return;
        }
        if (end.isBefore(start)) {
            showError(INVALID_RANGE);
            return;
        }
        if (!ReportPeriod.isValid(start, end)) {
            showError(INVALID_PERIOD);
            return;
        }

        ReportPeriod period = new ReportPeriod(start, end);
        UUID groupId = params.groupId();
        filtersChanged();
        startWork("Consultando reporte…");
        tasks.run(() -> reports.query(groupId, type, period), this::showReport, this::showFailure);
    }

    @FXML
    private void onExportPdf() {
        export(ReportExportFormat.PDF);
    }

    @FXML
    private void onExportCsv() {
        export(ReportExportFormat.CSV);
    }

    private void export(ReportExportFormat format) {
        ReportSnapshot current = snapshot;
        if (current == null || busy || reportTable.getScene() == null) {
            return;
        }

        FileChooser chooser = new FileChooser();
        chooser.setTitle("Guardar reporte");
        String name = switch (current.type()) {
            case MESSAGES -> "mensajes";
            case PARTICIPATION -> "participacion";
            case TASKS -> "tareas";
        };
        ReportPeriod period = current.report().period();
        chooser.setInitialFileName(name + "-" + period.start() + "-" + period.end() + "." + format.extension());
        chooser.getExtensionFilters().add(new FileChooser.ExtensionFilter(
                format.name() + " (*." + format.extension() + ")", "*." + format.extension()));
        File target = chooser.showSaveDialog(reportTable.getScene().getWindow());
        if (target == null) {
            return;
        }

        startWork("Guardando reporte…");
        tasks.run(() -> ReportFiles.save(target.toPath(), reports.export(current, format)), path -> {
            finishWork();
            if (reportTable.getScene() != null) {
                statusLabel.setText("Reporte guardado.");
            }
        }, this::showFailure);
    }

    private void configureDate(DatePicker picker) {
        picker.setConverter(new StringConverter<>() {
            @Override
            public String toString(LocalDate date) {
                return date == null ? "" : INPUT_DATE.format(date);
            }

            @Override
            public LocalDate fromString(String text) {
                try {
                    return readDate(text);
                } catch (DateTimeParseException error) {
                    return null;
                }
            }
        });
        picker.getEditor().textProperty().addListener((observable, previous, current) -> filtersChanged());
    }

    private static LocalDate readDate(String text) {
        return text == null || text.isBlank() ? null : LocalDate.parse(text.strip(), INPUT_DATE);
    }

    private void filtersChanged() {
        snapshot = null;
        reportTitleLabel.setText("");
        reportRangeLabel.setText("");
        reportDetailsLabel.setText("");
        statusLabel.setText("");
        reportTable.getItems().clear();
        reportTable.getColumns().clear();
        chartPane.getChildren().clear();
        chartSection.setExpanded(false);
        setShown(resultsBox, false);
        setShown(emptyLabel, true);
        clearError();
        updateControls();
    }

    private void showReport(ReportSnapshot result) {
        finishWork();
        if (reportTable.getScene() == null || !result.groupId().equals(params.groupId())) {
            return;
        }

        snapshot = result;
        renderReport(result, Map.of());
        if (result.report() instanceof Report.Participation participation
                && participation.members().stream().anyMatch(member -> member.displayName() == null)) {
            tasks.run(() -> loadMemberNames(result.groupId()), names -> {
                if (snapshot == result && reportTable.getScene() != null) {
                    renderReport(result, names);
                }
            }, error -> LOGGER.fine(() -> "operation=report-member-names error_type="
                    + error.getClass().getSimpleName()));
        }
        updateControls();
    }

    private Map<String, String> loadMemberNames(UUID groupId) throws ApiException {
        Map<String, String> names = new HashMap<>();
        for (CoreApi.GroupMember member : core.listGroupMembers(groupId.toString())) {
            if (member.displayName() != null && !member.displayName().isBlank()) {
                names.put(member.userId(), member.displayName());
            }
        }
        return names;
    }

    private void renderReport(ReportSnapshot result, Map<String, String> names) {
        var view = ReportPresentation.present(result.report(), names);
        ReportPeriod period = result.report().period();
        reportTitleLabel.setText(ReportPresentation.title(result.type()));
        reportRangeLabel.setText(ReportPresentation.DATE.format(period.start()) + " – "
                + ReportPresentation.DATE.format(period.end()) + " · " + result.report().timeZone().getId());
        reportSummaryLabel.setText(view.summary());
        renderMetrics(view.metrics());
        reportDetailsLabel.setText(view.details());
        showTable(view.columns(), view.rows());
        boolean hasValues = !view.series().getData().isEmpty();
        setShown(reportTableSection, hasValues);
        reportTable.setVisible(hasValues);
        setShown(chartSection, hasValues);
        if (hasValues) {
            chartPane.getChildren().setAll(view.chart());
        }
        setShown(resultsBox, true);
        setShown(emptyLabel, false);
    }

    private void renderMetrics(List<ReportPresentation.Metric> metrics) {
        metricCards.getChildren().setAll(metrics.stream().map(metric -> {
            Label caption = new Label(metric.label());
            caption.getStyleClass().add("section-subtitle");
            Label value = new Label(Long.toString(metric.value()));
            value.getStyleClass().add("report-metric-value");
            VBox card = new VBox(4, caption, value);
            card.getStyleClass().add("report-metric");
            return card;
        }).toList());
        setShown(metricCards, !metrics.isEmpty());
        setShown(reportSummaryLabel, metrics.isEmpty());
    }

    private void showTable(List<String> titles, List<List<String>> rows) {
        reportTable.getColumns().clear();
        for (int index = 0; index < titles.size(); index++) {
            int columnIndex = index;
            String title = titles.get(index);
            var heading = new Label(title);
            heading.setWrapText(true);
            TableColumn<List<String>, String> column = new TableColumn<>();
            column.setGraphic(heading);
            column.setMinWidth(columnIndex == 0 ? 112 : 74);
            column.setPrefWidth(columnIndex == 0 ? 250 : 154);
            heading.maxWidthProperty().bind(column.widthProperty().subtract(12));
            column.setSortable(false);
            column.setCellValueFactory(cell -> new ReadOnlyStringWrapper(cell.getValue().get(columnIndex)));
            column.setCellFactory(ignored -> new WrappedCell(columnIndex == 0));
            reportTable.getColumns().add(column);
        }
        reportTable.getItems().setAll(rows);
        reportTable.setFixedCellSize(46);
        reportTable.setPrefHeight(Math.min(460, 62 + rows.size() * reportTable.getFixedCellSize()));
    }

    private static final class WrappedCell extends TableCell<List<String>, String> {
        private final Label value = new Label();

        WrappedCell(boolean firstColumn) {
            value.setWrapText(true);
            value.getStyleClass().add("report-cell-value");
            value.maxWidthProperty().bind(widthProperty().subtract(14));
            if (!firstColumn) {
                setAlignment(Pos.CENTER_RIGHT);
            }
        }

        @Override
        protected void updateItem(String text, boolean empty) {
            super.updateItem(text, empty);
            value.setText(empty ? null : text);
            setTooltip(empty ? null : new Tooltip(text));
            setGraphic(empty ? null : value);
        }
    }

    private void startWork(String status) {
        busy = true;
        clearError();
        statusLabel.setText(status);
        setShown(emptyLabel, false);
        updateControls();
    }

    private void finishWork() {
        busy = false;
        statusLabel.setText("");
        setShown(emptyLabel, snapshot == null);
        updateControls();
    }

    private void updateControls() {
        reportTypeCombo.setDisable(busy);
        startDatePicker.setDisable(busy);
        endDatePicker.setDisable(busy);
        todayButton.setDisable(busy);
        weekButton.setDisable(busy);
        monthButton.setDisable(busy);
        queryButton.setDisable(params == null || busy);
        exportMenuButton.setDisable(snapshot == null || busy);
    }

    private void showFailure(Throwable error) {
        finishWork();
        if (reportTable.getScene() == null) {
            return;
        }
        if (error instanceof ReportException failure) {
            String message = switch (failure.reason()) {
                case INVALID_PERIOD -> INVALID_PERIOD;
                case INVALID_SNAPSHOT -> "La copia para exportar ya no está disponible. Consulta el reporte de nuevo.";
                case UNAUTHORIZED -> CoreMessages.SESSION_EXPIRED;
                case FORBIDDEN -> "Solo un administrador vigente del grupo puede acceder a sus reportes.";
                case RATE_LIMITED -> CoreMessages.RATE_LIMITED;
                case CONNECTION -> CoreMessages.CONNECTION;
                case UNAVAILABLE -> "El servicio de reportes no está disponible. Intenta de nuevo.";
                case INVALID_RESPONSE -> "El servidor devolvió un reporte inválido. Intenta de nuevo.";
            };
            if (failure.reason() == ReportException.Reason.FORBIDDEN
                    || failure.reason() == ReportException.Reason.UNAUTHORIZED) {
                filtersChanged();
            } else if (failure.reason() == ReportException.Reason.INVALID_SNAPSHOT) {
                snapshot = null;
                updateControls();
            }
            showError(failure.requestId() == null ? message : message + " Referencia " + failure.requestId());
            return;
        }
        LOGGER.warning(() -> "operation=reports-view error_type=" + error.getClass().getSimpleName());
        showError(error instanceof IOException ? "No se pudo guardar el reporte en la ubicación elegida."
                : CoreMessages.UNEXPECTED);
    }

    private void showError(String text) {
        errorLabel.setText(text);
        errorBox.setManaged(true);
        errorBox.setVisible(true);
    }

    private void clearError() {
        errorBox.setVisible(false);
        errorBox.setManaged(false);
        errorLabel.setText("");
    }

    private static void setShown(Node node, boolean shown) {
        node.setVisible(shown);
        node.setManaged(shown);
    }
}
