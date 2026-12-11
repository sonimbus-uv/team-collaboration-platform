package mx.uv.sonimbus.desktop.ui.common;

import java.time.LocalDate;
import java.util.Objects;
import java.util.Optional;
import java.util.function.Consumer;
import java.util.function.Function;
import java.util.function.Supplier;
import javafx.fxml.FXML;
import javafx.scene.control.Button;
import javafx.scene.control.DateCell;
import javafx.scene.control.DatePicker;
import javafx.scene.control.Label;
import javafx.scene.control.TextArea;
import javafx.scene.control.TextField;
import javafx.scene.control.TextFormatter;
import javafx.scene.control.TextInputControl;
import javafx.scene.layout.HBox;
import javafx.scene.layout.VBox;
import javafx.stage.Window;

public final class TextFormDialogController {

    public record Copy(String title, String description, String fieldLabel, String hint, String submitLabel) {}

    public record Input(String text, String description) {}

    public record DatedInput(Input fields, LocalDate date) {}

    public record FieldLimits(int text, int description) {}

    public record DatedForm(Copy copy, FieldLimits limits, String dateLabel, DatedInput initial) {}

    private static final String FIELD_INVALID = "field-invalid";

    private final BackgroundTasks tasks;
    private Consumer<Input> submit;
    private boolean multiline;

    @FXML private Label titleLabel;
    @FXML private Label descriptionLabel;
    @FXML private Label fieldLabel;
    @FXML private Label hintLabel;
    @FXML private VBox inputBox;
    @FXML private HBox errorBox;
    @FXML private Label errorLabel;
    @FXML private TextField inputField;
    @FXML private VBox optionalDescriptionBox;
    @FXML private Label optionalDescriptionLabel;
    @FXML private TextArea optionalDescriptionField;
    @FXML private VBox dateBox;
    @FXML private Label dateLabel;
    @FXML private DatePicker datePicker;
    @FXML private Button clearDateButton;
    @FXML private Button submitButton;

    public TextFormDialogController(BackgroundTasks tasks) {
        this.tasks = tasks;
    }

    @FXML
    private void initialize() {
        fieldLabel.setLabelFor(inputField);
        optionalDescriptionLabel.setLabelFor(optionalDescriptionField);
        dateLabel.setLabelFor(datePicker);
        clearDateButton.disableProperty().bind(datePicker.valueProperty().isNull().or(datePicker.disabledProperty()));
        inputField.textProperty().addListener((obs, previous, current) -> {
            inputField.getStyleClass().remove(FIELD_INVALID);
            AlertBox.hide(errorBox);
        });
        optionalDescriptionField.textProperty().addListener((obs, previous, current) -> {
            optionalDescriptionField.getStyleClass().remove(FIELD_INVALID);
            AlertBox.hide(errorBox);
        });
    }

    public void configure(Copy copy, Consumer<String> submit) {
        titleLabel.setText(copy.title());
        descriptionLabel.setText(copy.description());
        AlertBox.setShown(descriptionLabel, !copy.description().isBlank());
        fieldLabel.setText(copy.fieldLabel());
        inputField.setAccessibleText(copy.fieldLabel());
        hintLabel.setText(copy.hint());
        inputField.setAccessibleHelp(copy.hint());
        AlertBox.setShown(hintLabel, !copy.hint().isBlank());
        submitButton.setText(copy.submitLabel());
        this.submit = input -> submit.accept(input.text());
    }

    public void configureWithDescription(Copy copy, int maxText, int maxDescription, Consumer<Input> submit) {
        configure(copy, ignored -> { });
        AlertBox.setShown(optionalDescriptionBox, true);
        inputField.setTextFormatter(limit(maxText));
        optionalDescriptionField.setTextFormatter(limit(maxDescription));
        this.submit = submit;
    }

    public void configureConfirmation(Copy copy, Runnable confirm) {
        configure(copy, ignored -> confirm.run());
        AlertBox.setShown(inputBox, false);
        submitButton.setDefaultButton(false);
        submitButton.getStyleClass().remove("button-primary");
        submitButton.getStyleClass().add("button-danger");
    }

    public void configureDated(DatedForm spec, Supplier<LocalDate> earliestDate, Consumer<DatedInput> submit) {
        configureWithDescription(spec.copy(), spec.limits().text(), spec.limits().description(), input -> {
            LocalDate date = datePicker.getValue();
            if (date != null && !Objects.equals(date, spec.initial().date()) && date.isBefore(earliestDate.get())) {
                showError("Selecciona la fecha de hoy o una posterior.");
                datePicker.requestFocus();
                return;
            }
            submit.accept(new DatedInput(input, date));
        });
        setInitialInput(spec.initial().fields());
        dateLabel.setText(spec.dateLabel());
        datePicker.setAccessibleText(spec.dateLabel());
        datePicker.setValue(spec.initial().date());
        datePicker.setDayCellFactory(picker -> new DateCell() {
            @Override
            public void updateItem(LocalDate date, boolean empty) {
                super.updateItem(date, empty);
                setDisable(!empty && date != null && date.isBefore(earliestDate.get()));
            }
        });
        AlertBox.setShown(dateBox, true);
    }

    public void setInitialInput(Input initial) {
        inputField.setText(initial.text());
        optionalDescriptionField.setText(initial.description() == null ? "" : initial.description());
    }

    public void configureMultiline(Copy copy, String initial, int maxLength, Consumer<String> submit) {
        configure(copy, submit);
        multiline = true;
        AlertBox.setShown(inputBox, false);
        AlertBox.setShown(optionalDescriptionBox, true);
        optionalDescriptionLabel.setText(copy.fieldLabel());
        optionalDescriptionField.setAccessibleText(copy.fieldLabel());
        optionalDescriptionField.setAccessibleHelp(copy.hint());
        optionalDescriptionField.setTextFormatter(limit(maxLength));
        optionalDescriptionField.setText(initial);
    }

    private static TextFormatter<String> limit(int maximum) {
        return new TextFormatter<>(change -> change.getControlNewText().length() <= maximum ? change : null);
    }

    public void showError(String message) {
        errorLabel.setText(message);
        AlertBox.setShown(errorBox, true);
        inputField.getScene().getWindow().sizeToScene();

        if (multiline || inputBox.isVisible()) {
            TextInputControl field = multiline ? optionalDescriptionField : inputField;
            if (!field.getStyleClass().contains(FIELD_INVALID)) {
                field.getStyleClass().add(FIELD_INVALID);
            }
            field.requestFocus();
        }
    }

    public <T> void runSubmission(String busyText, BackgroundTasks.Work<T> action,
            Consumer<T> onSuccess, Function<Throwable, Optional<String>> errorMessage) {
        Window dialog = inputField.getScene().getWindow();
        AlertBox.hide(errorBox);
        inputField.setDisable(true);
        optionalDescriptionField.setDisable(true);
        datePicker.setDisable(true);
        BusyButton.setBusy(submitButton, true, busyText);
        tasks.run(action, result -> {
            dialog.hide();
            onSuccess.accept(result);
        }, error -> {
            Optional<String> message = errorMessage.apply(error);
            if (dialog.isShowing()) {
                inputField.setDisable(false);
                optionalDescriptionField.setDisable(false);
                datePicker.setDisable(false);
                BusyButton.setBusy(submitButton, false, null);
                message.ifPresentOrElse(this::showError, dialog::hide);
            }
        });
    }

    @FXML
    private void onSubmit() {
        submit.accept(multiline
                ? new Input(optionalDescriptionField.getText(), "")
                : new Input(inputField.getText(), optionalDescriptionField.getText().strip()));
    }

    @FXML
    private void onClearDate() {
        datePicker.setValue(null);
    }

    @FXML
    private void onCancel() {
        inputField.getScene().getWindow().hide();
    }
}
