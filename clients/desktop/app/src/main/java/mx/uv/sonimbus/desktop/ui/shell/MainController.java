package mx.uv.sonimbus.desktop.ui.shell;

import java.text.Normalizer;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import javafx.css.PseudoClass;
import javafx.fxml.FXML;
import javafx.scene.Node;
import javafx.scene.Parent;
import javafx.scene.control.Button;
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
    private static final PseudoClass WIDE_WELCOME = PseudoClass.getPseudoClass("wide");
    private static final System.Logger LOG = System.getLogger(MainController.class.getName());
    private static final Pattern CHANNEL_NAME = Pattern.compile("[A-Za-zÀ-ÖØ-öø-ÿĀ-ſ0-9() -]{1,80}");
    private static final String CHANNEL_NAME_HINT =
            "Letras, números, espacios, guiones y paréntesis (máx. 80).";
    private static final String CHANNEL_NAME_ERROR = "Revisa el nombre del canal (1–80 caracteres).";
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
    private boolean canInviteMembers;
    private final Set<String> pendingInvitationGroups = new HashSet<>();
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
    @FXML private ChannelList textChannelsList;
    @FXML private Button createVoiceChannelButton;
    @FXML private ChannelList voiceChannelsList;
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
        textChannelsList.configure(new ChannelList.Actions(
                this::openTextChannel, this::canManage, this::editChannel, this::deleteChannel));
        voiceChannelsList.configure(new ChannelList.Actions(
                this::openVoiceChannel, this::canManage, this::editChannel, this::deleteChannel));
        groupsList.getSelectionModel().selectedItemProperty().addListener((obs, old, group) -> {
            if (group != null && (currentGroup == null || !group.id().equals(currentGroup.id()))) {
                selectGroup(group, null);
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
        resetGroupPermissions();
        textChannelsList.setChannels(List.of());
        voiceChannelsList.setChannels(List.of());
        showGroupActions(group);
        resetContent();
        loadChannels(group, selectChannelId);
        loadGroupPermissions(group);
    }

    private void resetGroupPermissions() {
        canManageChannels = false;
        canInviteMembers = false;
    }

    private void loadGroupPermissions(Group group) {
        if (group.archivedAt() != null) {
            return;
        }
        tasks.run(() -> core.listGroupRoles(group.id()), roles -> {
            if (currentGroup != null && group.id().equals(currentGroup.id())
                    && Objects.equals(group.role(), currentGroup.role())) {
                roles.stream().filter(role -> role.role().equals(group.role())).findFirst().ifPresent(role -> {
                    canManageChannels = role.allows("manage_channels");
                    canInviteMembers = role.allows("invite_members");
                    showGroupActions(currentGroup);
                });
            }
        }, error -> LOG.log(System.Logger.Level.DEBUG, "No se pudieron consultar los permisos del grupo", error));
    }

    private void loadChannels(Group group, String selectChannelId) {
        tasks.run(() -> core.listChannels(group.id()), channels -> {
            if (currentGroup == null || !currentGroup.id().equals(group.id())) {
                return;
            }
            List<Channel> text = channels.stream().filter(Channel::isText).toList();
            textChannelsList.setChannels(text);
            voiceChannelsList.setChannels(channels.stream().filter(c -> !c.isText()).toList());
            if (!overlays.isEmpty()) {
                return;
            }
            text.stream()
                    .filter(c -> selectChannelId == null ? "general".equals(c.name()) : c.id().equals(selectChannelId))
                    .findFirst()
                    .or(() -> selectChannelId == null ? text.stream().findFirst() : Optional.empty())
                    .filter(channel -> !displaying(channel))
                    .ifPresent(this::openTextChannel);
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
        setContentVisible(inviteButton, writable && canInviteMembers);
        inviteButton.setDisable(selected && pendingInvitationGroups.contains(group.id()));
        setContentVisible(createTextChannelButton, writable && canManageChannels);
        setContentVisible(createVoiceChannelButton, writable && canManageChannels);
        groupSettingsButton.setDisable(!selected);
        reportsButton.setDisable(!selected || !group.isAdmin());
        if (selected) {
            groupNameLabel.setText(group.name());
            groupNameLabel.setTooltip(new Tooltip(group.name()));
            groupInitialsLabel.setText(Initials.of(group.name()));
        }
        textChannelsList.refreshPermissions();
        voiceChannelsList.refreshPermissions();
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
        if (group == null || group.archivedAt() != null || !canInviteMembers
                || !pendingInvitationGroups.add(group.id())) {
            return;
        }
        inviteButton.setDisable(true);
        tasks.run(() -> core.createInvitation(group.id()), invitation -> {
            if (finishInvitation(group)) {
                Dialogs.showInvitationCode(inviteButton, invitation.code());
            }
        }, error -> {
            if (finishInvitation(group)) {
                showError(error);
            }
        });
    }

    private boolean finishInvitation(Group group) {
        pendingInvitationGroups.remove(group.id());
        if (currentGroup == null || !currentGroup.id().equals(group.id())) {
            return false;
        }
        inviteButton.setDisable(false);
        return inviteButton.isVisible() && inviteButton.getScene() != null;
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
            resetGroupPermissions();
            loadGroupPermissions(group);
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
        textChannelsList.setChannels(List.of());
        voiceChannelsList.setChannels(List.of());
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
                CHANNEL_NAME_HINT, "Guardar cambios");
        var initial = new TextFormDialogController.Input(channel.name(), channel.description());
        var limits = new TextFormDialogController.FieldLimits(80, 500);
        viewManager.showTextFormWithDescription(copy, limits, initial, (form, input) -> {
            String name = normalizeChannelName(input.text());
            if (!CHANNEL_NAME.matcher(name).matches()) {
                form.showError(CHANNEL_NAME_ERROR);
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
        (updated.isText() ? textChannelsList : voiceChannelsList).replace(updated);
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
        if (!canManage(channel)) {
            return;
        }
        var copy = new TextFormDialogController.Copy("Eliminar canal",
                "El canal «" + channel.name() + "» y su historial dejarán de estar disponibles.", "", "", "Eliminar");
        viewManager.showTextConfirmation(copy, form -> {
            if (!canManage(channel)) {
                form.showError("Ya no tienes permiso para eliminar este canal.");
                return;
            }
            form.runSubmission("Eliminando…", () -> {
                core.deleteChannel(channel);
                return channel;
            }, this::removeChannel, this::formError);
        });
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
        (channel.isText() ? textChannelsList : voiceChannelsList).remove(channel);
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
                CHANNEL_NAME_HINT,
                "Nombre del canal",
                "",
                "Crear canal");
        viewManager.showTextForm(copy, (form, input) -> {
            String name = normalizeChannelName(input);
            if (!CHANNEL_NAME.matcher(name).matches()) {
                form.showError(CHANNEL_NAME_ERROR);
                return;
            }
            form.runSubmission("Creando…", () -> core.createChannel(group.id(), name, type),
                    channel -> loadChannels(group, channel.isText() ? channel.id() : null),
                    this::formError);
        });
    }

    private static String normalizeChannelName(String name) {
        return Normalizer.normalize(name.strip(), Normalizer.Form.NFC);
    }

    private void openTextChannel(Channel channel) {
        if (!displaying(channel)) {
            openTextChannel(channel, null);
        }
    }

    private void openTextChannel(Channel channel, String messageId) {
        Group group = currentGroup;
        if (group == null) {
            return;
        }
        viewManager.showContent(View.TEXT_CHANNEL,
                new TextChannelParams(group, channel, messageId, this::channelAccessLost));
        selectDisplayedChannel(channel);
        setSectionHeader("# " + channel.name(), group.name());
    }

    private void openVoiceChannel(Channel channel) {
        Group group = currentGroup;
        if (group == null || displaying(channel)) {
            return;
        }
        callChannelName = channel.name();
        callGroupId = group.id();
        viewManager.showContent(View.VOICE_CHANNEL, new VoiceChannelParams(group, channel, this::channelAccessLost));
        selectDisplayedChannel(channel);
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
        List<Channel> channels = textChannelsList.channels();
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
        selectDisplayedChannel(null);
        showingVoiceChannel = view == View.VOICE_CHANNEL;
        updateCallButton();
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
        selectDisplayedChannel(null);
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

    private void selectDisplayedChannel(Channel channel) {
        displayedChannel = channel;
        textChannelsList.select(channel);
        voiceChannelsList.select(channel);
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

}
