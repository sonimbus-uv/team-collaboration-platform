package mx.uv.sonimbus.desktop.ui.groups;

import java.util.List;
import java.util.HashMap;
import java.util.Locale;
import java.util.Objects;
import java.util.Optional;
import java.util.function.Consumer;
import javafx.beans.property.ReadOnlyStringWrapper;
import javafx.beans.property.ReadOnlyObjectWrapper;
import javafx.fxml.FXML;
import javafx.scene.control.Button;
import javafx.scene.control.Hyperlink;
import javafx.scene.control.Label;
import javafx.scene.control.MenuButton;
import javafx.scene.control.Menu;
import javafx.scene.control.MenuItem;
import javafx.scene.control.SeparatorMenuItem;
import javafx.scene.control.Tab;
import javafx.scene.control.TabPane;
import javafx.scene.control.TableColumn;
import javafx.scene.control.TableCell;
import javafx.scene.control.TableView;
import javafx.scene.control.TextArea;
import javafx.scene.control.TextField;
import javafx.scene.layout.BorderPane;
import javafx.scene.layout.HBox;
import javafx.scene.layout.StackPane;
import javafx.scene.layout.VBox;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.api.ApiErrorKind;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.CoreApi.GroupMember;
import mx.uv.sonimbus.desktop.data.core.Group;
import mx.uv.sonimbus.desktop.ui.common.AlertBox;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.common.CoreMessages;
import mx.uv.sonimbus.desktop.ui.common.Dialogs;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController;
import mx.uv.sonimbus.desktop.ui.navigation.Navigable;
import mx.uv.sonimbus.desktop.ui.navigation.Parameterized;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;

public class GroupSettingsController implements Navigable, Parameterized<GroupSettingsController.Params> {

    public record Params(Group group, Consumer<Group> groupUpdated, Consumer<String> groupDeleted) {
        public Params(Group group, Consumer<Group> groupUpdated) {
            this(group, groupUpdated, ignored -> { });
        }
    }

    private static final int DESCRIPTION_LIMIT = 500;

    private record GroupAccess(Group group, boolean canModerate) {}

    private record Membership(GroupAccess access, List<GroupMember> members) {}

    private enum Role {
        MEMBER("member", "Miembro"),
        MODERATOR("moderator", "Moderador"),
        ADMIN("admin", "Administrador");

        private final String value;
        private final String label;

        Role(String value, String label) {
            this.value = value;
            this.label = label;
        }
    }

    private final CoreApi core;
    private final BackgroundTasks tasks;
    private ViewManager viewManager;
    private Params params;
    private Group currentGroup;
    private List<GroupMember> members = List.of();
    private boolean busy;
    private boolean generalBusy;
    private boolean detailsLoaded;
    private boolean roleVerified;
    private boolean canModerate;
    private boolean closed;

    @FXML private BorderPane settingsPane;
    @FXML private Button backButton;
    @FXML private Button leaveGroupButton;
    @FXML private TabPane settingsTabs;

    @FXML private Tab generalTab;
    @FXML private HBox generalErrorBox;
    @FXML private Label generalNoticeIcon;
    @FXML private Label generalErrorLabel;
    @FXML private TextField groupNameField;
    @FXML private TextArea groupDescriptionArea;
    @FXML private Label groupDescriptionCountLabel;
    @FXML private Button saveButton;
    @FXML private Button discardButton;
    @FXML private VBox dangerZoneBox;
    @FXML private Button deleteGroupButton;

    @FXML private Tab membersTab;
    @FXML private Label membersCountLabel;
    @FXML private TextField memberSearchField;
    @FXML private TableView<GroupMember> membersTable;
    @FXML private TableColumn<GroupMember, String> memberColumn;
    @FXML private TableColumn<GroupMember, String> memberRoleColumn;
    @FXML private TableColumn<GroupMember, GroupMember> memberActionsColumn;
    @FXML private Button refreshMembersButton;
    @FXML private HBox memberNoticeBox;
    @FXML private Label memberNoticeIcon;
    @FXML private Label memberNoticeLabel;
    @FXML private Label membersShownLabel;
    @FXML private Hyperlink showAllMembersLink;

    @FXML private Tab moderationTab;
    @FXML private GroupModerationController groupModerationController;

    @FXML private StackPane deleteConfirmOverlay;
    @FXML private Label deleteTitleLabel;
    @FXML private Label deleteDescriptionLabel;
    @FXML private Label deleteConfirmLabel;
    @FXML private TextField deleteConfirmField;
    @FXML private Button cancelDeleteButton;
    @FXML private Button confirmDeleteButton;

    public GroupSettingsController(CoreApi core, BackgroundTasks tasks) {
        this.core = Objects.requireNonNull(core);
        this.tasks = Objects.requireNonNull(tasks);
    }

    @FXML
    private void initialize() {
        memberColumn.setCellValueFactory(cell -> new ReadOnlyStringWrapper(memberName(cell.getValue())));
        memberRoleColumn.setCellValueFactory(cell -> new ReadOnlyStringWrapper(roleName(cell.getValue().role())));
        memberActionsColumn.setCellValueFactory(cell -> new ReadOnlyObjectWrapper<>(cell.getValue()));
        memberActionsColumn.setCellFactory(column -> new TableCell<>() {
            @Override
            protected void updateItem(GroupMember member, boolean empty) {
                super.updateItem(member, empty);
                setGraphic(empty || member == null ? null : memberActions(member));
            }
        });
        memberSearchField.textProperty().addListener((observable, previous, text) -> onSearchMember());
        groupNameField.textProperty().addListener((observable, previous, text) -> updateGeneralControls());
        groupDescriptionArea.textProperty().addListener((observable, previous, text) -> updateGeneralControls());
        deleteConfirmField.textProperty().addListener((observable, previous, text) -> updateGeneralControls());
        settingsTabs.getSelectionModel().selectedItemProperty().addListener((observable, previous, selected) -> {
            if (selected == membersTab) {
                onRefreshMembers();
            } else if (selected == moderationTab && currentGroup != null) {
                groupModerationController.load(currentGroup.id());
            }
        });
        settingsPane.sceneProperty().addListener((observable, previous, scene) -> {
            if (previous != null && scene == null) {
                closed = true;
            }
        });
        updateRoleControls();
        updateGeneralControls();
    }

    @Override
    public Class<Params> parametersType() {
        return Params.class;
    }

    @Override
    public void setParameters(Params params) {
        this.params = params;
        currentGroup = params.group();
        showGroupDetails();
        generalBusy = true;
        updateGeneralControls();
        updateRoleControls();
        tasks.run(() -> core.getGroup(params.group().id()), group -> finishGeneral(group, null),
                this::showGeneralError);
    }

    @FXML
    private void onRefreshMembers() {
        if (params == null || closed || busy || generalBusy) {
            return;
        }
        String groupId = currentGroup.id();
        roleVerified = false;
        setBusy(true);
        AlertBox.hide(memberNoticeBox);
        tasks.run(() -> new Membership(loadGroupAccess(groupId), core.listGroupMembers(groupId)), result -> {
            if (!closed) {
                applyGroup(result.access());
                members = result.members();
                onSearchMember();
                setBusy(false);
                if (!canChangeRoles() && !canModerate) {
                    String message = currentGroup.archivedAt() != null
                            ? "El grupo está archivado. Los roles se pueden consultar."
                            : "Los administradores del grupo pueden cambiar los roles.";
                    AlertBox.show(memberNoticeBox, memberNoticeIcon, memberNoticeLabel, AlertBox.Kind.INFO, message);
                }
            }
        }, this::showMemberError);
    }

    @FXML
    private void onBackToGroup() {
        viewManager.closeContent();
    }

    @FXML
    private void onLeaveGroup() {
        if (leaveGroupButton.isDisabled() || !Dialogs.confirm(settingsPane, "Abandonar grupo",
                "Dejarás de ver «" + currentGroup.name() + "». Tus mensajes permanecerán.", "Abandonar")) {
            return;
        }
        String groupId = currentGroup.id();
        startGeneral();
        tasks.run(() -> {
            core.leaveGroup(groupId);
            return groupId;
        }, params.groupDeleted(), error -> {
            if (!closed) {
                showGeneralError(error);
                if (isLastAdmin(error)) {
                    showGeneralNotice(AlertBox.Kind.ERROR,
                            "Eres el único administrador. Transfiere el rol a otro miembro o elimina el grupo.");
                }
            }
        });
    }

    private static boolean isLastAdmin(Throwable error) {
        return error instanceof ApiException api
                && api.problemType().filter("/problems/last-admin"::equals).isPresent();
    }

    @FXML
    private void onSaveGeneral() {
        if (saveButton.isDisabled()) {
            return;
        }
        String name = groupNameField.getText().strip();
        String description = groupDescriptionArea.getText().strip();
        if (characterCount(name) < 2 || characterCount(name) > 100
                || characterCount(description) > DESCRIPTION_LIMIT) {
            showGeneralNotice(AlertBox.Kind.ERROR,
                    "El nombre debe tener entre 2 y 100 caracteres y la descripción hasta 500.");
            return;
        }
        var changes = new HashMap<String, String>();
        if (!name.equals(currentGroup.name())) {
            changes.put("name", name);
        }
        if (!description.equals(Objects.toString(currentGroup.description(), ""))) {
            changes.put("description", description);
        }
        String groupId = currentGroup.id();
        startGeneral();
        tasks.run(() -> core.updateGroup(groupId, changes),
                group -> finishGeneral(group, "Cambios guardados."), this::showGeneralError);
    }

    @FXML
    private void onDiscardGeneral() {
        showGroupDetails();
        AlertBox.hide(generalErrorBox);
    }

    @FXML
    private void onDeleteGroup() {
        if (deleteGroupButton.isDisabled()) {
            return;
        }
        deleteConfirmLabel.setText("Escribe «" + currentGroup.name() + "» para confirmar.");
        deleteConfirmField.clear();
        AlertBox.setShown(deleteConfirmOverlay, true);
        deleteConfirmField.requestFocus();
    }

    @FXML
    private void onCancelDelete() {
        AlertBox.setShown(deleteConfirmOverlay, false);
        deleteConfirmField.clear();
    }

    @FXML
    private void onConfirmDelete() {
        if (confirmDeleteButton.isDisabled() || !deleteConfirmOverlay.isVisible()) {
            return;
        }
        String groupId = currentGroup.id();
        String name = deleteConfirmField.getText();
        startGeneral();
        tasks.run(() -> {
            core.deleteGroup(groupId, name);
            return groupId;
        }, params.groupDeleted(), error -> {
            if (!closed) {
                onCancelDelete();
                showGeneralError(error);
                if (error instanceof ApiException failure && failure.kind() == ApiErrorKind.VALIDATION) {
                    showGeneralNotice(AlertBox.Kind.ERROR,
                            "El nombre ya no coincide. Vuelve a abrir la configuración y confirma el nombre actual.");
                }
            }
        });
    }

    private void startGeneral() {
        generalBusy = true;
        AlertBox.hide(generalErrorBox);
        updateGeneralControls();
        updateRoleControls();
    }

    private void finishGeneral(Group group, String notice) {
        if (closed) {
            if (notice != null) {
                params.groupUpdated().accept(group);
            }
            return;
        }
        generalBusy = false;
        detailsLoaded = true;
        currentGroup = group;
        showGroupDetails();
        params.groupUpdated().accept(group);
        if (notice != null) {
            showGeneralNotice(AlertBox.Kind.SUCCESS, notice);
        } else if (group.archivedAt() != null) {
            showGeneralNotice(AlertBox.Kind.INFO, "Grupo archivado. Puedes consultar su historial.");
        }
        updateRoleControls();
        if (settingsTabs.getSelectionModel().getSelectedItem() == membersTab) {
            onRefreshMembers();
        }
    }

    private void showGeneralError(Throwable error) {
        if (!closed) {
            generalBusy = false;
            updateGeneralControls();
            updateRoleControls();
            showGeneralNotice(AlertBox.Kind.ERROR, CoreMessages.forError(error));
            if (settingsTabs.getSelectionModel().getSelectedItem() == membersTab) {
                onRefreshMembers();
            }
        }
    }

    private void showGeneralNotice(AlertBox.Kind kind, String message) {
        AlertBox.show(generalErrorBox, generalNoticeIcon, generalErrorLabel, kind, message);
    }

    private void showGroupDetails() {
        groupNameField.setText(currentGroup.name());
        groupDescriptionArea.setText(Objects.toString(currentGroup.description(), ""));
        updateGeneralControls();
    }

    private boolean hasGeneralChanges() {
        return currentGroup != null && (!groupNameField.getText().strip().equals(currentGroup.name())
                || !groupDescriptionArea.getText().strip().equals(Objects.toString(currentGroup.description(), "")));
    }

    private void updateGeneralControls() {
        boolean admin = currentGroup != null && currentGroup.isAdmin();
        boolean archived = currentGroup != null && currentGroup.archivedAt() != null;
        boolean available = detailsLoaded && !generalBusy && !busy;
        boolean writable = available && admin && !archived;
        groupNameField.setEditable(writable);
        groupDescriptionArea.setEditable(writable);
        groupDescriptionCountLabel.setText(characterCount(groupDescriptionArea.getText()) + " / " + DESCRIPTION_LIMIT);
        saveButton.setDisable(!writable || !hasGeneralChanges());
        discardButton.setDisable(!writable || !hasGeneralChanges());
        AlertBox.setShown(dangerZoneBox, admin);
        deleteGroupButton.setDisable(!available || !admin);
        leaveGroupButton.setDisable(!available);
        deleteConfirmField.setDisable(!available);
        cancelDeleteButton.setDisable(generalBusy);
        confirmDeleteButton.setDisable(!available || !admin
                || !currentGroup.name().equals(deleteConfirmField.getText()));
    }

    private static int characterCount(String text) {
        return text.codePointCount(0, text.length());
    }

    @FXML
    private void onSearchMember() {
        String query = memberSearchField.getText().strip().toLowerCase(Locale.ROOT);
        membersTable.getItems().setAll(members.stream()
                .filter(member -> memberName(member).toLowerCase(Locale.ROOT).contains(query))
                .toList());
        membersCountLabel.setText("MIEMBROS (" + members.size() + ")");
        membersShownLabel.setText("Mostrando " + membersTable.getItems().size() + " de " + members.size());
    }

    @FXML
    private void onShowAllMembers() {
        memberSearchField.clear();
    }


    private MenuButton memberActions(GroupMember member) {
        boolean rolesAction = canChangeRoles();
        boolean moderationAction = mayModerate(member);
        if (!rolesAction && !moderationAction) {
            return null;
        }
        MenuButton menu = new MenuButton("Acciones");
        menu.getStyleClass().addAll("button-secondary", "member-actions-menu");
        menu.setAccessibleText("Acciones para " + memberName(member));
        if (rolesAction) {
            Menu changeRole = new Menu("Cambiar rol");
            for (Role role : Role.values()) {
                MenuItem item = new MenuItem(role.label);
                item.setId("member-role-" + role.value);
                item.setDisable(role.value.equals(member.role()));
                item.setOnAction(event -> changeMemberRole(member, role));
                changeRole.getItems().add(item);
            }
            menu.getItems().add(changeRole);
        }
        if (moderationAction) {
            if (rolesAction) {
                menu.getItems().add(new SeparatorMenuItem());
            }
            MenuItem expel = new MenuItem("Expulsar…");
            expel.setId("member-expel");
            expel.setOnAction(event -> moderateMember(member, false));
            MenuItem ban = new MenuItem("Bloquear…");
            ban.setId("member-ban");
            ban.setOnAction(event -> moderateMember(member, true));
            menu.getItems().addAll(expel, ban);
        }
        return menu;
    }

    private boolean mayModerate(GroupMember member) {
        return roleVerified && canModerate && roleRank(currentGroup.role()) > roleRank(member.role())
                && roleRank(member.role()) >= 0;
    }

    private void moderateMember(GroupMember member, boolean ban) {
        if (!mayModerate(member) || busy || closed) {
            return;
        }
        String groupId = currentGroup.id();
        String name = memberName(member);
        String action = ban ? "Bloquear" : "Expulsar";
        String details = ban ? " perderá acceso al grupo y no podrá volver con una invitación mientras siga el bloqueo."
                : " perderá acceso al grupo. Podrá volver con una invitación.";
        var copy = new TextFormDialogController.Copy(action + " a " + name, name + details,
                "Motivo (opcional)", "Hasta 500 caracteres", action);
        viewManager.showTextForm(copy, (form, input) -> {
            String reason = input.strip();
            if (reason.codePointCount(0, reason.length()) > 500) {
                form.showError("El motivo admite hasta 500 caracteres.");
                return;
            }
            form.runSubmission(ban ? "Bloqueando…" : "Expulsando…", () -> {
                if (ban) {
                    core.banMember(groupId, member.userId(), reason);
                } else {
                    core.expelMember(groupId, member.userId(), reason);
                }
                return null;
            }, ignored -> {
                if (!closed) {
                    members = members.stream().filter(row -> !row.userId().equals(member.userId())).toList();
                    onSearchMember();
                    AlertBox.show(memberNoticeBox, memberNoticeIcon, memberNoticeLabel, AlertBox.Kind.SUCCESS,
                            name + (ban ? " quedó fuera del grupo con un bloqueo activo." : " fue expulsado del grupo."));
                }
            }, error -> Optional.of(CoreMessages.forError(error)));
        });
    }

    private void changeMemberRole(GroupMember member, Role role) {
        if (!canChangeRoles() || busy || closed) {
            return;
        }
        String groupId = currentGroup.id();
        setBusy(true);
        AlertBox.hide(memberNoticeBox);
        tasks.run(() -> core.changeMemberRole(groupId, member.userId(), role.value), updated -> {
            if (!closed) {
                members = members.stream().map(existing -> existing.userId().equals(updated.userId())
                        ? new GroupMember(updated.userId(), existing.displayName(), updated.role()) : existing).toList();
                onSearchMember();
                AlertBox.show(memberNoticeBox, memberNoticeIcon, memberNoticeLabel, AlertBox.Kind.SUCCESS,
                        memberName(updated) + " ahora tiene el rol " + roleName(updated.role()) + ".");
            }
            roleVerified = false;
            tasks.run(() -> loadGroupAccess(groupId), access -> {
                applyGroup(access);
                setBusy(false);
            }, error -> {
                setBusy(false);
                if (!closed) {
                    AlertBox.show(memberNoticeBox, memberNoticeIcon, memberNoticeLabel, AlertBox.Kind.INFO,
                            "El rol se guardó. Pulsa Actualizar para verificar tus permisos.");
                }
            });
        }, this::showMemberError);
    }

    private GroupAccess loadGroupAccess(String groupId) throws ApiException {
        Group group = core.getGroup(groupId);
        boolean allowed = core.listGroupRoles(groupId).stream().filter(role -> role.role().equals(group.role()))
                .anyMatch(role -> role.allows("moderate"));
        return new GroupAccess(group, allowed);
    }

    private void applyGroup(GroupAccess access) {
        boolean refreshDetails = !hasGeneralChanges();
        currentGroup = access.group();
        detailsLoaded = true;
        if (refreshDetails) {
            showGroupDetails();
        }
        canModerate = access.canModerate();
        roleVerified = true;
        params.groupUpdated().accept(currentGroup);
    }

    private boolean canChangeRoles() {
        return roleVerified && currentGroup != null && currentGroup.isAdmin() && currentGroup.archivedAt() == null;
    }

    private void setBusy(boolean busy) {
        this.busy = busy;
        if (!closed) {
            updateRoleControls();
            updateGeneralControls();
        }
    }

    private void updateRoleControls() {
        refreshMembersButton.setDisable(params == null || busy || generalBusy);
        memberActionsColumn.setVisible(canChangeRoles() || (roleVerified && canModerate));
        membersTable.setDisable(busy);
        membersTable.refresh();
    }

    private void showMemberError(Throwable error) {
        if (closed) {
            return;
        }
        setBusy(false);
        AlertBox.show(memberNoticeBox, memberNoticeIcon, memberNoticeLabel, AlertBox.Kind.ERROR, isLastAdmin(error)
                ? "El grupo debe conservar al menos un administrador." : CoreMessages.forError(error));
    }

    private static String memberName(GroupMember member) {
        if (member.displayName() != null && !member.displayName().isBlank()) {
            return member.displayName();
        }
        return "Miembro " + member.userId().substring(0, Math.min(8, member.userId().length()));
    }

    private static String roleName(String value) {
        for (Role role : Role.values()) {
            if (role.value.equals(value)) {
                return role.label;
            }
        }
        return "Sin rol disponible";
    }

    private static int roleRank(String value) {
        for (Role role : Role.values()) {
            if (role.value.equals(value)) {
                return role.ordinal();
            }
        }
        return -1;
    }

    @Override
    public void setViewManager(ViewManager viewManager) {
        this.viewManager = viewManager;
    }
}
