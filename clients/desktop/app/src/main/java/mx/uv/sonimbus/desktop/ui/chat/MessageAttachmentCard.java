package mx.uv.sonimbus.desktop.ui.chat;

import java.util.Locale;
import javafx.geometry.Pos;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.control.Tooltip;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Priority;
import javafx.scene.layout.VBox;
import mx.uv.sonimbus.desktop.data.core.CoreApi.SharedAttachment;

final class MessageAttachmentCard extends HBox {

    private final Label format = new Label();
    private final Label filename = new Label();
    private final Label size = new Label();
    private final Button download = new Button("Descargar");

    MessageAttachmentCard(Runnable onDownload) {
        super(12);
        setAlignment(Pos.CENTER_LEFT);
        setMaxWidth(500);
        getStyleClass().add("message-attachment");
        format.getStyleClass().add("message-attachment-format");
        filename.getStyleClass().add("message-attachment-name");
        filename.setMinWidth(0);
        size.getStyleClass().add("message-attachment-size");
        download.getStyleClass().addAll("button-secondary", "button-compact");
        download.setMinWidth(USE_PREF_SIZE);
        download.setOnAction(event -> onDownload.run());

        VBox details = new VBox(3, filename, size);
        details.setMinWidth(0);
        HBox.setHgrow(details, Priority.ALWAYS);
        getChildren().addAll(format, details, download);
    }

    void show(SharedAttachment attachment) {
        String name = attachment == null ? "Archivo adjunto" : attachment.filename();
        format.setText(attachment == null ? "ARCHIVO" : fileType(name, attachment.mediaType()));
        filename.setText(name);
        filename.setTooltip(attachment == null ? null : new Tooltip(name));
        size.setText(attachment == null ? "" : formatSize(attachment.sizeBytes()));
        size.setVisible(attachment != null);
        size.setManaged(attachment != null);
        download.setAccessibleText("Descargar " + name);
    }

    static String fileType(String filename, String mediaType) {
        if ("image/jpeg".equals(mediaType)) {
            return "JPEG";
        }
        if ("application/pdf".equals(mediaType)) {
            return "PDF";
        }
        int dot = filename.lastIndexOf('.');
        String extension = dot < 0 ? "" : filename.substring(dot + 1);
        return extension.matches("[a-zA-Z0-9]{1,5}") ? extension.toUpperCase(Locale.ROOT) : "ARCHIVO";
    }

    private static String formatSize(long bytes) {
        if (bytes < 1024) {
            return bytes + " B";
        }
        if (bytes < 1024L * 1024) {
            return String.format(Locale.getDefault(), "%.1f KB", bytes / 1024.0);
        }
        return String.format(Locale.getDefault(), "%.1f MB", bytes / (1024.0 * 1024));
    }
}
