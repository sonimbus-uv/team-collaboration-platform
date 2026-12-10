package mx.uv.sonimbus.desktop.ui.common;

import java.util.Optional;
import java.util.function.Consumer;
import java.util.function.Function;
import javafx.fxml.FXML;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.control.TextArea;
import javafx.scene.control.TextField;
import javafx.scene.control.TextFormatter;
import javafx.scene.layout.HBox;
import javafx.scene.layout.VBox;
import javafx.stage.Window;

public final class TextFormDialogController {

    public record Copy(String title, String description, String fieldLabel, String hint, String submitLabel) {}

    public record Input(String text, String description) {}

    private static final String FIELD_INVALID = "field-invalid";

    private final BackgroundTasks tasks;
    private Consumer<Input> submit;

    @FXML private Label titleLabel;
    @FXML private Label descriptionLabel;
    @FXML private Label fieldLabel;
    @FXML private Label hintLabel;
    @FXML private HBox errorBox;
    @FXML private Label errorLabel;
    @FXML private TextField inputField;
    @FXML private VBox optionalDescriptionBox;
    @FXML private Label optionalDescriptionLabel;
    @FXML private TextArea optionalDescriptionField;
    @FXML private Button submitButton;

    public TextFormDialogController(BackgroundTasks tasks) {
        this.tasks = tasks;
    }

    @FXML
    private void initialize() {
        fieldLabel.setLabelFor(inputField);
        optionalDescriptionLabel.setLabelFor(optionalDescriptionField);
        inputField.textProperty().addListener((obs, previous, current) -> {
            inputField.getStyleClass().remove(FIELD_INVALID);
            AlertBox.hide(errorBox);
        });
        optionalDescriptionField.textProperty().addListener((obs, previous, current) -> AlertBox.hide(errorBox));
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

    private static TextFormatter<String> limit(int maximum) {
        return new TextFormatter<>(change -> change.getControlNewText().length() <= maximum ? change : null);
    }

    public void showError(String message) {
        if (!inputField.getStyleClass().contains(FIELD_INVALID)) {
            inputField.getStyleClass().add(FIELD_INVALID);
        }
        errorLabel.setText(message);
        AlertBox.setShown(errorBox, true);
        inputField.getScene().getWindow().sizeToScene();
        inputField.requestFocus();
    }

    public <T> void runSubmission(String busyText, BackgroundTasks.Work<T> action,
            Consumer<T> onSuccess, Function<Throwable, Optional<String>> errorMessage) {
        Window dialog = inputField.getScene().getWindow();
        AlertBox.hide(errorBox);
        inputField.setDisable(true);
        optionalDescriptionField.setDisable(true);
        BusyButton.setBusy(submitButton, true, busyText);
        tasks.run(action, result -> {
            dialog.hide();
            onSuccess.accept(result);
        }, error -> {
            if (dialog.isShowing()) {
                inputField.setDisable(false);
                optionalDescriptionField.setDisable(false);
                BusyButton.setBusy(submitButton, false, null);
                errorMessage.apply(error).ifPresentOrElse(this::showError, dialog::hide);
            }
        });
    }

    @FXML
    private void onSubmit() {
        submit.accept(new Input(inputField.getText(), optionalDescriptionField.getText().strip()));
    }

    @FXML
    private void onCancel() {
        inputField.getScene().getWindow().hide();
    }
}
