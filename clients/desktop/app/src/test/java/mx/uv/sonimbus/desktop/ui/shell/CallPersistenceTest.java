package mx.uv.sonimbus.desktop.ui.shell;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Consumer;
import javafx.application.Platform;
import javafx.scene.control.Button;
import javafx.scene.control.ListView;
import javafx.stage.Stage;
import mx.uv.sonimbus.desktop.data.core.Channel;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.Group;
import mx.uv.sonimbus.desktop.data.core.Profile;
import mx.uv.sonimbus.desktop.data.realtime.ChannelConnection;
import mx.uv.sonimbus.desktop.data.realtime.RealtimeClient;
import mx.uv.sonimbus.desktop.data.voice.FakeVoiceClient;
import mx.uv.sonimbus.desktop.domain.reports.ReportGateway;
import mx.uv.sonimbus.desktop.domain.voice.VoiceCredentials;
import mx.uv.sonimbus.desktop.domain.voice.VoiceService;
import mx.uv.sonimbus.desktop.domain.voice.VoiceState;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.navigation.ControllerFactory;
import mx.uv.sonimbus.desktop.ui.navigation.View;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;
import mx.uv.sonimbus.desktop.ui.theme.ThemeManager;
import mx.uv.sonimbus.desktop.ui.voice.VoiceActions;
import java.util.UUID;
import java.util.prefs.Preferences;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.testfx.api.FxRobot;
import org.testfx.framework.junit5.ApplicationExtension;
import org.testfx.framework.junit5.Start;
import org.testfx.util.WaitForAsyncUtils;

@ExtendWith(ApplicationExtension.class)
class CallPersistenceTest {

    private static final Group GROUP =
            new Group("g1", "Equipo", null, null, "owner", "member", null, "2026-11-21T12:00:00Z");
    private static final Channel CHANNEL =
            new Channel("c1", "g1", "voz", null, "voice", "member", "2026-11-21T12:00:00Z");

    private final VoiceService voice = new VoiceService(
            channelId -> new VoiceCredentials("jwt", "ws://h", Instant.parse("2030-01-01T00:00:00Z")),
            new FakeVoiceClient("Yo", List.of()));
    private Stage stage;
    private final Preferences preferences =
            Preferences.userRoot().node("/sonimbus-call-persistence-test/" + UUID.randomUUID());
    private ViewManager views;
    private final AtomicReference<Consumer<String>> membershipRevoked = new AtomicReference<>();

    @AfterEach
    void cleanPreferences() throws Exception {
        preferences.removeNode();
        preferences.flush();
    }

    @Start
    void start(Stage stage) throws Exception {
        this.stage = stage;
        CoreApi core = mock(CoreApi.class);
        when(core.myAuthProfile()).thenReturn(Optional.of(new Profile("me", "Yo", null, null)));
        when(core.listGroups()).thenReturn(List.of(GROUP));
        when(core.listChannels(GROUP.id())).thenReturn(List.of(CHANNEL));
        RealtimeClient realtime = mock(RealtimeClient.class);
        when(realtime.membership(org.mockito.ArgumentMatchers.eq("me"), org.mockito.ArgumentMatchers.any(),
                org.mockito.ArgumentMatchers.any())).thenAnswer(call -> {
                    membershipRevoked.set(call.getArgument(2));
                    return mock(ChannelConnection.class);
                });
        ControllerFactory controllers = new ControllerFactory();
        views = new ViewManager(stage, controllers, new ThemeManager(preferences));
        controllers
                .register(CoreApi.class, core)
                .register(RealtimeClient.class, realtime)
                .register(ReportGateway.class, mock(ReportGateway.class))
                .register(VoiceService.class, voice)
                .register(VoiceActions.class, new VoiceActions(voice, Runnable::run, Platform::runLater))
                .register(BackgroundTasks.class, new BackgroundTasks(Runnable::run, Platform::runLater));
        views.show(View.MAIN);
        stage.show();
    }

    private Button leaveCallButton() {
        return (Button) stage.getScene().lookup("#leaveCallButton");
    }

    @Test
    void theCallSurvivesNavigationUntilItsLeaveButtonIsPressed(FxRobot robot) throws Exception {
        voice.join("c1");
        WaitForAsyncUtils.waitForFxEvents();

        robot.interact(() -> views.showContent(View.REPORTS));

        assertEquals(VoiceState.CONNECTED, voice.state());
        assertTrue(leaveCallButton().isVisible());

        robot.interact(() -> leaveCallButton().fire());

        assertEquals(VoiceState.DISCONNECTED, voice.state());
        assertFalse(leaveCallButton().isVisible());
    }

    @Test
    void leavingTheShellEndsTheCall(FxRobot robot) throws Exception {
        voice.join("c1");

        robot.interact(() -> stage.getScene().setRoot(new javafx.scene.layout.Pane()));

        assertEquals(VoiceState.DISCONNECTED, voice.state());
    }

    @Test
    void expulsionRemovesTheGroupAndItsChannelsAndEndsItsCall(FxRobot robot) {
        WaitForAsyncUtils.waitForFxEvents();
        var groups = (ListView<?>) stage.getScene().lookup("#groupsList");
        var channels = (ChannelList) stage.getScene().lookup("#voiceChannelsList");
        robot.interact(() -> groups.getSelectionModel().selectFirst());
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> ((Button) channels.getChildren().getFirst()).fire());
        WaitForAsyncUtils.waitForFxEvents();
        assertEquals(VoiceState.CONNECTED, voice.state());

        membershipRevoked.get().accept(GROUP.id());
        WaitForAsyncUtils.waitForFxEvents();

        assertTrue(groups.getItems().isEmpty());
        assertTrue(channels.channels().isEmpty());
        assertEquals(VoiceState.DISCONNECTED, voice.state());
    }
}
