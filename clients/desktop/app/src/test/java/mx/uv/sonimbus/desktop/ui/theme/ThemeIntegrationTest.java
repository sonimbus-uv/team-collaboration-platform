package mx.uv.sonimbus.desktop.ui.theme;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.spy;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import javafx.application.Platform;
import javafx.css.PseudoClass;
import javafx.event.Event;
import javafx.scene.Node;
import javafx.scene.Parent;
import javafx.scene.Scene;
import javafx.scene.control.Button;
import javafx.scene.control.ComboBox;
import javafx.scene.control.ContextMenu;
import javafx.scene.control.DateCell;
import javafx.scene.control.DatePicker;
import javafx.scene.control.Hyperlink;
import javafx.scene.control.Label;
import javafx.scene.control.Labeled;
import javafx.scene.control.ListCell;
import javafx.scene.control.ListView;
import javafx.scene.control.MenuButton;
import javafx.scene.control.Menu;
import javafx.scene.control.MenuItem;
import javafx.scene.control.ScrollPane;
import javafx.scene.control.Tab;
import javafx.scene.control.TabPane;
import javafx.scene.control.TableView;
import javafx.scene.control.TextInputControl;
import javafx.scene.image.ImageView;
import javafx.scene.image.WritableImage;
import javafx.scene.input.Clipboard;
import javafx.scene.input.ContextMenuEvent;
import javafx.scene.input.KeyCode;
import javafx.scene.input.KeyEvent;
import javafx.scene.input.PickResult;
import javafx.scene.layout.Region;
import javafx.scene.paint.Color;
import javafx.scene.text.Text;
import javafx.stage.PopupWindow;
import javafx.stage.Stage;
import javafx.stage.Window;

import mx.uv.sonimbus.desktop.data.api.ApiErrorKind;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.api.auth.AuthApi;
import mx.uv.sonimbus.desktop.data.api.auth.password.HttpPasswordGateway;
import mx.uv.sonimbus.desktop.data.api.auth.registration.HttpRegistrationGateway;
import mx.uv.sonimbus.desktop.data.api.auth.session.HttpAuthenticationGateway;
import mx.uv.sonimbus.desktop.domain.google.GoogleService;
import mx.uv.sonimbus.desktop.domain.password.PasswordService;
import mx.uv.sonimbus.desktop.domain.registration.RegistrationService;
import mx.uv.sonimbus.desktop.domain.reports.ReportGateway;
import mx.uv.sonimbus.desktop.domain.session.SessionService;
import mx.uv.sonimbus.desktop.ui.auth.common.AuthMessages;
import mx.uv.sonimbus.desktop.ui.auth.registration.VerifyAccountParams;
import mx.uv.sonimbus.desktop.data.core.Channel;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.Group;
import mx.uv.sonimbus.desktop.data.core.Invitation;
import mx.uv.sonimbus.desktop.data.core.Message;
import mx.uv.sonimbus.desktop.data.core.MessagePage;
import mx.uv.sonimbus.desktop.data.core.Profile;
import mx.uv.sonimbus.desktop.data.realtime.ChannelConnection;
import mx.uv.sonimbus.desktop.data.realtime.RealtimeClient;
import mx.uv.sonimbus.desktop.domain.voice.VoiceService;
import mx.uv.sonimbus.desktop.ui.voice.VoiceActions;
import mx.uv.sonimbus.desktop.domain.outbox.OutboxService;
import mx.uv.sonimbus.desktop.domain.outbox.OutboxStore;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.chat.TextChannelParams;
import mx.uv.sonimbus.desktop.ui.groups.GroupSettingsController;
import mx.uv.sonimbus.desktop.ui.navigation.ControllerFactory;
import mx.uv.sonimbus.desktop.ui.navigation.View;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;
import mx.uv.sonimbus.desktop.ui.shell.ChannelList;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.testfx.api.FxRobot;
import org.testfx.framework.junit5.ApplicationExtension;
import org.testfx.framework.junit5.Start;
import org.testfx.util.WaitForAsyncUtils;

import java.awt.image.BufferedImage;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import java.util.prefs.Preferences;

import javax.imageio.ImageIO;

@ExtendWith(ApplicationExtension.class)
class ThemeIntegrationTest {

    private Stage stage;
    private ThemeManager themes;
    private ViewManager views;
    private Preferences preferences;
    private SessionService session;
    private final AuthApi authApi = mock(AuthApi.class);
    private final CoreApi core = mock(CoreApi.class);
    private final RealtimeClient realtime = mock(RealtimeClient.class);

    @Start
    void start(Stage stage) throws Exception {
        this.stage = stage;
        preferences = Preferences.userRoot().node("/sonimbus-theme-test/" + UUID.randomUUID());
        themes = new ThemeManager(preferences);
        ControllerFactory controllers = new ControllerFactory();
        views = new ViewManager(stage, controllers, themes);
        session = spy(new SessionService(new HttpAuthenticationGateway(authApi)));
        VoiceService voice = mock(VoiceService.class);
        when(core.myAuthProfile()).thenReturn(java.util.Optional.of(new Profile("test", "Ana", null, null)));
        when(core.authContactEmail()).thenReturn(new CoreApi.ContactEmail(null, false, null));
        controllers
                .register(CoreApi.class, core)
                .register(ReportGateway.class, mock(ReportGateway.class))
                .register(RealtimeClient.class, realtime)
                .register(VoiceService.class, voice)
                .register(VoiceActions.class, new VoiceActions(voice, Runnable::run, Platform::runLater))
                .register(OutboxService.class, new OutboxService(mock(OutboxStore.class), session))
                .register(GoogleService.class, mock(GoogleService.class))
                .register(
                        PasswordService.class,
                        new PasswordService(new HttpPasswordGateway(authApi), session))
                .register(
                        RegistrationService.class,
                        new RegistrationService(new HttpRegistrationGateway(authApi)))
                .register(SessionService.class, session)
                .register(
                        BackgroundTasks.class,
                        new BackgroundTasks(Runnable::run, Platform::runLater))
                .register(ViewManager.class, views);
        views.show(View.LOGIN);
        stage.setWidth(1200);
        stage.setHeight(780);
        stage.show();
    }

    @AfterEach
    void cleanPreferences() throws Exception {
        preferences.removeNode();
        preferences.flush();
    }

    @Test
    void selectorChangesLiveColorsAndPersistsAcrossNavigationAndReload(FxRobot robot) {
        robot.interact(
                () -> {
                    assertEquals(Theme.LIGHT, themes.getTheme());
                    for (Theme theme : Theme.values()) {
                        views.show(View.LOGIN);
                        stage.getScene().getRoot().applyCss();
                        ThemeSelector selector =
                                (ThemeSelector) stage.getScene().lookup(".theme-selector");
                        selector.setValue(theme);
                        Parent root = stage.getScene().getRoot();
                        root.applyCss();
                        root.layout();
                        assertEquals(theme, themes.getTheme());
                        assertColor(theme == Theme.LIGHT ? "#FAF8FF" : "#191423", background(root));
                        Button login = (Button) root.lookup("#loginButton");
                        assertColor(
                                theme == Theme.LIGHT ? "#5B21B6" : "#C4B5FD", background(login));
                        assertContrast((Color) login.getTextFill(), background(login), 4.5);
                        login.pseudoClassStateChanged(PseudoClass.getPseudoClass("hover"), true);
                        root.applyCss();
                        assertContrast((Color) login.getTextFill(), background(login), 4.5);
                        login.pseudoClassStateChanged(PseudoClass.getPseudoClass("hover"), false);
                        login.setDisable(true);
                        root.applyCss();
                        assertContrast((Color) login.getTextFill(), background(login), 4.5);
                        login.setDisable(false);
                        root.applyCss();
                        snapshot(stage.getScene(), "login-" + theme.name().toLowerCase());

                        login.fire();
                        root.applyCss();
                        root.layout();
                        Label error = (Label) root.lookup("#errorLabel");
                        assertTrue(error.getParent().isVisible());
                        assertColor(
                                theme == Theme.LIGHT ? "#B42318" : "#FFB4AB",
                                (Color) error.getTextFill());
                        assertContrast(
                                (Color) error.getTextFill(),
                                background((Region) root.lookup("#errorBox")),
                                4.5);
                        snapshot(stage.getScene(), "error-" + theme.name().toLowerCase());

                        views.show(View.MAIN);
                        root = stage.getScene().getRoot();
                        root.applyCss();
                        root.layout();
                        assertNull(root.lookup(".theme-selector"));
                        assertEquals("Mi perfil", ((Button) root.lookup("#profileButton")).getText());
                        assertFalse(root.lookup("#groupPanel").isVisible());
                        assertColor(
                                theme == Theme.LIGHT ? "#E3D5F0" : "#15101F",
                                background((Region) root.lookup(".groups-rail")));
                        @SuppressWarnings("unchecked")
                        ListView<Group> groups = (ListView<Group>) root.lookup("#groupsList");
                        groups.getItems().setAll(
                                new Group("g1", "Equipo Aurora", null, null, null, "admin", null, null));
                        groups.getSelectionModel().select(0);
                        ChannelList textChannels = (ChannelList) root.lookup("#textChannelsList");
                        textChannels.setChannels(List.of(
                                new Channel("c1", "g1", "general", null, "text", "member", null),
                                new Channel("c2", "g1", "anuncios", null, "text", "member", null)));
                        ChannelList channels = (ChannelList) root.lookup("#voiceChannelsList");
                        String longName = "Planificación de la presentación (Claudio Josué Trujillo - v1)";
                        channels.setChannels(java.util.stream.IntStream.rangeClosed(3, 10)
                                .mapToObj(index -> new Channel("c" + index, "g1",
                                        index == 3 ? longName : "Sala " + index, null, "voice", "member", null))
                                .toList());
                        ((Button) channels.getChildren().getFirst()).fire();
                        root.applyCss();
                        root.layout();
                        assertColor(
                                theme == Theme.LIGHT ? "#F1EBFA" : "#251C33",
                                background((Region) root.lookup("#groupPanel")));
                        Label groupName = (Label) root.lookup("#groupNameLabel");
                        Label groupInitials = (Label) root.lookup("#groupInitialsLabel");
                        assertEquals("Equipo Aurora", ((Text) groupName.lookup(".text")).getText());
                        assertEquals("EA", ((Text) groupInitials.lookup(".text")).getText());
                        Button selected = (Button) channels.getChildren().getFirst();
                        assertTrue(selected.getPseudoClassStates().contains(PseudoClass.getPseudoClass("selected")));
                        assertEquals(8, channels.getChildren().size());
                        assertEquals(longName, ((Text) selected.lookup(".text")).getText());
                        assertTrue(selected.getHeight() > channels.getChildren().getLast().getLayoutBounds().getHeight());
                        assertTrue(root.lookup("#groupSidebarScroll").lookupAll(".scroll-pane").size() <= 1);
                        assertColor(
                                theme == Theme.LIGHT ? "#EBDDFF" : "#3C2956", background(selected));
                        assertContrast(
                                (Color)
                                        selected.getBorder()
                                                .getStrokes()
                                                .getFirst()
                                                .getLeftStroke(),
                                background(selected),
                                3);
                        Button sharedFiles = (Button) root.lookup("#sharedFilesButton");
                        sharedFiles.fire();
                        root.applyCss();
                        assertColor(
                                theme == Theme.LIGHT ? "#EBDDFF" : "#3C2956", background(sharedFiles));
                        snapshot(stage.getScene(), "main-" + theme.name().toLowerCase());

                        views.showContent(View.PROFILE);
                        root.applyCss();
                        assertEquals(theme, ((ThemeSelector) root.lookup(".theme-selector")).getValue());
                        Region confirmation = (Region) root.lookup("#profileSavedBox");
                        Label text = (Label) root.lookup("#profileSavedLabel");
                        assertContrast((Color) text.getTextFill(), background(confirmation), 4.5);
                        snapshot(stage.getScene(), "profile-" + theme.name().toLowerCase());
                        assertEquals(theme, new ThemeManager(preferences).getTheme());
                    }
                });
    }

    @Test
    void loginAndRegistrationSwitchBetweenTheTwoSonimbusImages(FxRobot robot) {
        robot.interact(() -> {
            for (View view : List.of(View.LOGIN, View.REGISTER)) {
                themes.setTheme(Theme.LIGHT);
                views.show(view);
                Parent root = stage.getScene().getRoot();
                root.applyCss();
                root.layout();

                Region logo = (Region) root.lookup(".auth-logo");
                assertLogoImage(logo, "light");

                ((ThemeSelector) root.lookup(".theme-selector")).setValue(Theme.DARK);
                root.applyCss();
                assertLogoImage(logo, "dark");
            }
        });
    }

    private static void assertLogoImage(Region logo, String variant) {
        var image = logo.getBackground().getImages().getFirst().getImage();
        assertFalse(image.isError());
        assertTrue(image.getUrl().endsWith("/Sonimbus-image-" + variant + ".jpeg"));
        assertTrue(logo.getWidth() >= 160 && logo.getHeight() >= 90);
        var clip = assertInstanceOf(javafx.scene.shape.Rectangle.class, logo.getClip());
        assertEquals(logo.getWidth(), clip.getWidth());
        assertEquals(logo.getHeight(), clip.getHeight());
        assertTrue(clip.getArcWidth() > 0 && clip.getArcHeight() > 0);
        Region frame = (Region) logo.getParent();
        assertTrue(frame.getWidth() > logo.getWidth());
        assertTrue(frame.getBorder().getStrokes().getFirst().getRadii().getTopLeftHorizontalRadius() > 0);
    }

    @Test
    void tabNavigationHasAVisibleFocusIndicator(FxRobot robot) {
        for (Theme theme : Theme.values()) {
            robot.interact(
                    () -> {
                        themes.setTheme(theme);
                        views.show(View.LOGIN);
                    });
            robot.clickOn("#emailField").press(KeyCode.TAB).release(KeyCode.TAB);
            robot.interact(
                    () -> {
                        stage.getScene().getRoot().applyCss();
                        Node focused = stage.getScene().getFocusOwner();
                        assertNotNull(focused);
                        assertNotEquals("emailField", focused.getId());
                        Region region = (Region) focused;
                        assertFalse(region.getBorder().getStrokes().isEmpty());
                        Color focus =
                                (Color)
                                        region.getBorder()
                                                .getStrokes()
                                                .getFirst()
                                                .getBottomStroke();
                        assertColor(theme == Theme.LIGHT ? "#5B21B6" : "#C4B5FD", focus);
                        assertContrast(
                                focus,
                                theme == Theme.LIGHT ? Color.web("#FFFFFF") : Color.web("#231B30"),
                                3);
                    });
        }
    }

    @Test
    void dialogsAndOpenMenusFollowTheCurrentTheme(FxRobot robot) {
        AtomicReference<Throwable> failure = new AtomicReference<>();
        robot.interact(
                () -> {
                    views.show(View.MAIN);
                    for (Theme theme : Theme.values()) {
                        themes.setTheme(theme);
                        Platform.runLater(
                                () -> {
                                    Stage dialog =
                                            (Stage)
                                                    Window.getWindows().stream()
                                                            .filter(
                                                                    window ->
                                                                            window instanceof Stage
                                                                                    && window
                                                                                            != stage)
                                                            .findFirst()
                                                            .orElseThrow();
                                    try {
                                        Parent root = dialog.getScene().getRoot();
                                        root.applyCss();
                                        root.layout();
                                        assertNotNull(root.lookup("#nameField"));
                                        assertNotNull(root.lookup("#descriptionArea"));
                                        assertNull(root.lookup("#chooseImageButton"));
                                        assertNull(root.lookup(".group-image-preview"));
                                        assertColor(
                                                theme == Theme.LIGHT ? "#FFFFFF" : "#231B30",
                                                background(root));
                                        snapshot(
                                                dialog.getScene(),
                                                "dialog-" + theme.name().toLowerCase());
                                        themes.setTheme(
                                                theme == Theme.LIGHT ? Theme.DARK : Theme.LIGHT);
                                        root.applyCss();
                                        assertColor(
                                                theme == Theme.LIGHT ? "#231B30" : "#FFFFFF",
                                                background(root));
                                    } catch (Throwable error) {
                                        failure.set(error);
                                    } finally {
                                        dialog.close();
                                    }
                                });
                        views.showDialog(View.CREATE_GROUP, "Crear grupo");
                    }
                    themes.setTheme(Theme.DARK);
                    stage.getScene().getRoot().applyCss();
                    stage.getScene().getRoot().layout();
                    MenuButton menu = (MenuButton) stage.getScene().lookup("#addGroupMenuButton");
                    menu.show();
                    PopupWindow popup =
                            (PopupWindow)
                                    Window.getWindows().stream()
                                            .filter(
                                                    window ->
                                                            window instanceof ContextMenu
                                                                    && window.isShowing())
                                            .findFirst()
                                            .orElseThrow();
                    Parent popupRoot = popup.getScene().getRoot();
                    popupRoot.applyCss();
                    popupRoot.layout();
                    Region context = (Region) ((ContextMenu) popup).getSkin().getNode();
                    assertColor("#231B30", background(context));
                    themes.setTheme(Theme.LIGHT);
                    popupRoot.applyCss();
                    assertColor("#FFFFFF", background(context));
                    menu.hide();
                });
        if (failure.get() != null) {
            throw new AssertionError("Dialog theme validation failed", failure.get());
        }
    }

    @Test
    void invitationShowsTheGeneratedCodeAndFollowsTheCurrentTheme(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo Aurora", null, null, null, "admin", null, null);
        when(core.listGroups()).thenReturn(List.of(group));
        when(core.listGroupRoles(group.id())).thenReturn(List.of(
                new CoreApi.GroupRole("admin", Map.of("invite_members", true))));
        when(core.createInvitation(group.id())).thenReturn(
                new Invitation("i1", group.id(), "AURORA7", null, null, 0, null));

        for (Theme theme : Theme.values()) {
            robot.interact(() -> {
                themes.setTheme(theme);
                views.show(View.MAIN);
            });
            WaitForAsyncUtils.waitForFxEvents();
            robot.interact(() -> {
                Scene scene = stage.getScene();
                ListView<?> groups = (ListView<?>) scene.lookup("#groupsList");
                Button settings = (Button) scene.lookup("#groupSettingsButton");
                assertEquals(group, groups.getSelectionModel().getSelectedItem());
                assertTrue(scene.lookup("#groupPanel").isVisible());
                scene.getRoot().applyCss();
                scene.getRoot().layout();
                MenuButton add = (MenuButton) scene.lookup("#addGroupMenuButton");
                var icon = (javafx.scene.shape.SVGPath) add.getGraphic();
                var buttonBounds = add.localToScene(add.getLayoutBounds());
                var iconBounds = icon.localToScene(icon.getBoundsInLocal());
                assertColor(theme == Theme.LIGHT ? "#211B2E" : "#F5F0FF", (Color) icon.getStroke());
                assertEquals(buttonBounds.getCenterX(), iconBounds.getCenterX(), 1.0);
                assertEquals(buttonBounds.getCenterY(), iconBounds.getCenterY(), 1.0);
                assertTrue(settings.isVisible());
                assertSame(scene.lookup(".groups-rail"), add.getParent());
                assertSame(scene.lookup(".channels-column"), settings.getParent());
                assertTrue(add.localToScene(add.getBoundsInLocal()).getMinY()
                        > scene.getHeight() - 80);
                assertTrue(settings.localToScene(settings.getBoundsInLocal()).getMinY()
                        > scene.getHeight() - 80);
                ((Button) scene.lookup("#inviteButton")).fire();
            });
            WaitForAsyncUtils.waitForFxEvents();
            robot.interact(() -> {
                Stage dialog = Window.getWindows().stream()
                        .filter(Stage.class::isInstance)
                        .map(Stage.class::cast)
                        .filter(window -> window.getOwner() == stage && window.isShowing())
                        .findFirst().orElseThrow();
                try {
                    Parent card = dialog.getScene().getRoot();
                    card.applyCss();
                    assertColor(theme == Theme.LIGHT ? "#FFFFFF" : "#231B30", background((Region) card));
                    Hyperlink code = (Hyperlink) card.lookup("#invitationCode");
                    assertEquals("AURORA7", code.getText());
                    snapshot(dialog.getScene(), "invitation-" + theme.name().toLowerCase());
                    code.fire();
                    assertEquals("AURORA7", Clipboard.getSystemClipboard().getString());
                    String dismiss = theme == Theme.LIGHT ? "#invitationCloseButton" : "#invitationDoneButton";
                    ((Button) card.lookup(dismiss)).fire();
                    assertFalse(dialog.isShowing());
                } finally {
                    dialog.close();
                }
            });
        }
    }

    @Test
    void joinAndChannelDialogsShareTheTextForm(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo Aurora", null, null, null, "admin", null, null);
        when(core.listGroups()).thenReturn(List.of(group));
        when(core.listGroupRoles(group.id())).thenReturn(List.of(
                new CoreApi.GroupRole("admin", Map.of("manage_channels", true))));
        when(core.joinGroup("AURORA7")).thenReturn(group);
        String channelName = "Sala de Josué (v1)";
        when(core.createChannel(group.id(), channelName, "text")).thenReturn(
                new Channel("c1", group.id(), channelName, null, "text", null, null));
        when(core.createChannel(group.id(), channelName, "voice")).thenReturn(
                new Channel("c2", group.id(), channelName, null, "voice", null, null));

        robot.interact(() -> {
            views.show(View.MAIN);
            Platform.runLater(() -> views.showDialog(View.JOIN_GROUP, "Unirse a un grupo"));
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> submitTextForm("Unirse a un grupo", "https://sonimbus.example/invite/AURORA7/"));
        WaitForAsyncUtils.waitForFxEvents();
        verify(core).joinGroup("AURORA7");

        List<String> channelTypes = List.of("text", "voice");
        for (String type : channelTypes) {
            boolean text = type.equals("text");
            robot.interact(() -> {
                themes.setTheme(text ? Theme.LIGHT : Theme.DARK);
                ListView<?> groups = (ListView<?>) stage.getScene().lookup("#groupsList");
                groups.getSelectionModel().select(0);
                String selector = text ? "#createTextChannelButton" : "#createVoiceChannelButton";
                Button create = (Button) stage.getScene().lookup(selector);
                Platform.runLater(create::fire);
            });
            WaitForAsyncUtils.waitForFxEvents();
            String title = text ? "Crear canal de texto" : "Crear canal de voz";
            robot.interact(() -> {
                Scene dialog = submitTextForm(title, "canal_!");
                assertTrue(dialog.lookup("#errorBox").isVisible());
                assertColor(text ? "#FFFFFF" : "#231B30",
                        background((Region) dialog.getRoot().lookup(".dialog-root")));
                snapshot(dialog, "create-channel-" + type);
                Node submit = dialog.lookup("#submitButton");
                assertTrue(submit.localToScene(submit.getBoundsInLocal()).getMaxY() <= dialog.getHeight());
                submitTextForm(title, "  Sala de Josue\u0301 (v1)  ");
            });
            WaitForAsyncUtils.waitForFxEvents();
            verify(core, never()).createChannel(group.id(), "canal_!", type);
            verify(core).createChannel(group.id(), channelName, type);
        }
    }

    @Test
    void channelDeletionUsesTheSharedConfirmationDialog(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo", null, null, null, "admin", null, null);
        Channel channel = new Channel("c1", group.id(), "Sala de Josué (v1)", null, "voice", null, null);
        when(core.listGroups()).thenReturn(List.of(group));
        when(core.listGroupRoles(group.id())).thenReturn(List.of(
                new CoreApi.GroupRole("admin", Map.of("manage_channels", true))));
        when(core.listChannels(group.id())).thenReturn(List.of(channel));

        robot.interact(() -> views.show(View.MAIN));
        WaitForAsyncUtils.waitForFxEvents();

        var channels = (ChannelList) stage.getScene().lookup("#voiceChannelsList");
        var row = (Button) channels.getChildren().getFirst();
        var delete = row.getContextMenu().getItems().getLast();

        robot.interact(() -> Platform.runLater(delete::fire));
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Scene dialog = openTextForm("Eliminar canal");
            assertFalse(dialog.lookup("#inputBox").isVisible());
            assertFalse(dialog.lookup("#inputBox").isManaged());
            assertTrue(((Label) dialog.lookup("#descriptionLabel")).getText().contains(channel.name()));
            ((Button) dialog.lookup("#cancelButton")).fire();
        });
        verify(core, never()).deleteChannel(channel);

        robot.interact(() -> Platform.runLater(delete::fire));
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Scene dialog = openTextForm("Eliminar canal");
            var confirm = (Button) dialog.lookup("#submitButton");
            assertFalse(confirm.isDefaultButton());
            assertTrue(confirm.getStyleClass().contains("button-danger"));
            confirm.fire();
        });
        WaitForAsyncUtils.waitForFxEvents();
        verify(core).deleteChannel(channel);
        robot.interact(() -> assertTrue(channels.channels().isEmpty()));
    }

    @Test
    void sidebarShowsOnlyActionsAllowedByTheGroupRole(FxRobot robot) throws ApiException {
        Group withoutPermissions = new Group("g1", "Equipo A", null, null, null, "moderator", null, null);
        Group withInvitation = new Group("g2", "Equipo B", null, null, null, "member", null, null);
        Group withChannels = new Group("g3", "Equipo C", null, null, null, "moderator", null, null);
        List<Group> memberships = List.of(withoutPermissions, withInvitation, withChannels);
        when(core.listGroups()).thenReturn(memberships);
        when(core.listGroupRoles(withoutPermissions.id())).thenReturn(List.of(
                new CoreApi.GroupRole("moderator", Map.of("invite_members", false, "manage_channels", false))));
        when(core.listGroupRoles(withInvitation.id())).thenReturn(List.of(
                new CoreApi.GroupRole("member", Map.of("invite_members", true))));
        when(core.listGroupRoles(withChannels.id())).thenReturn(List.of(
                new CoreApi.GroupRole("moderator", Map.of("manage_channels", true))));

        robot.interact(() -> views.show(View.MAIN));
        WaitForAsyncUtils.waitForFxEvents();

        for (Group group : memberships) {
            robot.interact(() -> {
                ListView<?> groups = (ListView<?>) stage.getScene().lookup("#groupsList");
                groups.getSelectionModel().select(groups.getItems().indexOf(group));
            });
            WaitForAsyncUtils.waitForFxEvents();
            robot.interact(() -> {
                Scene scene = stage.getScene();
                assertSidebarAction(scene, "#inviteButton", group.equals(withInvitation));
                assertSidebarAction(scene, "#createTextChannelButton", group.equals(withChannels));
                assertSidebarAction(scene, "#createVoiceChannelButton", group.equals(withChannels));
                assertTrue(scene.lookup("#addGroupMenuButton").isVisible());
            });
        }
    }

    private static void assertSidebarAction(Scene scene, String selector, boolean shown) {
        Node button = scene.lookup(selector);
        assertEquals(shown, button.isVisible(), selector);
        assertEquals(shown, button.isManaged(), selector);
    }

    private Scene submitTextForm(String title, String text) {
        Scene scene = openTextForm(title);
        ((TextInputControl) scene.lookup("#inputField")).setText(text);
        ((Button) scene.lookup("#submitButton")).fire();
        return scene;
    }

    private Scene openTextForm(String title) {
        Stage dialog = Window.getWindows().stream()
                .filter(Stage.class::isInstance)
                .map(Stage.class::cast)
                .filter(window -> window.getOwner() == stage && window.isShowing())
                .findFirst().orElseThrow();
        assertEquals(title, dialog.getTitle());
        Scene scene = dialog.getScene();
        assertEquals(title, ((Label) scene.lookup("#titleLabel")).getText());
        return scene;
    }

    @Test
    void changesMemberRoleFromGroupSettingsAndDisplaysPersistedRole(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo", null, null, "u1", "admin", null, null);
        var initial = new CoreApi.GroupMember("u2", "Ana", "member");
        var updated = new CoreApi.GroupMember("u2", "Ana", "moderator");
        when(core.getGroup(group.id())).thenReturn(group);
        when(core.listGroupMembers(group.id())).thenReturn(List.of(initial), List.of(updated));
        when(core.changeMemberRole(group.id(), initial.userId(), "moderator")).thenReturn(updated);
        var params = new GroupSettingsController.Params(group, ignored -> {});

        robot.interact(() -> {
            views.show(View.GROUP_SETTINGS, params);
            ((TabPane) stage.getScene().lookup("#settingsTabs")).getSelectionModel().select(1);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Parent root = stage.getScene().getRoot();
            root.applyCss();
            root.layout();
            MenuButton change = root.lookupAll(".menu-button").stream().filter(MenuButton.class::isInstance)
                    .map(MenuButton.class::cast)
                    .filter(button -> "Acciones para Ana".equals(button.getAccessibleText()))
                    .findFirst().orElseThrow();
            assertEquals("Acciones", change.getText());
            assertTrue(change.getWidth() >= 118);
            ((Menu) change.getItems().getFirst()).getItems().stream()
                    .filter(item -> "member-role-moderator".equals(item.getId()))
                    .findFirst().orElseThrow().fire();
        });
        WaitForAsyncUtils.waitForFxEvents();
        verify(core).changeMemberRole(group.id(), initial.userId(), "moderator");
        robot.interact(() -> {
            Scene scene = stage.getScene();
            assertEquals(List.of(updated), ((TableView<?>) scene.lookup("#membersTable")).getItems());
            assertTrue(((Label) scene.lookup("#memberNoticeLabel")).getText().contains("Moderador"));
            ((Button) scene.lookup("#refreshMembersButton")).fire();
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> assertEquals(List.of(updated),
                ((TableView<?>) stage.getScene().lookup("#membersTable")).getItems()));
    }

    @Test
    void blocksMemberFromActionsAndUnblocksFromModeration(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo", null, null, "u1", "moderator", null, null);
        var member = new CoreApi.GroupMember("u2", "Ana", "member");
        var ban = new CoreApi.GroupBan("u2", "Ana", "u1", "Motivo de prueba", "2026-12-09T12:00:00Z");
        when(core.getGroup(group.id())).thenReturn(group);
        when(core.listGroupMembers(group.id())).thenReturn(List.of(member));
        when(core.listGroupRoles(group.id()))
                .thenReturn(List.of(new CoreApi.GroupRole("moderator", Map.of("moderate", true))));
        when(core.listGroupBans(group.id())).thenReturn(List.of(ban));

        robot.interact(() -> {
            views.show(View.GROUP_SETTINGS, new GroupSettingsController.Params(group, ignored -> {}));
            ((TabPane) stage.getScene().lookup("#settingsTabs")).getSelectionModel().select(1);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Parent root = stage.getScene().getRoot();
            root.applyCss();
            root.layout();
            MenuButton actions = root.lookupAll(".menu-button").stream().filter(MenuButton.class::isInstance)
                    .map(MenuButton.class::cast)
                    .filter(button -> "Acciones para Ana".equals(button.getAccessibleText())).findFirst().orElseThrow();
            assertEquals(List.of("member-expel", "member-ban"), actions.getItems().stream()
                    .map(javafx.scene.control.MenuItem::getId).toList());
            Platform.runLater(actions.getItems().getLast()::fire);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> submitTextForm("Bloquear a Ana", "Motivo de prueba"));
        WaitForAsyncUtils.waitForFxEvents();
        verify(core).banMember("g1", "u2", "Motivo de prueba");
        robot.interact(() -> {
            assertTrue(((TableView<?>) stage.getScene().lookup("#membersTable")).getItems().isEmpty());
            ((TabPane) stage.getScene().lookup("#settingsTabs")).getSelectionModel().select(2);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Parent root = stage.getScene().getRoot();
            root.applyCss();
            root.layout();
            assertEquals(List.of(ban), ((TableView<?>) root.lookup("#blockedTable")).getItems());
            Button unblock = root.lookupAll(".button").stream().filter(Button.class::isInstance)
                    .map(Button.class::cast)
                    .filter(button -> "Desbloquear a Ana".equals(button.getAccessibleText()))
                    .findFirst().orElseThrow();
            unblock.fire();
        });
        WaitForAsyncUtils.waitForFxEvents();
        verify(core).unbanMember("g1", "u2");
        robot.interact(() -> {
            Scene scene = stage.getScene();
            assertTrue(((TableView<?>) scene.lookup("#blockedTable")).getItems().isEmpty());
            assertTrue(((Label) scene.lookup("#moderationNoticeLabel")).getText().contains("invitación"));
        });
    }

    @Test
    void projectCreationExplainsWhenTheNameIsAlreadyInUse(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo", null, null, null, "admin", null, null);
        var existing = new CoreApi.Project("p1", "Despliegue", null, null, null, null, null, null);
        when(core.listProjects(group.id())).thenReturn(List.of(existing));
        when(core.listGroupRoles(group.id())).thenReturn(List.of(
                new CoreApi.GroupRole("admin", Map.of("manage_projects", true))));
        when(core.createProject(group.id(), new CoreApi.ProjectDraft(existing.name(), "", null))).thenThrow(
                new ApiException(new ApiException.ResponseDetails(409, null, "/problems/conflict"),
                        ApiErrorKind.CONFLICT, "create-project"));

        robot.interact(() -> {
            views.show(View.MAIN);
            views.showContent(View.PROJECTS, group);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            var create = (Button) stage.getScene().lookup("#newProjectButton");
            Platform.runLater(create::fire);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Scene dialog = openTextForm("Nuevo proyecto");
            var picker = (DatePicker) dialog.lookup("#datePicker");
            picker.setValue(LocalDate.now(ZoneId.of("America/Mexico_City")).minusDays(1));
            submitTextForm("Nuevo proyecto", existing.name());
            assertEquals("Selecciona la fecha de hoy o una posterior.",
                    ((Label) dialog.lookup("#errorLabel")).getText());
            picker.setValue(null);
        });
        verify(core, never()).createProject(eq(group.id()), any(CoreApi.ProjectDraft.class));
        robot.interact(() -> submitTextForm("Nuevo proyecto", existing.name()));
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Scene dialog = openTextForm("Nuevo proyecto");
            assertTrue(dialog.lookup("#errorBox").isVisible());
            assertEquals("Ya existe un proyecto activo con ese nombre en el grupo. Elige otro nombre.",
                    ((Label) dialog.lookup("#errorLabel")).getText());
            ((Button) dialog.lookup("#cancelButton")).fire();
        });
    }

    @Test
    void projectScopesKeepFinalizedTasksReadableAndHideDeletedTasks(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo", null, null, null, "admin", null, null);
        String created = "2026-12-01T18:00:00Z";
        String completed = "2026-12-11T18:00:00Z";
        var finished = new CoreApi.Project("p1", "Entrega", null, null, created, "2026-12-10", completed, null);
        var deleted = new CoreApi.Project("p2", "Borrador", null, null, created, null, null, completed);
        var task = new CoreApi.ProjectTask("t1", "Preparar entrega", null, "pending", null, 3, "u1", created, null);
        when(core.listGroupRoles(group.id())).thenReturn(List.of(
                new CoreApi.GroupRole("admin", Map.of("manage_projects", true))));
        when(core.listProjects(group.id(), CoreApi.ProjectList.FINALIZED)).thenReturn(List.of(finished));
        when(core.listProjects(group.id(), CoreApi.ProjectList.TRASH)).thenReturn(List.of(deleted));
        when(core.listProjectTasks(finished.id())).thenReturn(List.of(task));
        when(core.restoreProject(deleted.id(), deleted.name())).thenReturn(
                new CoreApi.Project(deleted.id(), deleted.name(), null, null, created, null, null, null));

        robot.interact(() -> {
            views.show(View.MAIN);
            views.showContent(View.PROJECTS, group);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> selectProjectScope(CoreApi.ProjectList.FINALIZED));
        WaitForAsyncUtils.waitForFxEvents();
        robot.clickOn("Entrega");
        robot.interact(() -> assertFalse(projectRow(stage.getScene()).getContextMenu().isShowing()));
        robot.interact(() -> {
            Scene scene = stage.getScene();
            assertEquals(List.of(task), ((ListView<?>) scene.lookup("#pendingTasksList")).getItems());
            assertFalse(scene.lookup("#addPendingTaskButton").isVisible());
            assertTrue(((Label) scene.lookup("#projectDatesLabel")).getText().contains("Finalización"));
            var row = projectRow(scene);
            var actions = row.getContextMenu();
            var screen = row.localToScreen(10, 10);
            Event.fireEvent(row, new ContextMenuEvent(ContextMenuEvent.CONTEXT_MENU_REQUESTED,
                    10, 10, screen.getX(), screen.getY(), false, new PickResult(row, 10, 10)));
            assertTrue(actions.isShowing());
            assertEquals(List.of("Eliminar proyecto"), actions.getItems().stream().map(MenuItem::getText).toList());
            actions.hide();
            selectProjectScope(CoreApi.ProjectList.TRASH);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Scene scene = stage.getScene();
            assertFalse(scene.lookup("#taskBoard").isVisible());
            assertTrue(((Label) scene.lookup("#projectDatesLabel")).getText().contains("Eliminación"));
            var restore = projectRow(scene).getContextMenu().getItems().getFirst();
            assertEquals("Restaurar proyecto", restore.getText());
            Platform.runLater(restore::fire);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Scene dialog = openTextForm("Restaurar proyecto");
            assertEquals(deleted.name(), ((TextInputControl) dialog.lookup("#inputField")).getText());
            ((Button) dialog.lookup("#submitButton")).fire();
        });
        WaitForAsyncUtils.waitForFxEvents();
        verify(core).restoreProject(deleted.id(), deleted.name());
        verify(core, never()).listProjectTasks(deleted.id());
    }

    private void selectProjectScope(CoreApi.ProjectList scope) {
        var scopes = (ComboBox<?>) stage.getScene().lookup("#projectScope");
        scopes.getSelectionModel().select(scopes.getItems().indexOf(scope));
    }

    private static ListCell<?> projectRow(Scene scene) {
        scene.getRoot().applyCss();
        scene.getRoot().layout();
        return scene.lookup("#projectsList").lookupAll(".list-cell").stream()
                .map(node -> (ListCell<?>) node)
                .filter(cell -> !cell.isEmpty())
                .findFirst().orElseThrow();
    }

    @Test
    void projectBoardHidesActionsOutsideTheMembersPermissionsAndShowsErrorsInRed(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo", null, null, null, "member", null, null);
        var project = new CoreApi.Project("p1", "Entrega", null, null, null, null, null, null);
        var task = new CoreApi.ProjectTask("t1", "Mi tarea sin asignar", null, "pending", null, 1, "assignee", null, null);
        var assigned = new CoreApi.ProjectTask("t2", "Tarea asignada", null, "pending", "assignee", 1, "other", null, null);
        when(session.accountId()).thenReturn(Optional.of("assignee"));
        when(core.listProjects(group.id())).thenReturn(List.of(project));
        when(core.listProjectTasks(project.id())).thenReturn(List.of(task, assigned))
                .thenThrow(new ApiException(ApiErrorKind.FORBIDDEN, "list-project-tasks", 403, null));

        robot.interact(() -> {
            views.show(View.MAIN);
            views.showContent(View.PROJECTS, group);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Scene scene = stage.getScene();
            assertFalse(scene.lookup("#newProjectButton").isVisible());
            assertNull(projectRow(scene).getContextMenu());
            assertTrue(scene.lookup("#addPendingTaskButton").isVisible());
            assertFalse(scene.lookup("#addInProgressTaskButton").isVisible());
            var actions = taskMenu(scene, task.title());
            assertFalse(actions.isVisible());
            var assignedActions = taskMenu(scene, assigned.title());
            assertTrue(assignedActions.getItems().stream().anyMatch(item -> "Editar tarea".equals(item.getText())));
            assertFalse(assignedActions.getItems().stream().anyMatch(item -> "Eliminar tarea".equals(item.getText())));
            assignedActions.getItems().stream().filter(item -> "Cambiar a En progreso".equals(item.getText()))
                    .findFirst().orElseThrow().fire();
        });

        WaitForAsyncUtils.waitForFxEvents();
        verify(core).changeTaskStatus(assigned, "in_progress");
        robot.interact(() -> {
            Scene scene = stage.getScene();
            assertTrue(scene.lookup("#noticeBox").isVisible());
            assertTrue(scene.lookup("#noticeBox").getStyleClass().contains("alert-error"));
            assertEquals("Tu rol en el grupo no permite esta acción.", ((Label) scene.lookup("#noticeLabel")).getText());
        });
    }

    private static MenuButton taskMenu(Scene scene, String title) {
        return scene.getRoot().lookupAll(".task-card .menu-button").stream()
                .map(MenuButton.class::cast)
                .filter(menu -> ("Acciones para " + title).equals(menu.getAccessibleText()))
                .findFirst().orElseThrow();
    }

    @Test
    void projectBoardAndChatShowDataFromTheSelectedGroup(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo", null, null, null, "admin", null, null);
        Channel channel = new Channel("c1", group.id(), "general", null, "text", null, null);
        var project = new CoreApi.Project("p1", "Proyecto de prueba", null, null, null, null, null, null);
        var task = new CoreApi.ProjectTask("t1", "Tarea de prueba", null, "done", null, 2, null, null, null);
        var message = new Message("m1", channel.id(), "u1", new Message.Author("u1", "Ana"),
                "local1", "", null, "f1", "2026-12-09T12:00:00Z", null, false);
        var attachment = new CoreApi.SharedAttachment("f1", message.id(), channel.id(), "u1", "Ana",
                "informe.pdf", "application/pdf", 1024, message.createdAt());
        when(core.listProjects(group.id())).thenReturn(List.of(project));
        when(core.listProjectTasks(project.id())).thenReturn(List.of(task));
        when(core.listMessages(eq(channel.id()), isNull(), anyInt())).thenReturn(new MessagePage(List.of(message), null));
        when(core.describeMessageAttachments(eq(group.id()), eq(channel.id()), any()))
                .thenReturn(Map.of(message.id(), attachment));
        when(realtime.channel(eq(channel.id()), any())).thenReturn(mock(ChannelConnection.class));

        robot.interact(() -> {
            views.show(View.MAIN);
            views.showContent(View.PROJECTS, group);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            assertEquals("Proyecto de prueba", ((Label) stage.getScene().lookup("#projectNameLabel")).getText());
            assertEquals(List.of(task), ((ListView<?>) stage.getScene().lookup("#completedTasksList")).getItems());
            Parent root = stage.getScene().getRoot();
            root.applyCss();
            root.layout();
            assertTrue(root.lookup("#assigneeFilterCombo").isVisible());
            assertNull(root.lookup("#newTaskButton"));
            assertFalse(root.lookup("#addPendingTaskButton").isDisabled());
            assertFalse(root.lookup("#addInProgressTaskButton").isDisabled());
            views.showContent(View.TEXT_CHANNEL, new TextChannelParams(group, channel));
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Parent root = stage.getScene().getRoot();
            root.applyCss();
            root.layout();
            assertEquals("PDF", ((Label) root.lookup(".message-attachment-format")).getText());
            assertEquals("informe.pdf", ((Label) root.lookup(".message-attachment-name")).getText());
            assertTrue(((TextInputControl) root.lookup("#messageField")).getFont().getSize() >= 17);
            Button download = (Button) root.lookup(".message-attachment .button");
            assertEquals("Descargar", ((Text) download.lookup(".text")).getText());
        });
    }

    @Test
    void contextMenuOpensFromMouseAndKeyboardAndAppliesAReaction(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo", null, null, null, "member", null, null);
        Channel channel = new Channel("c1", group.id(), "general", null, "text", null, null);
        Message message = new Message("m1", channel.id(), "u1", null, "local1", "Hola",
                null, null, "2026-12-09T12:00:00Z", null, false);
        when(core.listMessages(eq(channel.id()), isNull(), anyInt())).thenReturn(new MessagePage(List.of(message), null));
        when(realtime.channel(eq(channel.id()), any())).thenReturn(mock(ChannelConnection.class));
        when(core.toggleReaction(message, "👍")).thenReturn(new CoreApi.ReactionState("👍", 1, true));

        robot.interact(() -> {
            views.show(View.MAIN);
            views.showContent(View.TEXT_CHANNEL, new TextChannelParams(group, channel));
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Parent root = stage.getScene().getRoot();
            root.applyCss();
            root.layout();
            ListView<?> messages = (ListView<?>) root.lookup("#messagesList");
            ListCell<?> cell = messages.lookupAll(".list-cell").stream()
                    .filter(ListCell.class::isInstance)
                    .map(node -> (ListCell<?>) node)
                    .filter(row -> row.getIndex() == 0 && !row.isEmpty())
                    .findFirst().orElseThrow();
            ContextMenu actions = cell.getContextMenu();
            assertNotNull(actions);
            assertNull(root.lookup(".message-actions"));
            assertEquals(List.of("Reaccionar"), actions.getItems().stream().map(item -> item.getText()).toList());

            messages.requestFocus();
            messages.getFocusModel().focus(0);
            Event.fireEvent(messages, new KeyEvent(KeyEvent.KEY_PRESSED, "", "", KeyCode.F10,
                    true, false, false, false));
            assertTrue(actions.isShowing());
            actions.hide();

            var screen = cell.localToScreen(10, 10);
            Event.fireEvent(cell, new ContextMenuEvent(ContextMenuEvent.CONTEXT_MENU_REQUESTED,
                    10, 10, screen.getX(), screen.getY(), false, new PickResult(cell, 10, 10)));
            assertTrue(actions.isShowing());
            actions.getItems().getFirst().fire();
            actions.hide();
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            ContextMenu picker = Window.getWindows().stream().filter(Window::isShowing)
                    .filter(ContextMenu.class::isInstance).map(ContextMenu.class::cast)
                    .filter(window -> window.getScene().getRoot().lookup(".reaction-picker-grid") != null)
                    .findFirst().orElseThrow();
            assertEquals(1, picker.getItems().size());
            Node grid = picker.getScene().getRoot().lookup(".reaction-picker-grid");
            var choices = grid.lookupAll(".reaction-picker-choice");
            assertEquals(12, choices.size());
            var artwork = choices.stream().map(Button.class::cast)
                    .map(button -> (ImageView) button.getGraphic()).toList();
            assertEquals(12, artwork.stream().map(ImageView::getViewport).distinct().count());
            assertTrue(artwork.stream().allMatch(icon -> !icon.getImage().isError()
                    && icon.getViewport().getMaxX() <= icon.getImage().getWidth()
                    && icon.getViewport().getMaxY() <= icon.getImage().getHeight()));
            choices.stream().map(Button.class::cast)
                    .filter(button -> "Me gusta".equals(button.getAccessibleText()))
                    .findFirst().orElseThrow().fire();
        });
        WaitForAsyncUtils.waitForFxEvents();
        verify(core).toggleReaction(message, "👍");
        robot.interact(() -> {
            Button reaction = (Button) stage.getScene().lookup(".message-reaction");
            assertEquals("1", reaction.getText());
            assertInstanceOf(ImageView.class, reaction.getGraphic());
            assertTrue(reaction.getStyleClass().contains("self-reaction"));
        });
    }

    @Test
    void firstDisplayNameUsesTheSharedFormAndSavesTheName(FxRobot robot) throws ApiException {
        when(core.myAuthProfile()).thenReturn(Optional.empty());
        when(core.saveAuthProfile("Ana López", null))
                .thenReturn(new Profile("test", "Ana López", null, null));
        robot.interact(() -> views.show(View.MAIN));
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Scene dialog = submitTextForm("Tu nombre visible", " ");
            assertTrue(dialog.lookup("#errorBox").isVisible());
            submitTextForm("Tu nombre visible", " Ana López ");
        });
        WaitForAsyncUtils.waitForFxEvents();
        verify(core, never()).saveAuthProfile("", null);
        verify(core).saveAuthProfile("Ana López", null);
        robot.interact(() -> {
            Label initials = (Label) stage.getScene().lookup("#profileInitialsLabel");
            assertEquals("AL", initials.getText());
        });
    }

    @Test
    void returningFromProfileRestoresTheOpenChannelAndDraft(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo Aurora", null, null, null, "member", null, null);
        Channel channel = new Channel("c1", group.id(), "general", null, "text", null, null);
        ChannelConnection connection = mock(ChannelConnection.class);
        when(core.listGroups()).thenReturn(List.of(group));
        when(core.listChannels(group.id())).thenReturn(List.of(channel));
        when(core.listMessages(eq(channel.id()), isNull(), anyInt()))
                .thenReturn(new MessagePage(List.of(), null));
        when(realtime.channel(eq(channel.id()), any())).thenReturn(connection);

        robot.interact(() -> views.show(View.MAIN));
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            ListView<?> groups = (ListView<?>) stage.getScene().lookup("#groupsList");
            groups.getSelectionModel().select(0);
        });
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            Scene scene = stage.getScene();
            TextInputControl draft = (TextInputControl) scene.lookup("#messageField");
            draft.setText("Mensaje sin enviar");
            Button profile = (Button) scene.lookup("#profileButton");
            profile.fire();
            Node profileView = scene.lookup("#profileScroll");
            assertNotNull(profileView);
            profile.fire();
            assertSame(profileView, scene.lookup("#profileScroll"));
            assertFalse(scene.lookup("#sectionContentPane").isVisible());
            assertSame(scene, draft.getScene());

            assertNull(scene.lookup("#notificationsButton"));

            scene.getRoot().applyCss();
            scene.getRoot().layout();
            assertTrue(((Label) scene.lookup("#displayNameLabel")).getFont().getSize() >= 18);
            ((ThemeSelector) scene.lookup(".theme-selector")).setValue(Theme.DARK);
            assertEquals(Theme.DARK, themes.getTheme());
            ((Button) scene.lookup("#profileBackButton")).fire();
            assertNull(scene.lookup("#profileScroll"));
            assertNull(scene.lookup(".theme-selector"));
            assertTrue(scene.lookup("#sectionContentPane").isVisible());
            assertSame(draft, scene.lookup("#messageField"));
            assertEquals("Mensaje sin enviar", draft.getText());
            assertEquals("# general", ((Label) scene.lookup("#sectionTitleLabel")).getText());
            ChannelList channels = (ChannelList) scene.lookup("#textChannelsList");
            Button selected = (Button) channels.getChildren().getFirst();
            assertTrue(selected.getPseudoClassStates().contains(PseudoClass.getPseudoClass("selected")));
            assertEquals(channel.name(), selected.getText());
        });
        verify(connection, never()).close();
    }

    @Test
    void groupSettingsLoadsDetailsSavesChangesAndRequiresExactDeleteConfirmation(FxRobot robot) throws ApiException {
        Group preview = new Group("g1", "Nombre anterior", null, null, "u1", "admin", null, null);
        Group current = new Group("g1", "Equipo", "Descripción del servidor", null, "u1", "admin", null, null);
        Group updated = new Group("g1", "Equipo nuevo", current.description(), null, "u1", "admin", null, null);
        when(core.getGroup(preview.id())).thenReturn(current);
        when(core.updateGroup(preview.id(), Map.of("name", updated.name()))).thenReturn(updated);
        AtomicReference<String> deleted = new AtomicReference<>();
        robot.interact(() -> views.show(View.GROUP_SETTINGS,
                new GroupSettingsController.Params(preview, ignored -> {}, deleted::set)));
        WaitForAsyncUtils.waitForFxEvents();

        robot.interact(() -> {
            Scene scene = stage.getScene();
            assertNull(scene.lookup("#archiveGroupButton"));
            TextInputControl name = (TextInputControl) scene.lookup("#groupNameField");
            assertEquals(current.name(), name.getText());
            assertEquals(current.description(), ((TextInputControl) scene.lookup("#groupDescriptionArea")).getText());
            name.setText(updated.name());
            ((Button) scene.lookup("#saveButton")).fire();
        });
        WaitForAsyncUtils.waitForFxEvents();
        verify(core).updateGroup(preview.id(), Map.of("name", updated.name()));

        robot.interact(() -> {
            Scene scene = stage.getScene();
            ((Button) scene.lookup("#deleteGroupButton")).fire();
            TextInputControl confirmation = (TextInputControl) scene.lookup("#deleteConfirmField");
            Button delete = (Button) scene.lookup("#confirmDeleteButton");
            confirmation.setText(current.name());
            assertTrue(delete.isDisabled());
            confirmation.setText(updated.name());
            assertFalse(delete.isDisabled());
            delete.fire();
        });
        WaitForAsyncUtils.waitForFxEvents();
        verify(core).deleteGroup(preview.id(), updated.name());
        assertEquals(preview.id(), deleted.get());
    }

    @Test
    void generalGroupSettingsUseAvailableWidthAndHeight(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo", null, null, null, "admin", null, null);
        when(core.getGroup(group.id())).thenReturn(group);
        robot.interact(() -> {
            themes.setTheme(Theme.DARK);
            views.show(View.GROUP_SETTINGS, new GroupSettingsController.Params(group, ignored -> {}));
            TabPane tabs = (TabPane) stage.getScene().lookup("#settingsTabs");
            assertEquals(List.of("General", "Miembros y roles", "Moderación"),
                    tabs.getTabs().stream().map(Tab::getText).toList());
        });

        for (boolean wide : new boolean[] {false, true}) {
            robot.interact(() -> {
                stage.setWidth(wide ? 1360 : 740);
                stage.setHeight(wide ? 900 : 570);
            });
            WaitForAsyncUtils.waitForFxEvents();
            robot.interact(() -> {
                Scene scene = stage.getScene();
                scene.getRoot().applyCss();
                scene.getRoot().layout();
                Region settings = (Region) scene.lookup("#settingsPane");
                Region name = (Region) scene.lookup("#groupNameField");
                Region description = (Region) scene.lookup("#groupDescriptionArea");
                Region dangerZone = (Region) scene.lookup("#dangerZoneBox");
                assertTrue(settings.getWidth() - name.getWidth() < 80);
                assertEquals(name.getWidth(), description.getWidth(), 1);
                assertEquals(name.getWidth(), dangerZone.getWidth(), 1);
                assertEquals(wide, name.getWidth() > 1000);
                assertEquals(wide, description.getHeight() > 180);
                snapshot(scene, wide ? "group-general-wide" : "group-general-compact");
            });
        }
    }

    @Test
    void reportCalendarsUseReadableNavigationAndDayStatesInBothThemes(FxRobot robot) {
        var selected = java.time.LocalDate.of(2026, 11, 21);
        for (Theme theme : Theme.values()) {
            robot.interact(() -> {
                themes.setTheme(theme);
                views.show(View.REPORTS);
                Parent root = stage.getScene().getRoot();
                root.applyCss();
                root.layout();
                DatePicker picker = (DatePicker) root.lookup("#endDatePicker");
                picker.setValue(selected);
                picker.show();
            });
            robot.interact(() -> {
                var popup = Window.getWindows().stream().filter(Window::isShowing)
                        .map(window -> window.getScene().getRoot().lookup(".date-picker-popup"))
                        .filter(Region.class::isInstance).map(Region.class::cast)
                        .findFirst().orElseThrow();
                try {
                    popup.applyCss();
                    popup.layout();
                    assertTrue(popup.lookupAll(".week-number-cell").stream().noneMatch(Node::isVisible));
                    var day = (DateCell) popup.lookup(".day-cell.selected");
                    var arrow = (Region) popup.lookup(".spinner .left-arrow");
                    var next = (Button) popup.lookup(".spinner > .right-button");
                    assertEquals("21", day.getText());
                    assertTrue(day.getWidth() >= 38 && day.getHeight() >= 36);
                    assertTrue(next.getWidth() >= 32 && next.getHeight() >= 32);
                    assertColor(theme == Theme.LIGHT ? "#5B21B6" : "#C4B5FD", background(day));
                    assertColor(theme == Theme.LIGHT ? "#211B2E" : "#F5F0FF", background(arrow));
                    next.fire();
                    assertNull(popup.lookup(".day-cell.selected"));
                } finally {
                    ((DatePicker) stage.getScene().lookup("#endDatePicker")).hide();
                }
            });
        }
    }

    @Test
    void everyExistingViewLoadsInBothThemes(FxRobot robot) {
        robot.interact(
                () -> {
                    for (Theme theme : Theme.values()) {
                        themes.setTheme(theme);
                        for (View view : View.values()) {
                            views.show(view);
                            Parent root = stage.getScene().getRoot();
                            root.applyCss();
                            root.layout();
                            assertTrue(
                                    root.getStyleClass().contains(theme.styleClass()), view.name());
                            assertReadableLabels(
                                    root,
                                    theme == Theme.LIGHT
                                            ? Color.web("#FAF8FF")
                                            : Color.web("#191423"));
                            if (root.lookup(".theme-selector") instanceof ThemeSelector selector) {
                                assertEquals(theme, selector.getValue(), view.name());
                            }
                        }
                    }
                });
    }

    private static void assertReadableLabels(Node node, Color parentBackground) {
        if (!node.isVisible() || node.isDisabled() || node.getOpacity() < 1) {
            return;
        }
        Color currentBackground = parentBackground;
        if (node instanceof Region region && region.getBackground() != null) {
            for (var fill : region.getBackground().getFills()) {
                if (fill.getFill() instanceof Color color && color.getOpacity() == 1) {
                    currentBackground = color;
                }
            }
        }
        if (node instanceof Labeled label
                && label.getText() != null
                && !label.getText().isBlank()
                && label.getTextFill() instanceof Color foreground) {
            try {
                assertContrast(foreground, currentBackground, 4.5);
            } catch (AssertionError failure) {
                throw new AssertionError(label.getText() + " " + label.getStyleClass(), failure);
            }
        }
        if (node instanceof Parent parent) {
            for (Node child : parent.getChildrenUnmodifiable()) {
                assertReadableLabels(child, currentBackground);
            }
        }
    }

    @Test
    void registrationMessagesWrapWithoutTruncationInSmallWindows(FxRobot robot)
            throws ApiException {
        when(authApi.register("test@example.invalid", "ValidPass123!"))
                .thenThrow(new ApiException(ApiErrorKind.NETWORK, "register", null));

        for (Theme theme : Theme.values()) {
            for (int width : new int[] {480, 360}) {
                robot.interact(
                        () -> {
                            themes.setTheme(theme);
                            views.show(View.REGISTER);
                            stage.setWidth(width);
                            stage.setHeight(600);
                            Scene scene = stage.getScene();
                            scene.getRoot().applyCss();
                            scene.getRoot().layout();
                            ((TextInputControl) scene.lookup("#emailField"))
                                    .setText("test@example.invalid");
                            ((TextInputControl) scene.lookup("#passwordField"))
                                    .setText("ValidPass123!");
                            ((TextInputControl) scene.lookup("#confirmPasswordField"))
                                    .setText("ValidPass123!");
                            ((Button) scene.lookup("#registerButton")).fire();
                        });
                org.testfx.util.WaitForAsyncUtils.waitForFxEvents();
                robot.interact(
                        () -> {
                            Parent root = stage.getScene().getRoot();
                            root.applyCss();
                            root.layout();
                            Label error = (Label) root.lookup("#errorLabel");
                            Label hint = (Label) root.lookup("#passwordHintLabel");
                            assertTrue(root.lookup("#errorBox").isVisible());
                            assertEquals(AuthMessages.PASSWORD_RULE, hint.getText());
                            assertLabelIsComplete(error);
                            assertLabelIsComplete(hint);
                            ScrollPane scroll = (ScrollPane) root;
                            assertTrue(
                                    scroll.getContent().getLayoutBounds().getHeight()
                                            > scroll.getViewportBounds().getHeight());
                            assertTrue(
                                    scroll.getContent().getLayoutBounds().getWidth()
                                            <= scroll.getViewportBounds().getWidth() + 1);
                            snapshot(
                                    stage.getScene(),
                                    "register-error-" + theme.name().toLowerCase() + "-" + width);
                        });
            }
        }
    }

    private static void assertLabelIsComplete(Label label) {
        assertTrue(label.isWrapText());
        assertTrue(label.getHeight() >= label.prefHeight(label.getWidth()) - .5);
        Text renderedText = (Text) label.lookup(".text");
        assertEquals(label.getText(), renderedText.getText());
        assertTrue(label.getHeight() > label.getFont().getSize() * 1.5);
    }

    @Test
    void verificationErrorAndFooterLinksStayCompleteAndCentered(FxRobot robot) throws ApiException {
        UUID attempt = UUID.randomUUID();
        when(authApi.verifyEmail(attempt, "12345678"))
                .thenThrow(new ApiException(ApiErrorKind.VALIDATION, "verify-email", 400, null));

        for (Theme theme : Theme.values()) {
            for (int width : new int[] {480, 360}) {
                robot.interact(
                        () -> {
                            themes.setTheme(theme);
                            views.show(
                                    View.VERIFY_ACCOUNT,
                                    new VerifyAccountParams(
                                            "test@example.invalid",
                                            attempt,
                                            Instant.now().plusSeconds(600),
                                            true));
                            stage.setWidth(width);
                            stage.setHeight(600);
                            Parent root = stage.getScene().getRoot();
                            root.applyCss();
                            root.layout();
                            ((TextInputControl) root.lookup("#codeField")).setText("12345678");
                            ((Button) root.lookup("#verifyButton")).fire();
                        });
                org.testfx.util.WaitForAsyncUtils.waitForFxEvents();
                robot.interact(
                        () -> {
                            Parent root = stage.getScene().getRoot();
                            root.applyCss();
                            root.layout();
                            Label error = (Label) root.lookup("#errorLabel");
                            assertEquals(AuthMessages.INVALID_CODE, error.getText());
                            assertLabelIsComplete(error);
                            Region card = (Region) root.lookup(".auth-card");
                            double center = card.localToScene(card.getLayoutBounds()).getCenterX();
                            for (String id :
                                    new String[] {"#restartRegistrationLink", "#backToLoginLink"}) {
                                Hyperlink link = (Hyperlink) root.lookup(id);
                                assertEquals(
                                        link.getText(), ((Text) link.lookup(".text")).getText());
                                assertEquals(
                                        center,
                                        link.localToScene(link.getLayoutBounds()).getCenterX(),
                                        1);
                            }
                            ScrollPane scroll = (ScrollPane) root;
                            scroll.setVvalue(1);
                            root.layout();
                            snapshot(
                                    stage.getScene(),
                                    "verification-footer-"
                                            + theme.name().toLowerCase()
                                            + "-"
                                            + width);
                        });
            }
        }
    }

    @Test
    void existingMessageBoxesDoNotTruncateLongText(FxRobot robot) {
        String message =
                "No fue posible completar la operación. Revisa los datos y la conexión con el"
                        + " servidor antes de volver a intentarlo. Los cambios todavía no se"
                        + " guardaron.";
        robot.interact(
                () -> {
                    stage.setWidth(480);
                    stage.setHeight(600);
                    for (Theme theme : Theme.values()) {
                        themes.setTheme(theme);
                        for (View view : View.values()) {
                            views.show(view);
                            Parent root = stage.getScene().getRoot();
                            root.applyCss();
                            root.layout();
                            for (Node node :
                                    root.lookupAll(
                                            ".alert-text, .info-text, .success-text,"
                                                    + " .field-error-text")) {
                                if (!(node instanceof Label label)) {
                                    continue;
                                }
                                Parent container = label.getParent();
                                container.setVisible(true);
                                container.setManaged(true);
                                for (Node ancestor = container.getParent();
                                        ancestor != null;
                                        ancestor = ancestor.getParent()) {
                                    if (ancestor.getId() != null && !ancestor.isVisible()) {
                                        ancestor.setVisible(true);
                                        ancestor.setManaged(true);
                                    }
                                }
                                label.setText(message);
                                root.applyCss();
                                root.layout();
                                try {
                                    assertLabelIsComplete(label);
                                    var bounds = label.localToScene(label.getLayoutBounds());
                                    assertTrue(bounds.getMinX() >= -1);
                                    assertTrue(bounds.getMaxX() <= stage.getScene().getWidth() + 1);
                                } catch (AssertionError failure) {
                                    throw new AssertionError(
                                            view.name() + " / " + label.getId(), failure);
                                }
                                container.setVisible(false);
                                container.setManaged(false);
                            }
                        }
                    }
                });
    }

    @Test
    void savedAppearanceIsReadableFromAnotherJvm(FxRobot robot) throws Exception {
        robot.interact(() -> themes.setTheme(Theme.DARK));
        Process process =
                new ProcessBuilder(
                                Path.of(System.getProperty("java.home"), "bin", "java").toString(),
                                "-cp",
                                System.getProperty("java.class.path"),
                                ThemePreferenceProbe.class.getName(),
                                preferences.absolutePath())
                        .redirectErrorStream(true)
                        .start();
        try {
            assertTrue(process.waitFor(10, TimeUnit.SECONDS));
            assertEquals(0, process.exitValue());
            assertEquals("DARK", new String(process.getInputStream().readAllBytes()).strip());
        } finally {
            process.destroyForcibly();
        }
        robot.interact(() -> assertEquals(Theme.DARK, new ThemeManager(preferences).getTheme()));
    }

    private static Color background(javafx.scene.Node node) {
        return (Color) ((Region) node).getBackground().getFills().getFirst().getFill();
    }

    private static void assertColor(String expected, Color actual) {
        assertEquals(Color.web(expected), actual);
    }

    private static void assertContrast(Color foreground, Color background, double minimum) {
        double first = luminance(foreground);
        double second = luminance(background);
        double ratio = (Math.max(first, second) + .05) / (Math.min(first, second) + .05);
        assertTrue(ratio >= minimum, () -> "Contrast " + ratio + " below " + minimum);
    }

    private static double luminance(Color color) {
        return .2126 * linear(color.getRed())
                + .7152 * linear(color.getGreen())
                + .0722 * linear(color.getBlue());
    }

    private static double linear(double channel) {
        return channel <= .04045 ? channel / 12.92 : Math.pow((channel + .055) / 1.055, 2.4);
    }

    private static void snapshot(Scene scene, String name) {
        try {
            Path directory = Path.of("target", "theme-previews");
            Files.createDirectories(directory);
            WritableImage image = scene.snapshot(null);
            BufferedImage output =
                    new BufferedImage(
                            (int) image.getWidth(),
                            (int) image.getHeight(),
                            BufferedImage.TYPE_INT_ARGB);
            for (int y = 0; y < image.getHeight(); y++) {
                for (int x = 0; x < image.getWidth(); x++) {
                    output.setRGB(x, y, image.getPixelReader().getArgb(x, y));
                }
            }
            ImageIO.write(output, "png", directory.resolve(name + ".png").toFile());
        } catch (Exception error) {
            throw new AssertionError("Cannot capture theme preview", error);
        }
    }
}
