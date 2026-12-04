package mx.uv.sonimbus.desktop.ui.common;

import java.util.Optional;
import java.util.function.Consumer;
import java.util.function.Function;
import javafx.fxml.FXML;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.control.TextField;
import javafx.scene.layout.HBox;
import javafx.stage.Window;

public final class TextFormDialogController {

    public record Copy(String title, String description, String fieldLabel, String hint, String submitLabel) {}

    private static final String FIELD_INVALID = "field-invalid";

    private final BackgroundTasks tasks;
    private Consumer<String> submit;

    @FXML private Label titleLabel;
    @FXML private Label descriptionLabel;
    @FXML private Label fieldLabel;
    @FXML private Label hintLabel;
    @FXML private HBox errorBox;
    @FXML private Label errorLabel;
    @FXML private TextField inputField;
    @FXML private Button submitButton;

    public TextFormDialogController(BackgroundTasks tasks) {
        this.tasks = tasks;
    }

    @FXML
    private void initialize() {
        fieldLabel.setLabelFor(inputField);
        inputField.textProperty().addListener((obs, previous, current) -> {
            inputField.getStyleClass().remove(FIELD_INVALID);
            AlertBox.hide(errorBox);
        });
    }

    public void configure(Copy copy, Consumer<String> submit) {
        titleLabel.setText(copy.title());
        descriptionLabel.setText(copy.description());
        fieldLabel.setText(copy.fieldLabel());
        inputField.setAccessibleText(copy.fieldLabel());
        hintLabel.setText(copy.hint());
        inputField.setAccessibleHelp(copy.hint());
        AlertBox.setShown(hintLabel, !copy.hint().isBlank());
        submitButton.setText(copy.submitLabel());
        this.submit = submit;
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
        BusyButton.setBusy(submitButton, true, busyText);
        tasks.run(action, result -> {
            dialog.hide();
            onSuccess.accept(result);
        }, error -> {
            if (dialog.isShowing()) {
                inputField.setDisable(false);
                BusyButton.setBusy(submitButton, false, null);
                errorMessage.apply(error).ifPresentOrElse(this::showError, dialog::hide);
            }
        });
    }

    @FXML
    private void onSubmit() {
        submit.accept(inputField.getText());
    }

    @FXML
    private void onCancel() {
        inputField.getScene().getWindow().hide();
    }
}
