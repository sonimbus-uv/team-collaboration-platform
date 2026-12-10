package mx.uv.sonimbus.desktop.ui.groups;

import java.time.Instant;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;
import javafx.beans.property.ReadOnlyObjectWrapper;
import javafx.beans.property.ReadOnlyStringWrapper;
import javafx.fxml.FXML;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.control.TableCell;
import javafx.scene.control.TableColumn;
import javafx.scene.control.TableView;
import javafx.scene.control.Tooltip;
import javafx.scene.layout.HBox;
import javafx.scene.layout.VBox;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.CoreApi.GroupBan;
import mx.uv.sonimbus.desktop.ui.common.AlertBox;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.common.CoreMessages;

public final class GroupModerationController {

    private record ModerationView(List<GroupBan> bans, Map<String, String> memberNames) {}

    private static final DateTimeFormatter DATE = DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm")
            .withZone(ZoneId.systemDefault());

    private final CoreApi core;
    private final BackgroundTasks tasks;
    private Map<String, String> memberNames = Map.of();
    private String groupId;
    private boolean busy;
    private boolean closed;

    @FXML private VBox moderationPane;
    @FXML private Label blockedCountLabel;
    @FXML private Label blockedPlaceholder;
    @FXML private Button refreshBansButton;
    @FXML private HBox moderationNoticeBox;
    @FXML private Label moderationNoticeIcon;
    @FXML private Label moderationNoticeLabel;
    @FXML private TableView<GroupBan> blockedTable;
    @FXML private TableColumn<GroupBan, String> blockedMemberColumn;
    @FXML private TableColumn<GroupBan, String> blockedDateColumn;
    @FXML private TableColumn<GroupBan, String> blockedByColumn;
    @FXML private TableColumn<GroupBan, GroupBan> blockedActionsColumn;

    public GroupModerationController(CoreApi core, BackgroundTasks tasks) {
        this.core = core;
        this.tasks = tasks;
    }

    @FXML
    private void initialize() {
        blockedMemberColumn.setCellValueFactory(cell -> new ReadOnlyStringWrapper(bannedName(cell.getValue())));
        blockedDateColumn.setCellValueFactory(cell -> new ReadOnlyStringWrapper(banDate(cell.getValue())));
        blockedByColumn.setCellValueFactory(cell -> new ReadOnlyStringWrapper(
                memberNames.getOrDefault(cell.getValue().bannedBy(), shortName(cell.getValue().bannedBy()))));
        blockedActionsColumn.setCellValueFactory(cell -> new ReadOnlyObjectWrapper<>(cell.getValue()));
        blockedActionsColumn.setCellFactory(column -> new TableCell<>() {
            private final Button unblock = new Button("Desbloquear");
            {
                unblock.getStyleClass().addAll("button-secondary", "button-compact");
                unblock.setOnAction(event -> unblock(getItem()));
            }

            @Override
            protected void updateItem(GroupBan ban, boolean empty) {
                super.updateItem(ban, empty);
                if (empty || ban == null) {
                    setGraphic(null);
                    setTooltip(null);
                    return;
                }
                unblock.setAccessibleText("Desbloquear a " + bannedName(ban));
                setTooltip(ban.reason() == null || ban.reason().isBlank() ? null : new Tooltip(ban.reason()));
                setGraphic(unblock);
            }
        });
        moderationPane.sceneProperty().addListener((observable, previous, scene) -> {
            if (scene != null) {
                closed = false;
            } else if (previous != null) {
                closed = true;
            }
        });
        setBusy(false);
    }

    void load(String groupId) {
        this.groupId = groupId;
        onRefreshBans();
    }

    @FXML
    private void onRefreshBans() {
        if (groupId == null || busy) {
            return;
        }
        String selectedGroup = groupId;
        AlertBox.hide(moderationNoticeBox);
        blockedPlaceholder.setText("Cargando bloqueos…");
        setBusy(true);
        tasks.run(() -> {
            List<GroupBan> bans = core.listGroupBans(selectedGroup);
            Map<String, String> names = bans.isEmpty() ? Map.of() : core.listGroupMembers(selectedGroup).stream()
                    .filter(member -> member.displayName() != null && !member.displayName().isBlank())
                    .collect(Collectors.toMap(CoreApi.GroupMember::userId, CoreApi.GroupMember::displayName));
            return new ModerationView(bans, names);
        }, result -> {
            setBusy(false);
            memberNames = result.memberNames();
            blockedTable.getItems().setAll(result.bans());
            blockedPlaceholder.setText("No hay miembros bloqueados");
            updateCount();
        }, error -> {
            blockedTable.getItems().clear();
            blockedPlaceholder.setText("No se pudo consultar la lista de bloqueos");
            updateCount();
            showError(error);
        });
    }

    private void unblock(GroupBan ban) {
        if (groupId == null || ban == null || busy || closed) {
            return;
        }
        String selectedGroup = groupId;
        AlertBox.hide(moderationNoticeBox);
        setBusy(true);
        tasks.run(() -> {
            core.unbanMember(selectedGroup, ban.userId());
            return null;
        }, ignored -> {
            setBusy(false);
            blockedTable.getItems().removeIf(row -> row.userId().equals(ban.userId()));
            updateCount();
            AlertBox.show(moderationNoticeBox, moderationNoticeIcon, moderationNoticeLabel, AlertBox.Kind.SUCCESS,
                    bannedName(ban) + " puede volver a unirse con una invitación.");
        }, this::showError);
    }

    private void setBusy(boolean busy) {
        this.busy = busy;
        refreshBansButton.setDisable(groupId == null || busy);
        blockedTable.setDisable(busy);
    }

    private void showError(Throwable error) {
        setBusy(false);
        AlertBox.show(moderationNoticeBox, moderationNoticeIcon, moderationNoticeLabel, AlertBox.Kind.ERROR,
                CoreMessages.forError(error));
    }

    private void updateCount() {
        blockedCountLabel.setText("BLOQUEADOS (" + blockedTable.getItems().size() + ")");
    }

    private static String bannedName(GroupBan ban) {
        return ban.displayName() == null || ban.displayName().isBlank() ? shortName(ban.userId()) : ban.displayName();
    }

    private static String shortName(String id) {
        return "Miembro " + id.substring(0, Math.min(8, id.length()));
    }

    private static String banDate(GroupBan ban) {
        if (ban.createdAt() == null) {
            return "—";
        }
        try {
            return DATE.format(Instant.parse(ban.createdAt()));
        } catch (DateTimeParseException invalid) {
            return ban.createdAt();
        }
    }
}
