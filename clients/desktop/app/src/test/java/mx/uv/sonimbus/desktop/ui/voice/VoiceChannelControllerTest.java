package mx.uv.sonimbus.desktop.ui.voice;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.net.URL;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.List;
import java.util.Queue;
import java.util.Set;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.stream.Collectors;
import javafx.fxml.FXMLLoader;
import javafx.scene.Parent;
import javafx.scene.Scene;
import javafx.scene.control.Label;
import javafx.scene.control.ToggleButton;
import javafx.scene.layout.Pane;
import javafx.scene.layout.TilePane;
import javafx.stage.Stage;
import mx.uv.sonimbus.desktop.data.core.Channel;
import mx.uv.sonimbus.desktop.data.core.Group;
import mx.uv.sonimbus.desktop.data.voice.FakeVoiceClient;
import mx.uv.sonimbus.desktop.domain.voice.VideoImage;
import mx.uv.sonimbus.desktop.domain.voice.VoiceCredentials;
import mx.uv.sonimbus.desktop.domain.voice.VoiceError;
import mx.uv.sonimbus.desktop.domain.voice.VoiceException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceParticipant;
import mx.uv.sonimbus.desktop.domain.voice.VoiceService;
import mx.uv.sonimbus.desktop.domain.voice.VoiceState;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.navigation.ControllerFactory;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.testfx.api.FxRobot;
import org.testfx.framework.junit5.ApplicationExtension;
import org.testfx.framework.junit5.Start;
import org.testfx.framework.junit5.Stop;
import org.testfx.util.WaitForAsyncUtils;

@ExtendWith(ApplicationExtension.class)
class VoiceChannelControllerTest {

    private static final Group GROUP =
            new Group("g1", "Equipo", null, null, "u1", "member", null, "2026-11-21T12:00:00Z");
    private static final Channel CHANNEL =
            new Channel("c1", "g1", "general", null, "voice", "member", "2026-11-21T12:00:00Z");

    private FakeVoiceClient client;
    private VoiceService service;
    private VoiceChannelController controller;
    private Parent root;
    private final AtomicInteger tokens = new AtomicInteger();
    private final Queue<Runnable> deferredVoiceWork = new ArrayDeque<>();
    private boolean deferVoiceWork;
    private Stage ownStage;

    @Start
    void start(Stage sharedStage) throws IOException {
        client = FakeVoiceClient.withDemoParticipants();
        service = new VoiceService(channelId -> {
            tokens.incrementAndGet();
            return new VoiceCredentials("jwt", "ws://h", Instant.parse("2026-11-21T12:05:00Z"));
        }, client);
        ControllerFactory factory = new ControllerFactory()
                .register(VoiceService.class, service)
                .register(VoiceActions.class, new VoiceActions(service, this::runVoiceWork, Runnable::run))
                .register(BackgroundTasks.class, new BackgroundTasks(Runnable::run, Runnable::run));
        URL fxml = getClass().getResource("/mx/uv/sonimbus/desktop/ui/voice/voice-channel.fxml");
        FXMLLoader loader = new FXMLLoader(fxml);
        loader.setControllerFactory(factory);
        root = loader.load();
        controller = loader.getController();
        ownStage = new Stage();
        ownStage.setScene(new Scene(root, 900, 600));
        ownStage.show();
    }

    @Stop
    void stop() {
        ownStage.close();
    }

    private void join(FxRobot robot) {
        robot.interact(() -> controller.setParameters(new VoiceChannelParams(GROUP, CHANNEL)));
    }

    private void runVoiceWork(Runnable operation) {
        if (deferVoiceWork) {
            deferredVoiceWork.add(operation);
        } else {
            operation.run();
        }
    }

    private Label label(String id) {
        return (Label) root.lookup("#" + id);
    }

    private Pane pane(String id) {
        return (Pane) root.lookup("#" + id);
    }

    private ToggleButton muteToggle() {
        return (ToggleButton) root.lookup("#muteToggle");
    }

    private List<String> cardNames() {
        TilePane cards = (TilePane) root.lookup("#participantsPane");
        return cards.getChildren().stream()
                .map(card -> ((Label) card.lookup(".participant-name")).getText())
                .toList();
    }

    @Test
    void joiningShowsEveryParticipantAndTheCount(FxRobot robot) {
        join(robot);

        assertEquals(List.of("Tú", "Ana López", "Luis Ortega"), cardNames());
        assertEquals("PARTICIPANTES (3)", label("participantsCountLabel").getText());
        assertEquals(1, tokens.get());
        assertFalse(pane("noticesBox").isVisible());
        assertFalse(muteToggle().isDisabled());
    }

    @Test
    void ownCardIsMarkedAndStatusChipsReflectTheMicrophone(FxRobot robot) {
        join(robot);

        TilePane cards = (TilePane) root.lookup("#participantsPane");
        assertTrue(cards.getChildren().get(0).getStyleClass().contains("self"));
        assertFalse(cards.getChildren().get(1).getStyleClass().contains("self"));
        Set<String> chips = cards.getChildren().stream()
                .map(card -> ((Label) card.lookup(".status-chip")).getText())
                .collect(Collectors.toSet());
        assertEquals(Set.of("Micrófono activo", "Silenciado"), chips);
    }

    @Test
    void remoteEventsUpdateTheGrid(FxRobot robot) {
        join(robot);

        robot.interact(() -> client.simulateJoin(new VoiceParticipant("p9", "Marta", false, false, false)));
        assertEquals("PARTICIPANTES (4)", label("participantsCountLabel").getText());

        robot.interact(() -> client.simulateLeave("demo-1"));
        assertEquals(List.of("Tú", "Luis Ortega", "Marta"), cardNames());
        assertEquals("PARTICIPANTES (3)", label("participantsCountLabel").getText());
        assertEquals(VoiceState.CONNECTED, service.state());
        assertFalse(muteToggle().isDisabled());
    }

    @Test
    void remoteVideoReplacesTheAvatarUntilTheCameraIsTurnedOff(FxRobot robot) {
        join(robot);

        robot.interact(() -> {
            client.simulateCamera("demo-1", true);
            client.simulateFrame("demo-1", solidFrame());
        });
        WaitForAsyncUtils.waitForFxEvents();

        assertTrue(card(1).lookup(".avatar-large") == null);
        assertTrue(card(1).lookup(".image-view") != null);
        assertTrue(card(2).lookup(".image-view") == null);

        robot.interact(() -> client.simulateCamera("demo-1", false));
        WaitForAsyncUtils.waitForFxEvents();

        assertTrue(card(1).lookup(".image-view") == null);
        assertTrue(card(1).lookup(".avatar-large") != null);
    }

    @Test
    void cameraToggleDrivesTheClient(FxRobot robot) {
        join(robot);
        ToggleButton camera = (ToggleButton) root.lookup("#cameraToggle");

        robot.interact(camera::fire);
        WaitForAsyncUtils.waitForFxEvents();

        assertTrue(client.localCameraEnabled());
        assertEquals("Apagar cámara", camera.getText());

        robot.interact(camera::fire);
        WaitForAsyncUtils.waitForFxEvents();

        assertFalse(client.localCameraEnabled());
        assertEquals("Activar cámara", camera.getText());
    }

    private Pane card(int index) {
        TilePane cards = (TilePane) root.lookup("#participantsPane");
        return (Pane) cards.getChildren().get(index);
    }

    private static VideoImage solidFrame() {
        byte[] pixels = new byte[64 * 48 * 4];
        for (int i = 0; i < pixels.length; i += 4) {
            pixels[i + 1] = (byte) 160;
            pixels[i + 3] = (byte) 255;
        }
        return new VideoImage(64, 48, pixels);
    }

    @Test
    void mutingTogglesTheLabelAndTheClient(FxRobot robot) {
        join(robot);

        robot.interact(() -> {
            muteToggle().fire();
        });
        WaitForAsyncUtils.waitForFxEvents();

        assertTrue(client.localMuted());
        assertEquals("Activar micrófono", muteToggle().getText());
        assertTrue(muteToggle().isSelected());

        robot.interact(() -> muteToggle().fire());
        WaitForAsyncUtils.waitForFxEvents();

        assertFalse(client.localMuted());
        assertEquals("Silenciar", muteToggle().getText());
    }

    @Test
    void unavailableVoiceShowsTheNoticeAndRetryReconnects(FxRobot robot) {
        client.failNextConnect(new VoiceException(VoiceError.UNAVAILABLE));

        join(robot);

        assertTrue(pane("unavailableBox").isVisible());
        assertTrue(pane("noticesBox").isManaged());
        assertTrue(muteToggle().isDisabled());

        robot.interact(() -> robot.lookup("#retryButton").queryButton().fire());
        WaitForAsyncUtils.waitForFxEvents();

        assertFalse(pane("unavailableBox").isVisible());
        assertFalse(pane("noticesBox").isVisible());
        assertEquals(VoiceState.CONNECTED, service.state());
        assertEquals(2, tokens.get());
        assertFalse(muteToggle().isDisabled());
    }

    @Test
    void listenOnlyShowsTheNoticeAndDisablesTheMicrophone(FxRobot robot) {
        client.joinAsListenOnly(true);

        join(robot);

        assertTrue(pane("listenOnlyBox").isVisible());
        assertFalse(pane("unavailableBox").isVisible());
        assertTrue(muteToggle().isDisabled());
    }

    @Test
    void reconnectingDisablesTheMicrophoneUntilConnectedAgain(FxRobot robot) {
        join(robot);

        robot.interact(() -> client.simulateState(VoiceState.RECONNECTING));
        assertTrue(muteToggle().isDisabled());

        robot.interact(() -> client.simulateState(VoiceState.CONNECTED));
        assertFalse(muteToggle().isDisabled());
    }

    @Test
    void connectionLostLaterShowsUnavailable(FxRobot robot) {
        join(robot);

        robot.interact(() -> client.simulateState(VoiceState.UNAVAILABLE));

        assertTrue(pane("unavailableBox").isVisible());
    }

    @Test
    void leavingDisconnectsTheClient(FxRobot robot) {
        join(robot);

        robot.interact(() -> robot.lookup("#leaveButton").queryButton().fire());

        assertEquals(VoiceState.DISCONNECTED, service.state());
        assertTrue(service.participants().isEmpty());
    }

    @Test
    void leaveQueuesDisconnectBehindMicChangeWithoutWaitingOnTheUi(FxRobot robot) {
        join(robot);

        robot.interact(() -> {
            deferVoiceWork = true;
            muteToggle().fire();
            assertTrue(muteToggle().isDisabled());
            robot.lookup("#leaveButton").queryButton().fire();
        });

        assertEquals(VoiceState.CONNECTED, service.state());
        assertEquals(2, deferredVoiceWork.size());
        deferredVoiceWork.remove().run();
        assertTrue(service.participants().getFirst().microphoneMuted());
        deferredVoiceWork.remove().run();
        assertEquals(VoiceState.DISCONNECTED, service.state());
    }

    @Test
    void removingTheViewFromTheSceneKeepsTheCall(FxRobot robot) {
        join(robot);

        robot.interact(() -> root.getScene().setRoot(new Pane()));

        assertEquals(VoiceState.CONNECTED, service.state());
    }
}
