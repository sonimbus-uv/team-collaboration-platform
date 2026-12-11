package mx.uv.sonimbus.desktop.ui.common;

import java.util.Objects;
import javafx.geometry.Pos;
import javafx.scene.Node;
import javafx.scene.Scene;
import javafx.scene.control.Alert;
import javafx.scene.control.Button;
import javafx.scene.control.ButtonBar;
import javafx.scene.control.ButtonType;
import javafx.scene.control.Dialog;
import javafx.scene.control.Hyperlink;
import javafx.scene.control.Label;
import javafx.scene.control.Tooltip;
import javafx.scene.input.Clipboard;
import javafx.scene.input.ClipboardContent;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Priority;
import javafx.scene.layout.VBox;
import javafx.scene.paint.Color;
import javafx.stage.Modality;
import javafx.stage.Stage;
import javafx.stage.StageStyle;
import javafx.stage.Window;

public final class Dialogs {

    private static final String THEME = "/mx/uv/sonimbus/desktop/css/theme.css";

    private Dialogs() {
    }

    public static void showError(Node owner, String message) {
        Alert alert = new Alert(Alert.AlertType.ERROR, message, ButtonType.OK);
        prepare(alert, owner, "Error", null);
        alert.showAndWait();
    }

    public static void showInfo(Node owner, String title, String message) {
        Alert alert = new Alert(Alert.AlertType.INFORMATION, message, ButtonType.OK);
        prepare(alert, owner, title, null);
        alert.show();
    }

    public static boolean confirm(Node owner, String title, String message, String action) {
        ButtonType accept = new ButtonType(action, ButtonBar.ButtonData.OK_DONE);
        ButtonType cancel = new ButtonType("Cancelar", ButtonBar.ButtonData.CANCEL_CLOSE);
        Alert alert = new Alert(Alert.AlertType.CONFIRMATION, message, accept, cancel);
        prepare(alert, owner, title, null);
        ((Button) alert.getDialogPane().lookupButton(accept)).setDefaultButton(false);
        ((Button) alert.getDialogPane().lookupButton(cancel)).setDefaultButton(true);
        return alert.showAndWait().filter(accept::equals).isPresent();
    }

    public static void showInvitationCode(Node owner, String code) {
        Stage dialog = new Stage(StageStyle.TRANSPARENT);
        dialog.initOwner(owner.getScene().getWindow());
        dialog.initModality(Modality.WINDOW_MODAL);
        dialog.setTitle("Invitar al grupo");
        dialog.setResizable(false);

        Label title = new Label(dialog.getTitle());
        title.getStyleClass().add("invitation-title");
        title.setMaxWidth(Double.MAX_VALUE);
        HBox.setHgrow(title, Priority.ALWAYS);
        Button close = new Button("×");
        close.setId("invitationCloseButton");
        close.getStyleClass().add("invitation-close");
        close.setAccessibleText("Cerrar invitación");
        close.setCancelButton(true);
        close.setOnAction(event -> dialog.close());
        HBox header = new HBox(12, title, close);
        header.setAlignment(Pos.CENTER_LEFT);

        Label hint = new Label("Comparte el código con quien quieras invitar. Caduca en 7 días.");
        hint.setWrapText(true);
        Label status = new Label();
        status.getStyleClass().add("hint-text");
        Hyperlink copy = new Hyperlink(code);
        copy.setId("invitationCode");
        copy.getStyleClass().add("invitation-code");
        copy.setAccessibleText("Copiar código de invitación " + code);
        copy.setTooltip(new Tooltip("Copiar código"));
        copy.setOnAction(event -> {
            ClipboardContent content = new ClipboardContent();
            content.putString(code);
            boolean copied = Clipboard.getSystemClipboard().setContent(content);
            status.setText(copied ? "Código copiado" : "No se pudo copiar el código");
        });
        HBox codeRow = new HBox(6, new Label("Código de invitación ·"), copy);
        codeRow.setAlignment(Pos.CENTER_LEFT);

        Button done = new Button("Listo");
        done.setId("invitationDoneButton");
        done.getStyleClass().add("button-primary");
        done.setDefaultButton(true);
        done.setOnAction(event -> dialog.close());
        HBox actions = new HBox(12, done, status);
        actions.setAlignment(Pos.CENTER_LEFT);

        VBox card = new VBox(12, header, hint, codeRow, actions);
        card.getStyleClass().add("invitation-dialog");
        owner.getScene().getRoot().getStyleClass().stream()
                .filter(style -> style.startsWith("theme-"))
                .forEach(card.getStyleClass()::add);
        Scene scene = new Scene(card, Color.TRANSPARENT);
        scene.getStylesheets().add(Objects.requireNonNull(Dialogs.class.getResource(THEME)).toExternalForm());
        dialog.setScene(scene);
        dialog.setOnShown(event -> done.requestFocus());
        dialog.show();
    }

    private static void prepare(Dialog<?> dialog, Node owner, String title, String header) {
        Window window = owner.getScene() == null ? null : owner.getScene().getWindow();
        if (window != null) {
            dialog.initOwner(window);
        }
        dialog.setTitle(title);
        dialog.setHeaderText(header);
        dialog.getDialogPane().getStylesheets().add(
                Objects.requireNonNull(Dialogs.class.getResource(THEME)).toExternalForm());
        dialog.getDialogPane().getStyleClass().add("dialog-root");
    }
}
