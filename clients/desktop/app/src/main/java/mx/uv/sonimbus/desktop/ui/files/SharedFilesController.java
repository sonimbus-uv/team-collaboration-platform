package mx.uv.sonimbus.desktop.ui.files;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.nio.file.Files;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;
import javafx.beans.property.ReadOnlyStringWrapper;
import javafx.fxml.FXML;
import javafx.scene.Node;
import javafx.scene.control.Button;
import javafx.scene.control.ComboBox;
import javafx.scene.control.Label;
import javafx.scene.control.ScrollPane;
import javafx.scene.control.TableColumn;
import javafx.scene.control.TableView;
import javafx.scene.control.TextField;
import javafx.scene.control.ToggleButton;
import javafx.scene.control.ToggleGroup;
import javafx.scene.image.Image;
import javafx.scene.image.ImageView;
import javafx.scene.layout.TilePane;
import javafx.scene.layout.VBox;
import javafx.stage.FileChooser;
import mx.uv.sonimbus.desktop.data.core.Channel;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.CoreApi.SharedAttachment;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.common.CoreMessages;
import mx.uv.sonimbus.desktop.ui.common.Dialogs;
import mx.uv.sonimbus.desktop.ui.navigation.Parameterized;

public class SharedFilesController implements Parameterized<SharedFilesController.Params> {

    public record Params(String groupId, List<Channel> channels, Consumer<SharedAttachment> openMessage) {
    }

    private static final String ALL_CHANNELS = "Todos los canales";
    private static final String ALL_TYPES = "Todos";
    private static final String ALL_DATES = "Cualquier fecha";
    private static final Map<String, String> MEDIA_TYPES = Map.of(
            "PNG", "image/png", "JPEG", "image/jpeg", "WebP", "image/webp",
            "PDF", "application/pdf", "CSV", "text/csv", "TXT", "text/plain", "ZIP", "application/zip");
    private static final DateTimeFormatter DATE = DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm")
            .withZone(ZoneOffset.UTC);

    private final CoreApi core;
    private final BackgroundTasks tasks;
    private Params params;
    private String cursor;
    private SharedAttachment selected;
    private int request;
    private boolean clearing;

    @FXML private TextField searchField;
    @FXML private ComboBox<String> typeCombo;
    @FXML private ComboBox<String> dateCombo;
    @FXML private ComboBox<String> channelCombo;
    @FXML private ToggleGroup viewModeGroup;
    @FXML private ToggleButton listViewToggle;
    @FXML private ToggleButton gridViewToggle;
    @FXML private TableView<SharedAttachment> filesTable;
    @FXML private TableColumn<SharedAttachment, String> nameColumn;
    @FXML private TableColumn<SharedAttachment, String> typeColumn;
    @FXML private TableColumn<SharedAttachment, String> channelColumn;
    @FXML private TableColumn<SharedAttachment, String> authorColumn;
    @FXML private TableColumn<SharedAttachment, String> dateColumn;
    @FXML private TableColumn<SharedAttachment, String> sizeColumn;
    @FXML private ScrollPane filesGridScroll;
    @FXML private TilePane filesGridPane;
    @FXML private Label filesCountLabel;
    @FXML private Button loadMoreButton;
    @FXML private VBox previewPane;
    @FXML private Label previewTypeLabel;
    @FXML private ImageView previewImageView;
    @FXML private Label previewNameLabel;
    @FXML private Label previewDetailsLabel;
    @FXML private VBox emptyStateBox;

    public SharedFilesController(CoreApi core, BackgroundTasks tasks) {
        this.core = core;
        this.tasks = tasks;
    }

    @FXML
    private void initialize() {
        typeCombo.getItems().setAll(ALL_TYPES, "PNG", "JPEG", "WebP", "PDF", "CSV", "TXT", "ZIP");
        nameColumn.setCellValueFactory(cell -> text(cell.getValue().filename()));
        typeColumn.setCellValueFactory(cell -> text(cell.getValue().mediaType()));
        channelColumn.setCellValueFactory(cell -> text(channelName(cell.getValue().channelId())));
        authorColumn.setCellValueFactory(cell -> text(authorName(cell.getValue())));
        dateColumn.setCellValueFactory(cell -> text(shareDate(cell.getValue())));
        sizeColumn.setCellValueFactory(cell -> text(cell.getValue().sizeBytes() + " bytes"));
        filesTable.getSelectionModel().selectedItemProperty().addListener((observable, old, file) -> {
            if (file == null) {
                onClosePreview();
            } else {
                showPreview(file);
            }
        });
    }

    @Override
    public Class<Params> parametersType() {
        return Params.class;
    }

    @Override
    public void setParameters(Params params) {
        this.params = params;
        channelCombo.getItems().setAll(ALL_CHANNELS);
        params.channels().stream().map(Channel::name).forEach(channelCombo.getItems()::add);
        onClearFilters();
    }

    @FXML
    private void onApplyFilters() {
        if (params != null && !clearing) {
            load(true);
        }
    }

    @FXML
    private void onViewModeChanged() {
        if (viewModeGroup.getSelectedToggle() == null) {
            viewModeGroup.selectToggle(listViewToggle);
        }
        boolean grid = gridViewToggle.isSelected();
        display(filesGridScroll, grid);
        display(filesTable, !grid);
    }

    @FXML
    private void onLoadMore() {
        if (cursor != null) {
            load(false);
        }
    }

    @FXML
    private void onClearFilters() {
        clearing = true;
        searchField.clear();
        channelCombo.setValue(ALL_CHANNELS);
        typeCombo.setValue(ALL_TYPES);
        dateCombo.setValue(ALL_DATES);
        clearing = false;
        onApplyFilters();
    }

    private void load(boolean reset) {
        int currentRequest = ++request;
        if (reset) {
            cursor = null;
            filesTable.getItems().clear();
            filesGridPane.getChildren().clear();
            onClosePreview();
        }
        display(emptyStateBox, false);
        loadMoreButton.setDisable(true);

        Map<String, String> filters = filters();
        String before = cursor;
        tasks.run(() -> core.sharedAttachments(params.groupId(), filters, before), page -> {
            if (currentRequest != request) {
                return;
            }
            cursor = page.nextCursor();
            filesTable.getItems().addAll(page.data());
            page.data().forEach(file -> {
                Button tile = new Button(file.filename());
                tile.setOnAction(event -> showPreview(file));
                filesGridPane.getChildren().add(tile);
            });
            filesCountLabel.setText(filesTable.getItems().size() + " archivos");
            display(emptyStateBox, filesTable.getItems().isEmpty() && cursor == null);
            loadMoreButton.setDisable(cursor == null);
        }, error -> {
            if (currentRequest == request && filesTable.getScene() != null) {
                loadMoreButton.setDisable(cursor == null);
                showError(error);
            }
        });
    }

    private Map<String, String> filters() {
        var filters = new LinkedHashMap<String, String>();
        String filename = searchField.getText().strip();
        if (!filename.isEmpty()) {
            filters.put("filename", filename);
        }
        String mediaType = MEDIA_TYPES.get(typeCombo.getValue());
        if (mediaType != null) {
            filters.put("media_type", mediaType);
        }
        params.channels().stream().filter(channel -> channel.name().equals(channelCombo.getValue()))
                .findFirst().ifPresent(channel -> filters.put("channel_id", channel.id()));

        int days = switch (dateCombo.getValue()) {
            case "Últimos 7 días" -> 7;
            case "Últimos 30 días" -> 30;
            default -> 0;
        };
        if (days > 0) {
            filters.put("from", LocalDate.now(ZoneOffset.UTC).minusDays(days - 1).toString());
        }
        return filters;
    }

    private void showPreview(SharedAttachment file) {
        selected = file;
        previewImageView.setImage(null);
        previewTypeLabel.setText(file.mediaType());
        previewNameLabel.setText(file.filename());
        previewDetailsLabel.setText(channelName(file.channelId()) + " · " + authorName(file) + "\n"
                + shareDate(file) + " UTC · " + file.sizeBytes() + " bytes");
        display(previewPane, true);
        if (file.mediaType().startsWith("image/")) {
            tasks.run(() -> core.downloadFile(file.fileId()), image -> {
                if (selected == file) {
                    Image preview = new Image(new ByteArrayInputStream(image.contents()), 278, 198, true, true);
                    if (!preview.isError()) {
                        previewImageView.setImage(preview);
                    }
                }
            }, error -> {
                if (selected == file) {
                    previewTypeLabel.setText("Vista previa no disponible");
                }
            });
        }
    }

    @FXML
    private void onDownload() {
        SharedAttachment file = selected;
        if (file == null) return;
        tasks.run(() -> core.downloadFile(file.fileId()), download -> {
            if (filesTable.getScene() == null) return;
            FileChooser chooser = new FileChooser();
            chooser.setTitle("Guardar archivo");
            chooser.setInitialFileName(download.filename());
            File target = chooser.showSaveDialog(filesTable.getScene().getWindow());
            if (target != null) {
                tasks.run(() -> Files.write(target.toPath(), download.contents()), path -> { }, this::showError);
            }
        }, this::showError);
    }

    @FXML
    private void onGoToMessage() {
        if (selected != null) {
            params.openMessage().accept(selected);
        }
    }

    @FXML
    private void onClosePreview() {
        selected = null;
        previewImageView.setImage(null);
        display(previewPane, false);
    }

    private void showError(Throwable error) {
        Dialogs.showError(filesTable, CoreMessages.forError(error));
    }

    private String channelName(String id) {
        if (params == null) return "Canal";
        return params.channels().stream().filter(channel -> channel.id().equals(id))
                .findFirst().map(Channel::name).orElse("Canal");
    }

    private static String authorName(SharedAttachment file) {
        return file.authorName() == null ? "Usuario" : file.authorName();
    }

    private static String shareDate(SharedAttachment file) {
        return DATE.format(Instant.parse(file.sharedAt()));
    }

    private static void display(Node node, boolean visible) {
        node.setVisible(visible);
        node.setManaged(visible);
    }

    private static ReadOnlyStringWrapper text(String value) {
        return new ReadOnlyStringWrapper(value);
    }
}
