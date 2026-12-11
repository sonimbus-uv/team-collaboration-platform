package mx.uv.sonimbus.desktop.ui.reports;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import java.io.IOException;
import java.time.LocalDate;
import java.time.Instant;
import java.time.ZoneId;
import java.util.List;
import java.util.UUID;
import javafx.fxml.FXMLLoader;
import javafx.scene.Parent;
import javafx.scene.Scene;
import javafx.scene.chart.BarChart;
import javafx.scene.chart.CategoryAxis;
import javafx.scene.control.Button;
import javafx.scene.control.ComboBox;
import javafx.scene.control.DatePicker;
import javafx.scene.control.Label;
import javafx.scene.control.MenuButton;
import javafx.scene.control.TableView;
import javafx.scene.control.TitledPane;
import javafx.scene.layout.StackPane;
import javafx.stage.Stage;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.domain.reports.Report;
import mx.uv.sonimbus.desktop.domain.reports.ReportGateway;
import mx.uv.sonimbus.desktop.domain.reports.ReportPeriod;
import mx.uv.sonimbus.desktop.domain.reports.ReportSnapshot;
import mx.uv.sonimbus.desktop.domain.reports.ReportType;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.navigation.ControllerFactory;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.testfx.api.FxRobot;
import org.testfx.framework.junit5.ApplicationExtension;
import org.testfx.framework.junit5.Start;

@ExtendWith(ApplicationExtension.class)
class ReportsControllerTest {

    private static final UUID GROUP = UUID.fromString("33333333-3333-4333-8333-333333333333");
    private static final LocalDate FIRST = LocalDate.of(2026, 11, 21);
    private static final LocalDate LAST = FIRST.plusDays(1);
    private final ReportGateway gateway = mock(ReportGateway.class);
    private Parent root;

    @Start
    void start(Stage stage) throws IOException {
        FXMLLoader loader = new FXMLLoader(getClass().getResource("/mx/uv/sonimbus/desktop/ui/reports/reports.fxml"));
        loader.setControllerFactory(new ControllerFactory()
                .register(ReportGateway.class, gateway)
                .register(CoreApi.class, mock(CoreApi.class))
                .register(BackgroundTasks.class, new BackgroundTasks(Runnable::run, Runnable::run)));
        root = loader.load();
        ReportsController controller = loader.getController();
        controller.setParameters(new ReportsController.Params(GROUP));
        stage.setScene(new Scene(root, 1100, 720));
        stage.show();
    }

    @Test
    void rendersResultsAndInvalidatesTheExportWhenFiltersChange(FxRobot robot) throws Exception {
        ReportPeriod period = new ReportPeriod(FIRST, LAST);
        Report report = new Report.Messages(period, ZoneId.of("America/Mexico_City"), null,
                List.of(new Report.Day(FIRST, Report.Coverage.NONE, null),
                        new Report.Day(LAST, Report.Coverage.FULL, 0L)), 0L);
        when(gateway.query(GROUP, ReportType.MESSAGES, period))
                .thenReturn(new ReportSnapshot(GROUP, ReportType.MESSAGES, report, "snapshot"));

        robot.interact(() -> query(FIRST, LAST));

        verify(gateway).query(GROUP, ReportType.MESSAGES, period);
        TableView<?> table = (TableView<?>) root.lookup("#reportTable");
        assertEquals(List.of(List.of("21/11/2026", "Sin cobertura", "—"),
                List.of("22/11/2026", "Cobertura completa", "0"),
                List.of("Total", "—", "0")), List.copyOf(table.getItems()));
        robot.interact(() -> ((TitledPane) root.lookup("#chartSection")).setExpanded(true));
        assertInstanceOf(BarChart.class, ((StackPane) root.lookup("#chartPane")).getChildren().getFirst());
        MenuButton export = (MenuButton) root.lookup("#exportMenuButton");
        assertFalse(export.isDisabled());

        robot.interact(() -> ((DatePicker) root.lookup("#endDatePicker")).setValue(LAST.plusDays(1)));
        assertTrue(export.isDisabled());
        assertTrue(table.getItems().isEmpty());
    }

    @Test
    void invalidDateRangeDoesNotSendARequest(FxRobot robot) {
        robot.interact(() -> query(FIRST, FIRST.plusDays(31)));

        verifyNoInteractions(gateway);
        assertTrue(((Label) root.lookup("#errorLabel")).getText().contains("1 a 31 días"));
        assertTrue(root.lookup("#exportMenuButton").isDisabled());
    }

    @Test
    void anEndDateBeforeTheStartShowsAnOrderError(FxRobot robot) {
        robot.interact(() -> query(LAST, FIRST));

        verifyNoInteractions(gateway);
        assertEquals("La fecha «Hasta» debe ser igual o posterior a «Desde».",
                ((Label) root.lookup("#errorLabel")).getText());
    }

    @Test
    void queryButtonSitsOnTheDateFieldBaseline(FxRobot robot) {
        robot.interact(() -> {
            root.applyCss();
            root.layout();
            var date = root.lookup("#endDatePicker");
            var query = root.lookup("#queryButton");
            assertEquals(date.localToScene(date.getLayoutBounds()).getMaxY(),
                    query.localToScene(query.getLayoutBounds()).getMaxY(), 1.0);
        });
    }

    @Test
    void todayPresetReplacesTypedDatesAndExplainsAnUnobservedTaskCutoff(FxRobot robot) throws Exception {
        LocalDate today = LocalDate.now();
        ReportPeriod period = new ReportPeriod(today, today);
        Report report = new Report.Tasks(period, ZoneId.of("America/Mexico_City"),
                Report.Coverage.NONE, null, null, null);
        when(gateway.query(GROUP, ReportType.TASKS, period))
                .thenReturn(new ReportSnapshot(GROUP, ReportType.TASKS, report, "snapshot"));

        robot.interact(() -> {
            root.getScene().getWindow().setWidth(520);
            ((ComboBox<?>) root.lookup("#reportTypeCombo")).getSelectionModel().select(2);
            ((DatePicker) root.lookup("#endDatePicker")).getEditor().setText("35/11/2026");
            ((Button) root.lookup("#todayButton")).fire();
            ((Button) root.lookup("#queryButton")).fire();
        });

        verify(gateway).query(GROUP, ReportType.TASKS, period);
        assertTrue(((Label) root.lookup("#reportDetailsLabel")).getText().contains("primer registro"));
        assertFalse(root.lookup("#reportTable").isVisible());
        assertFalse(root.lookup("#exportMenuButton").isDisabled());
    }

    @Test
    void participationUsesReadableColumnsAndSeparatedChartCategories(FxRobot robot) throws Exception {
        ReportPeriod period = new ReportPeriod(FIRST, LAST);
        var totals = new Report.Activity(16, 2, 5);
        Report report = new Report.Participation(period, ZoneId.of("America/Mexico_City"),
                Report.Coverage.PARTIAL, Instant.parse("2026-11-21T06:00:00Z"),
                Instant.parse("2026-11-22T12:00:00Z"), List.of(), 0L, totals);
        when(gateway.query(GROUP, ReportType.PARTICIPATION, period))
                .thenReturn(new ReportSnapshot(GROUP, ReportType.PARTICIPATION, report, "snapshot"));

        robot.interact(() -> {
            root.getScene().getWindow().setWidth(548);
            ((ComboBox<?>) root.lookup("#reportTypeCombo")).getSelectionModel().select(1);
            ((DatePicker) root.lookup("#startDatePicker")).setValue(FIRST);
            ((DatePicker) root.lookup("#endDatePicker")).setValue(LAST);
            ((Button) root.lookup("#queryButton")).fire();
            ((TitledPane) root.lookup("#chartSection")).setExpanded(true);
            root.applyCss();
            root.layout();
            var chart = (BarChart<?, ?>) ((StackPane) root.lookup("#chartPane")).getChildren().getFirst();
            var axis = (CategoryAxis) chart.getXAxis();
            assertTrue(axis.getDisplayPosition("Tareas creadas") - axis.getDisplayPosition("Mensajes") > 85);
            assertTrue(axis.getDisplayPosition("Cambios de estado") - axis.getDisplayPosition("Tareas creadas") > 85);
            var table = (TableView<?>) root.lookup("#reportTable");
            assertTrue(table.getColumns().stream().skip(1).allMatch(column -> column.getWidth() >= 74));
            assertTrue(table.getHeight() >= 62 + table.getItems().size() * table.getFixedCellSize());
        });
    }

    @Test
    void invalidTypedDateCanLoseFocusWithoutSendingARequest(FxRobot robot) {
        robot.interact(() -> {
            ((ComboBox<?>) root.lookup("#reportTypeCombo")).getSelectionModel().select(0);
            DatePicker start = (DatePicker) root.lookup("#startDatePicker");
            start.setValue(FIRST);
            start.getEditor().setText("31/02/2026");
            start.commitValue();
            ((DatePicker) root.lookup("#endDatePicker")).setValue(LAST);
            ((Button) root.lookup("#queryButton")).fire();
        });

        verifyNoInteractions(gateway);
        assertTrue(((Label) root.lookup("#errorLabel")).getText().contains("dd/mm/aaaa"));
    }

    private void query(LocalDate start, LocalDate end) {
        ((ComboBox<?>) root.lookup("#reportTypeCombo")).getSelectionModel().select(0);
        ((DatePicker) root.lookup("#startDatePicker")).setValue(start);
        ((DatePicker) root.lookup("#endDatePicker")).setValue(end);
        ((Button) root.lookup("#queryButton")).fire();
    }
}
