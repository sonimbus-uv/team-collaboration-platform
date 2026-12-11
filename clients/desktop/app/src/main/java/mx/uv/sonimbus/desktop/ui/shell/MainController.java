package mx.uv.sonimbus.desktop.ui.shell;

import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import javafx.beans.binding.Bindings;
import javafx.css.PseudoClass;
import javafx.fxml.FXML;
import javafx.scene.Node;
import javafx.scene.Parent;
import javafx.scene.control.Button;
import javafx.scene.control.ContextMenu;
import javafx.scene.control.Label;
import javafx.scene.control.ListCell;
import javafx.scene.control.ListView;
import javafx.scene.control.MenuButton;
import javafx.scene.control.MenuItem;
import javafx.scene.control.ScrollPane;
import javafx.scene.control.Separator;
import javafx.scene.control.Tooltip;
import javafx.scene.layout.BorderPane;
import javafx.scene.layout.ColumnConstraints;
import javafx.scene.layout.GridPane;
import javafx.scene.layout.StackPane;
import javafx.scene.shape.SVGPath;
import mx.uv.sonimbus.desktop.data.api.ApiErrorKind;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.core.Channel;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.Group;
import mx.uv.sonimbus.desktop.data.core.Profile;
import mx.uv.sonimbus.desktop.data.realtime.ChannelConnection;
import mx.uv.sonimbus.desktop.data.realtime.RealtimeClient;
import mx.uv.sonimbus.desktop.domain.voice.VoiceListener;
import mx.uv.sonimbus.desktop.domain.voice.VoiceService;
import mx.uv.sonimbus.desktop.domain.voice.VoiceState;
import mx.uv.sonimbus.desktop.ui.chat.TextChannelParams;
import mx.uv.sonimbus.desktop.ui.groups.GroupSettingsController;
import mx.uv.sonimbus.desktop.ui.projects.ProjectsController;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.common.CoreMessages;
import mx.uv.sonimbus.desktop.ui.common.Dialogs;
import mx.uv.sonimbus.desktop.ui.common.Initials;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController;
import mx.uv.sonimbus.desktop.ui.files.SharedFilesController;
import mx.uv.sonimbus.desktop.ui.reports.ReportsController;
import mx.uv.sonimbus.desktop.ui.groups.GroupDialogParams;
import mx.uv.sonimbus.desktop.ui.navigation.ContentHost;
import mx.uv.sonimbus.desktop.ui.navigation.Navigable;
import mx.uv.sonimbus.desktop.ui.navigation.View;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;
import mx.uv.sonimbus.desktop.ui.profile.ProfileParams;
import mx.uv.sonimbus.desktop.ui.voice.VoiceActions;
import mx.uv.sonimbus.desktop.ui.voice.VoiceChannelParams;
import mx.uv.sonimbus.desktop.ui.voice.VoiceMessages;

public class MainController implements Navigable, ContentHost {

    private static final String SELECTED = "selected";
    private static final int MAX_VISIBLE_CHANNELS = 4;
    private static final PseudoClass WIDE_WELCOME = PseudoClass.getPseudoClass("wide");
    private static final System.Logger LOG = System.getLogger(MainController.class.getName());
    static final Pattern CHANNEL_NAME = Pattern.compile("^[a-z0-9-]{1,80}$");
    static final int DISPLAY_NAME_MAX = 100;

    private final CoreApi core;
    private final BackgroundTasks tasks;
    private final VoiceService voice;
    private final VoiceActions voiceActions;
    private final RealtimeClient realtime;
    private final VoiceListener callListener = new VoiceListener() {
        @Override
        public void stateChanged(VoiceState state) {
            MainController.this.tasks.onUi(() -> {
                updateCallButton();
                if (state == VoiceState.REPLACED && !showingVoiceChannel && !detached) {
                    Dialogs.showInfo(groupPanel, "Llamada", VoiceMessages.REPLACED);
                }
            });
        }
    };
    private String callChannelName = "";
    private String callGroupId;
    private boolean checkingMembership;
    private boolean detached;
    private long membershipRevision;
    private ChannelConnection membershipConnection;
    private boolean showingVoiceChannel;
    private ViewManager viewManager;
    private Group currentGroup;
    private boolean groupsLoaded;
    private Channel displayedChannel;
    private boolean canManageChannels;
    private boolean replacingChannel;
    private final LinkedHashMap<View, Parent> overlays = new LinkedHashMap<>();
    private String sectionTitle = "";
    private String sectionSubtitle = "";

    @FXML private ListView<Group> groupsList;
    @FXML private MenuButton addGroupMenuButton;
    @FXML private MenuItem createGroupMenuItem;
    @FXML private MenuItem joinGroupMenuItem;

    @FXML private BorderPane groupPanel;
    @FXML private Label groupInitialsLabel;
    @FXML private Label groupNameLabel;
    @FXML private Button inviteButton;
    @FXML private Button groupSettingsButton;
    @FXML private Button createTextChannelButton;
    @FXML private ListView<Channel> textChannelsList;
    @FXML private Button createVoiceChannelButton;
    @FXML private ListView<Channel> voiceChannelsList;
    @FXML private Button sharedFilesButton;
    @FXML private Button projectsButton;
    @FXML private Button reportsButton;

    @FXML private Label sectionTitleLabel;
    @FXML private Separator sectionTitleSeparator;
    @FXML private Label sectionSubtitleLabel;
    @FXML private Button profileButton;
    @FXML private Button leaveCallButton;
    @FXML private Label profileInitialsLabel;

    @FXML private StackPane contentPane;
    @FXML private StackPane sectionContentPane;
    @FXML private Label emptyStateLabel;
    @FXML private ScrollPane welcomePane;
    @FXML private GridPane welcomeCards;
    @FXML private Node welcomeJoinCard;

    public MainController(CoreApi core, BackgroundTasks tasks, VoiceService voice, VoiceActions voiceActions,
            RealtimeClient realtime) {
        this.core = Objects.requireNonNull(core);
        this.tasks = Objects.requireNonNull(tasks);
        this.voice = Objects.requireNonNull(voice);
        this.voiceActions = Objects.requireNonNull(voiceActions);
        this.realtime = Objects.requireNonNull(realtime);
    }

    @FXML
    private void initialize() {
        welcomePane.viewportBoundsProperty().addListener((observable, previous, current) -> {
            double width = current.getWidth();
            welcomePane.pseudoClassStateChanged(WIDE_WELCOME, width >= 1180);
            if ((width >= 730) != (welcomeCards.getColumnConstraints().size() == 2)) {
                layoutWelcomeCards(width);
            }
        });
        layoutWelcomeCards(0);
        groupsList.setCellFactory(list -> new GroupCell());
        configureChannelList(textChannelsList, true);
        configureChannelList(voiceChannelsList, false);
        groupsList.getSelectionModel().selectedItemProperty().addListener((obs, old, group) -> {
            if (group != null && (currentGroup == null || !group.id().equals(currentGroup.id()))) {
                selectGroup(group, null);
            }
        });
        textChannelsList.getSelectionModel().selectedItemProperty().addListener((obs, old, channel) -> {
            if (channel != null && !replacingChannel) {
                openTextChannel(channel);
            }
        });
        voiceChannelsList.getSelectionModel().selectedItemProperty().addListener((obs, old, channel) -> {
            if (channel != null && !replacingChannel) {
                openVoiceChannel(channel);
            }
        });
        voice.addListener(callListener);
        contentPane.sceneProperty().addListener((obs, old, scene) -> {
            if (scene == null && old != null) {
                detached = true;
                if (membershipConnection != null) {
                    membershipConnection.close();
                }
                voice.removeListener(callListener);
                voiceActions.leave();
            }
        });
        showGroupActions(null);
        tasks.run(core::myAuthProfile, profile -> {
            profile.ifPresentOrElse(this::showProfile, this::askDisplayName);
            loadGroups(null);
        }, this::showInitialLoadError);
    }

    private void layoutWelcomeCards(double width) {
        boolean sideBySide = width >= 730;
        ColumnConstraints firstColumn = new ColumnConstraints();
        firstColumn.setPercentWidth(sideBySide ? 50 : 100);
        welcomeCards.getColumnConstraints().setAll(firstColumn);
        if (sideBySide) {
            ColumnConstraints secondColumn = new ColumnConstraints();
            secondColumn.setPercentWidth(50);
            welcomeCards.getColumnConstraints().add(secondColumn);
        }
        GridPane.setColumnIndex(welcomeJoinCard, sideBySide ? 1 : 0);
        GridPane.setRowIndex(welcomeJoinCard, sideBySide ? 0 : 1);
    }

    private void configureChannelList(ListView<Channel> list, boolean textChannel) {
        list.setCellFactory(view -> new ChannelCell(textChannel));
        list.managedProperty().bind(Bindings.isNotEmpty(list.getItems()));
        list.visibleProperty().bind(list.managedProperty());
        list.prefHeightProperty().bind(Bindings.createDoubleBinding(
                () -> list.getFixedCellSize() * Math.min(list.getItems().size(), MAX_VISIBLE_CHANNELS),
                list.getItems(), list.fixedCellSizeProperty()));
    }


    private void askDisplayName() {
        TextFormDialogController.Copy copy = new TextFormDialogController.Copy(
                "Tu nombre visible", "¿Cómo quieres que te vean los demás en los grupos?",
                "Nombre visible", "", "Guardar");
        viewManager.showTextForm(copy, (form, input) -> {
            String name = input.strip();
            if (name.isEmpty() || name.codePointCount(0, name.length()) > DISPLAY_NAME_MAX) {
                form.showError("El nombre visible debe tener entre 1 y 100 caracteres.");
                return;
            }
            form.runSubmission("Guardando…", () -> core.saveAuthProfile(name, null),
                    this::showProfile, this::formError);
        });
    }

    private void showProfile(Profile profile) {
        profileInitialsLabel.setText(Initials.of(profile.displayName()));
        profileButton.setAccessibleText("Mi perfil, " + profile.displayName());
        Tooltip.install(profileButton, new Tooltip(profile.displayName()));
        if (!detached && membershipConnection == null && profile.userId() != null) {
            membershipConnection = realtime.membership(profile.userId(),
                    () -> tasks.onUi(this::refreshMembership), groupId -> tasks.onUi(() -> {
                        if (!detached) {
                            groupDeleted(groupId);
                        }
                    }));
            if (membershipConnection != null) {
                membershipConnection.connect();
            }
        }
    }


    private void loadGroups(String selectId) {
        long revision = membershipRevision;
        tasks.run(core::listGroups, groups -> {
            if (detached) {
                return;
            }
            if (revision != membershipRevision) {
                loadGroups(selectId);
                return;
            }
            groupsLoaded = true;
            String preferredId = selectId != null ? selectId : currentGroup == null ? null : currentGroup.id();
            groupsList.getItems().setAll(groups);
            if (groups.isEmpty()) {
                if (sectionContentPane.getChildren().contains(emptyStateLabel)) {
                    sectionContentPane.getChildren().setAll(welcomePane);
                }
                return;
            }
            groups.stream()
                    .filter(group -> group.id().equals(preferredId))
                    .findFirst()
                    .or(() -> groups.stream().filter(group -> group.archivedAt() == null).findFirst())
                    .or(() -> groups.stream().findFirst())
                    .ifPresent(groupsList.getSelectionModel()::select);
        }, error -> {
            if (!detached && revision == membershipRevision) {
                if (groupsLoaded) {
                    showError(error);
                } else {
                    showInitialLoadError(error);
                }
            }
        });
    }

    private void showInitialLoadError(Throwable error) {
        if (!detached) {
            formError(error).ifPresent(emptyStateLabel::setText);
        }
    }

    void refreshMembership() {
        if (detached || checkingMembership || groupsList.getItems().isEmpty()) {
            return;
        }
        List<Group> knownGroups = List.copyOf(groupsList.getItems());
        long revision = membershipRevision;
        checkingMembership = true;
        tasks.run(core::listGroups, visibleGroups -> {
            checkingMembership = false;
            if (detached) {
                return;
            }
            if (revision != membershipRevision) {
                refreshMembership();
                return;
            }
            Set<String> visibleIds = visibleGroups.stream().map(Group::id).collect(Collectors.toSet());
            knownGroups.stream().map(Group::id).filter(id -> !visibleIds.contains(id))
                    .forEach(this::groupDeleted);
        }, error -> {
            checkingMembership = false;
            LOG.log(System.Logger.Level.DEBUG, "No se pudo actualizar la membresía de los grupos", error);
        });
    }

    private void selectGroup(Group group, String selectChannelId) {
        currentGroup = group;
        canManageChannels = group.isAdmin();
        textChannelsList.getItems().clear();
        voiceChannelsList.getItems().clear();
        showGroupActions(group);
        resetContent();
        loadChannels(group, selectChannelId);
        loadChannelPermission(group);
    }

    private void loadChannelPermission(Group group) {
        if (group.archivedAt() != null) {
            return;
        }
        tasks.run(() -> core.listGroupRoles(group.id()), roles -> {
            if (currentGroup != null && group.id().equals(currentGroup.id())
                    && Objects.equals(group.role(), currentGroup.role())) {
                roles.stream().filter(role -> role.role().equals(group.role())).findFirst().ifPresent(role -> {
                    canManageChannels = role.allows("manage_channels");
                    showGroupActions(currentGroup);
                });
            }
        }, error -> { });
    }

    private void loadChannels(Group group, String selectChannelId) {
        tasks.run(() -> core.listChannels(group.id()), channels -> {
            if (currentGroup == null || !currentGroup.id().equals(group.id())) {
                return;
            }
            List<Channel> text = channels.stream().filter(Channel::isText).toList();
            textChannelsList.getItems().setAll(text);
            voiceChannelsList.getItems().setAll(channels.stream().filter(c -> !c.isText()).toList());
            if (!overlays.isEmpty()) {
                return;
            }
            text.stream()
                    .filter(c -> selectChannelId == null ? "general".equals(c.name()) : c.id().equals(selectChannelId))
                    .findFirst()
                    .or(() -> selectChannelId == null ? text.stream().findFirst() : Optional.empty())
                    .ifPresent(c -> textChannelsList.getSelectionModel().select(c));
        }, error -> {
            if (isAccessLoss(error)) {
                refreshMembership();
            } else if (currentGroup != null && currentGroup.id().equals(group.id())) {
                showError(error);
            }
        });
    }

    private void showGroupActions(Group group) {
        boolean selected = group != null;
        groupPanel.setVisible(selected);
        groupPanel.setManaged(selected);
        boolean writable = selected && group.archivedAt() == null;
        inviteButton.setDisable(!writable || !group.canInvite());
        createTextChannelButton.setDisable(!writable || !canManageChannels);
        createVoiceChannelButton.setDisable(!writable || !canManageChannels);
        groupSettingsButton.setDisable(!selected);
        reportsButton.setDisable(!selected || !group.isAdmin());
        if (selected) {
            groupNameLabel.setText(group.name());
            groupNameLabel.setTooltip(new Tooltip(group.name()));
            groupInitialsLabel.setText(Initials.of(group.name()));
        }
        textChannelsList.refresh();
        voiceChannelsList.refresh();
    }

    @FXML
    private void onCreateGroup() {
        viewManager.showDialog(View.CREATE_GROUP, "Crear grupo", new GroupDialogParams(this::groupAdded));
    }

    @FXML
    private void onJoinGroup() {
        viewManager.showDialog(View.JOIN_GROUP, "Unirse a un grupo", new GroupDialogParams(this::groupAdded));
    }

    private void groupAdded(Group group) {
        membershipRevision++;
        loadGroups(group.id());
    }

    @FXML
    private void onInvite() {
        Group group = currentGroup;
        if (group == null || group.archivedAt() != null || !group.canInvite()) {
            return;
        }
        inviteButton.setDisable(true);
        tasks.run(() -> core.createInvitation(group.id()), invitation -> {
            if (currentGroup == group && inviteButton.getScene() != null) {
                inviteButton.setDisable(false);
                Dialogs.showInvitationCode(inviteButton, invitation.code());
            }
        }, error -> {
            if (currentGroup == group && inviteButton.getScene() != null) {
                inviteButton.setDisable(false);
                showError(error);
            }
        });
    }

    @FXML
    private void onOpenGroupSettings() {
        if (currentGroup != null) {
            viewManager.showContent(View.GROUP_SETTINGS,
                    new GroupSettingsController.Params(currentGroup, this::applyGroupSettings, this::groupDeleted));
        }
    }

    private void applyGroupSettings(Group group) {
        if (currentGroup == null || !currentGroup.id().equals(group.id())) {
            return;
        }
        boolean roleChanged = !Objects.equals(currentGroup.role(), group.role());
        currentGroup = group;
        if (roleChanged) {
            canManageChannels = group.isAdmin();
            loadChannelPermission(group);
        }
        int selectedIndex = groupsList.getSelectionModel().getSelectedIndex();
        if (selectedIndex >= 0 && groupsList.getItems().get(selectedIndex).id().equals(group.id())) {
            groupsList.getItems().set(selectedIndex, group);
        }
        showGroupActions(group);
    }

    private void groupDeleted(String groupId) {
        membershipRevision++;
        if (Objects.equals(callGroupId, groupId)) {
            onLeaveCall();
        }
        boolean wasSelected = currentGroup != null && currentGroup.id().equals(groupId);
        if (wasSelected) {
            groupsList.getSelectionModel().clearSelection();
            currentGroup = null;
        }
        groupsList.getItems().removeIf(group -> group.id().equals(groupId));
        if (!wasSelected) {
            return;
        }
        textChannelsList.getItems().clear();
        voiceChannelsList.getItems().clear();
        showGroupActions(null);
        resetContent();
        groupsList.getSelectionModel().selectFirst();
    }

    private void channelAccessLost(Channel channel) {
        refreshMembership();
        if (currentGroup == null || !currentGroup.id().equals(channel.groupId())) {
            return;
        }
        if (displaying(channel)) {
            resetContent();
        }
        tasks.run(() -> core.listChannels(channel.groupId()), accessible -> {
            if (!detached && accessible.stream().noneMatch(item -> item.id().equals(channel.id()))) {
                removeChannel(channel);
            }
        }, error -> {
            if (isAccessLoss(error)) {
                refreshMembership();
            }
        });
    }

    private static boolean isAccessLoss(Throwable error) {
        return error instanceof ApiException failure && switch (failure.kind()) {
            case NOT_FOUND, FORBIDDEN, BANNED -> true;
            default -> false;
        };
    }

    private boolean canManage(Channel channel) {
        return currentGroup != null && currentGroup.archivedAt() == null && canManageChannels
                && currentGroup.id().equals(channel.groupId());
    }

    private void editChannel(Channel channel) {
        if (!canManage(channel)) {
            return;
        }
        var copy = new TextFormDialogController.Copy("Editar canal", "", "Nombre del canal",
                "Usa minúsculas, números y guiones. Máximo 80 caracteres.", "Guardar cambios");
        var initial = new TextFormDialogController.Input(channel.name(), channel.description());
        viewManager.showTextFormWithDescription(copy, 80, 500, initial, (form, input) -> {
            String name = input.text().strip();
            if (!CHANNEL_NAME.matcher(name).matches()) {
                form.showError("Usa solo minúsculas, números y guiones (máximo 80).");
                return;
            }
            var changes = new HashMap<String, String>();
            if (!name.equals(channel.name())) {
                changes.put("name", name);
            }
            if (!input.description().equals(Objects.toString(channel.description(), ""))) {
                changes.put("description", input.description());
            }
            if (changes.isEmpty()) {
                form.showError("Cambia el nombre o la descripción antes de guardar.");
                return;
            }
            form.runSubmission("Guardando…", () -> core.updateChannel(channel, changes),
                    this::replaceChannel, this::formError);
        });
    }

    private void replaceChannel(Channel updated) {
        if (currentGroup == null || !currentGroup.id().equals(updated.groupId())) {
            return;
        }
        ListView<Channel> list = updated.isText() ? textChannelsList : voiceChannelsList;
        for (int index = 0; index < list.getItems().size(); index++) {
            if (list.getItems().get(index).id().equals(updated.id())) {
                replacingChannel = true;
                try {
                    list.getItems().set(index, updated);
                } finally {
                    replacingChannel = false;
                }
                break;
            }
        }
        if (voice.isCurrentChannel(updated.id())) {
            callChannelName = updated.name();
            updateCallButton();
        }
        if (displaying(updated)) {
            displayedChannel = updated;
            setSectionHeader((updated.isText() ? "# " : "🔊 ") + updated.name(), currentGroup.name());
        }
    }

    private void deleteChannel(Channel channel) {
        if (!canManage(channel) || !Dialogs.confirm(groupPanel, "Eliminar canal",
                "El canal «" + channel.name() + "» y su historial dejarán de estar disponibles.", "Eliminar")) {
            return;
        }
        tasks.run(() -> {
            core.deleteChannel(channel);
            return channel;
        }, this::removeChannel, this::showError);
    }

    private void removeChannel(Channel channel) {
        if (voice.isCurrentChannel(channel.id())) {
            onLeaveCall();
        }
        if (currentGroup == null || !currentGroup.id().equals(channel.groupId())) {
            return;
        }
        if (displaying(channel)) {
            resetContent();
        }
        ListView<Channel> list = channel.isText() ? textChannelsList : voiceChannelsList;
        replacingChannel = true;
        try {
            list.getItems().removeIf(item -> item.id().equals(channel.id()));
        } finally {
            replacingChannel = false;
        }
    }

    private boolean displaying(Channel channel) {
        return displayedChannel != null && displayedChannel.id().equals(channel.id());
    }

    @FXML
    private void onCreateTextChannel() {
        createChannel("text");
    }

    @FXML
    private void onCreateVoiceChannel() {
        createChannel("voice");
    }

    private void createChannel(String type) {
        Group group = currentGroup;
        if (group == null || group.archivedAt() != null || !canManageChannels) {
            return;
        }
        String kind = "text".equals(type) ? "de texto" : "de voz";
        TextFormDialogController.Copy copy = new TextFormDialogController.Copy(
                "Crear canal " + kind,
                "Usa minúsculas, números y guiones. Máximo 80 caracteres.",
                "Nombre del canal",
                "",
                "Crear canal");
        viewManager.showTextForm(copy, (form, input) -> {
            String name = input.strip().toLowerCase(Locale.ROOT).replace(' ', '-');
            if (!CHANNEL_NAME.matcher(name).matches()) {
                form.showError("Usa solo minúsculas, números y guiones (máximo 80).");
                return;
            }
            form.runSubmission("Creando…", () -> core.createChannel(group.id(), name, type),
                    channel -> loadChannels(group, channel.isText() ? channel.id() : null),
                    this::formError);
        });
    }

    private void openTextChannel(Channel channel) {
        openTextChannel(channel, null);
    }

    private void openTextChannel(Channel channel, String messageId) {
        Group group = currentGroup;
        if (group == null) {
            return;
        }
        viewManager.showContent(View.TEXT_CHANNEL,
                new TextChannelParams(group, channel, messageId, this::channelAccessLost));
        displayedChannel = channel;
        setSectionHeader("# " + channel.name(), group.name());
    }

    private void openVoiceChannel(Channel channel) {
        Group group = currentGroup;
        if (group == null) {
            return;
        }
        callChannelName = channel.name();
        callGroupId = group.id();
        viewManager.showContent(View.VOICE_CHANNEL, new VoiceChannelParams(group, channel, this::channelAccessLost));
        displayedChannel = channel;
        setSectionHeader("🔊 " + channel.name(), group.name());
    }

    @FXML
    private void onLeaveCall() {
        callGroupId = null;
        leaveCallButton.setDisable(true);
        voiceActions.leave();
    }

    private void updateCallButton() {
        boolean shown = !showingVoiceChannel && voice.inCall();
        leaveCallButton.setDisable(false);
        leaveCallButton.setText("Salir de la llamada · " + callChannelName);
        setContentVisible(leaveCallButton, shown);
    }

    @FXML
    private void onShowSharedFiles() {
        Group group = currentGroup;
        if (group == null) {
            return;
        }
        List<Channel> channels = List.copyOf(textChannelsList.getItems());
        viewManager.showContent(View.SHARED_FILES,
                new SharedFilesController.Params(group.id(), channels, file ->
                        channels.stream().filter(channel -> channel.id().equals(file.channelId()))
                                .findFirst().ifPresent(channel -> openTextChannel(channel, file.messageId()))));
    }

    @FXML
    private void onShowProjects() {
        if (currentGroup != null) {
            viewManager.showContent(View.PROJECTS, currentGroup);
        }
    }

    @FXML
    private void onShowReports() {
        Group group = currentGroup;
        if (group != null && group.isAdmin()) {
            viewManager.showContent(View.REPORTS, new ReportsController.Params(group.id()));
        }
    }

    @FXML
    private void onShowProfile() {
        if (!returnToOpenOverlay(View.PROFILE)) {
            viewManager.showContent(View.PROFILE, new ProfileParams(this::showProfile));
        }
    }

    @Override
    public void setViewManager(ViewManager viewManager) {
        this.viewManager = viewManager;
    }

    @Override
    public void setContent(View view, Parent content) {
        if (view == View.PROFILE || view == View.NOTIFICATIONS) {
            if (!returnToOpenOverlay(view)) {
                setContentVisible(contentPane.getChildren().getLast(), false);
                overlays.putLast(view, content);
                contentPane.getChildren().add(content);
                updateSectionHeader();
            }
            return;
        }
        closeOverlays();
        sectionContentPane.getChildren().setAll(content);
        displayedChannel = null;
        showingVoiceChannel = view == View.VOICE_CHANNEL;
        updateCallButton();
        if (view != View.TEXT_CHANNEL) {
            textChannelsList.getSelectionModel().clearSelection();
        }
        if (view != View.VOICE_CHANNEL) {
            voiceChannelsList.getSelectionModel().clearSelection();
        }
        switch (view) {
            case TEXT_CHANNEL -> showSectionHeader("Canal de texto", "", null);
            case VOICE_CHANNEL -> showSectionHeader("Canal de voz", "", null);
            case SHARED_FILES -> showSectionHeader("Archivos compartidos",
                    "Archivos enviados en los canales del grupo", sharedFilesButton);
            case GROUP_SETTINGS -> showSectionHeader("Configuración del grupo", "", null);
            case PROJECTS -> showSectionHeader("Proyectos y tareas", "", projectsButton);
            case REPORTS -> showSectionHeader("Reportes", "", reportsButton);
            default -> showSectionHeader("", "", null);
        }
    }

    @Override
    public void clearContent() {
        if (overlays.isEmpty()) {
            resetContent();
        } else {
            closeOverlay();
            profileButton.requestFocus();
        }
    }

    private boolean returnToOpenOverlay(View view) {
        if (!overlays.containsKey(view)) {
            return false;
        }
        while (overlays.lastEntry().getKey() != view) {
            closeOverlay();
        }
        return true;
    }

    private void closeOverlay() {
        contentPane.getChildren().remove(overlays.pollLastEntry().getValue());
        setContentVisible(contentPane.getChildren().getLast(), true);
        updateSectionHeader();
    }

    private void closeOverlays() {
        contentPane.getChildren().removeAll(overlays.values());
        overlays.clear();
        setContentVisible(sectionContentPane, true);
    }

    private static void setContentVisible(Node content, boolean visible) {
        content.setVisible(visible);
        content.setManaged(visible);
    }

    private void resetContent() {
        closeOverlays();
        displayedChannel = null;
        textChannelsList.getSelectionModel().clearSelection();
        voiceChannelsList.getSelectionModel().clearSelection();
        if (currentGroup == null && groupsLoaded && groupsList.getItems().isEmpty()) {
            sectionContentPane.getChildren().setAll(welcomePane);
        } else {
            emptyStateLabel.setText(currentGroup == null ? "Cargando tus grupos…" : "Selecciona un canal para empezar");
            sectionContentPane.getChildren().setAll(emptyStateLabel);
        }
        showingVoiceChannel = false;
        updateCallButton();
        showSectionHeader("", "", null);
    }

    private void showError(Throwable error) {
        formError(error).ifPresent(message -> Dialogs.showError(groupsList, message));
    }

    private Optional<String> formError(Throwable error) {
        if (error instanceof ApiException e && e.kind() == ApiErrorKind.UNAUTHORIZED) {
            return Optional.empty();
        }
        return Optional.of(CoreMessages.forError(error));
    }

    private void showSectionHeader(String title, String subtitle, Button navItem) {
        setSectionHeader(title, subtitle);
        selectNavItem(navItem);
    }

    private void setSectionHeader(String title, String subtitle) {
        sectionTitle = title;
        sectionSubtitle = subtitle;
        updateSectionHeader();
    }

    private void updateSectionHeader() {
        String title = overlays.isEmpty() ? sectionTitle
                : overlays.lastEntry().getKey() == View.NOTIFICATIONS ? "Notificaciones" : "";
        String subtitle = overlays.isEmpty() ? sectionSubtitle : "";
        sectionTitleLabel.setText(title);
        setContentVisible(sectionTitleLabel, !title.isEmpty());
        sectionSubtitleLabel.setText(subtitle);
        boolean hasSubtitle = !subtitle.isEmpty();
        sectionTitleSeparator.setVisible(hasSubtitle);
        sectionTitleSeparator.setManaged(hasSubtitle);
    }

    private void selectNavItem(Button selected) {
        for (Button navItem : new Button[] {sharedFilesButton, projectsButton, reportsButton}) {
            navItem.getStyleClass().remove(SELECTED);
        }
        if (selected != null) {
            selected.getStyleClass().add(SELECTED);
        }
    }

    private static final class GroupCell extends ListCell<Group> {
        private final Label chip = new Label();

        GroupCell() {
            chip.getStyleClass().add("group-chip");
            selectedProperty().addListener((obs, old, selected) -> markSelected(selected));
        }

        @Override
        protected void updateItem(Group group, boolean empty) {
            super.updateItem(group, empty);
            setText(null);
            if (empty || group == null) {
                setGraphic(null);
                setTooltip(null);
                setAccessibleText(null);
                return;
            }
            chip.setText(Initials.of(group.name()));
            markSelected(isSelected());
            setGraphic(chip);
            setTooltip(new Tooltip(group.name()));
            setAccessibleText("Grupo " + group.name());
        }

        private void markSelected(boolean selected) {
            chip.getStyleClass().remove(SELECTED);
            if (selected) {
                chip.getStyleClass().add(SELECTED);
            }
        }
    }

    private final class ChannelCell extends ListCell<Channel> {
        private final StackPane icon = new StackPane();
        private final ContextMenu actions = new ContextMenu();

        ChannelCell(boolean textChannel) {
            MenuItem edit = new MenuItem("Editar canal");
            edit.setOnAction(event -> editChannel(getItem()));
            MenuItem delete = new MenuItem("Eliminar canal");
            delete.setOnAction(event -> deleteChannel(getItem()));
            actions.getItems().setAll(edit, delete);
            icon.getStyleClass().add("sidebar-channel-icon");
            if (textChannel) {
                Label hash = new Label("#");
                hash.getStyleClass().add("sidebar-channel-hash");
                icon.getChildren().add(hash);
            } else {
                SVGPath rings = new SVGPath();
                rings.setContent("M8 1a7 7 0 1 1 0 14a7 7 0 1 1 0-14z M8 4a4 4 0 1 1 0 8a4 4 0 1 1 0-8z");
                rings.getStyleClass().add("sidebar-resource-icon");
                icon.getChildren().add(rings);
            }
        }

        @Override
        protected void updateItem(Channel channel, boolean empty) {
            super.updateItem(channel, empty);
            boolean hasChannel = !empty && channel != null;
            setText(hasChannel ? channel.name() : null);
            setGraphic(hasChannel ? icon : null);
            boolean manageable = hasChannel && canManage(channel);
            setContextMenu(manageable ? actions : null);
            setTooltip(hasChannel ? new Tooltip(manageable ? channel.name() + " · clic derecho para acciones"
                    : channel.name()) : null);
        }
    }
}
