package mx.uv.sonimbus.desktop.ui.shell;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicReference;
import javafx.application.Platform;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.layout.GridPane;
import javafx.scene.text.Text;
import javafx.stage.Stage;
import javafx.stage.Window;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.core.Channel;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.Group;
import mx.uv.sonimbus.desktop.data.core.MessagePage;
import mx.uv.sonimbus.desktop.data.core.Profile;
import mx.uv.sonimbus.desktop.data.realtime.ChannelConnection;
import mx.uv.sonimbus.desktop.data.realtime.RealtimeClient;
import mx.uv.sonimbus.desktop.domain.outbox.OutboxService;
import mx.uv.sonimbus.desktop.domain.session.SessionService;
import mx.uv.sonimbus.desktop.domain.voice.VoiceService;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.navigation.ControllerFactory;
import mx.uv.sonimbus.desktop.ui.navigation.View;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;
import mx.uv.sonimbus.desktop.ui.voice.VoiceActions;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.testfx.api.FxRobot;
import org.testfx.framework.junit5.ApplicationExtension;
import org.testfx.framework.junit5.Start;
import org.testfx.util.WaitForAsyncUtils;

@ExtendWith(ApplicationExtension.class)
class WelcomeScreenTest {

    private final CoreApi core = mock(CoreApi.class);
    private Stage stage;
    private ViewManager views;

    @Start
    void start(Stage stage) throws Exception {
        this.stage = stage;
        stage.setWidth(980);
        stage.setHeight(700);
        when(core.myAuthProfile()).thenReturn(Optional.of(new Profile("me", "Ana", null, null)));
        RealtimeClient realtime = mock(RealtimeClient.class);
        when(realtime.channel(any(), any())).thenReturn(mock(ChannelConnection.class));
        when(core.listMessages(any(), eq(null), anyInt())).thenReturn(new MessagePage(List.of(), null));
        ControllerFactory controllers = new ControllerFactory()
                .register(CoreApi.class, core)
                .register(RealtimeClient.class, realtime)
                .register(VoiceService.class, mock(VoiceService.class))
                .register(VoiceActions.class, mock(VoiceActions.class))
                .register(OutboxService.class, mock(OutboxService.class))
                .register(SessionService.class, mock(SessionService.class))
                .register(BackgroundTasks.class, new BackgroundTasks(Runnable::run, Platform::runLater));
        views = new ViewManager(stage, controllers);
    }

    @Test
    void anAccountWithoutGroupsCanOpenEitherOnboardingDialog(FxRobot robot) {
        showMain(robot);

        Button join = (Button) stage.getScene().lookup("#welcomeJoinGroupButton");
        Button create = (Button) stage.getScene().lookup("#welcomeCreateGroupButton");
        assertEquals("Unirte", join.getText());
        assertEquals("Unirse a un grupo", openAndCloseDialog(robot, join));
        assertEquals("Crear grupo", openAndCloseDialog(robot, create));
    }

    @Test
    void theWelcomeCardsStackAtNarrowWidths(FxRobot robot) {
        showMain(robot);
        GridPane cards = (GridPane) stage.getScene().lookup("#welcomeCards");

        robot.interact(() -> {
            cards.getScene().getRoot().layout();
            assertEquals(cards.getChildren().getFirst().getLayoutY(), cards.getChildren().getLast().getLayoutY());
            assertDescriptionsAreComplete(cards);
        });
        robot.interact(() -> stage.setWidth(580));
        WaitForAsyncUtils.waitForFxEvents();
        robot.interact(() -> {
            cards.getScene().getRoot().layout();
            assertTrue(cards.getChildren().getLast().getLayoutY() > cards.getChildren().getFirst().getLayoutY(),
                    () -> "Expected a single column at cards width " + cards.getWidth());
            assertDescriptionsAreComplete(cards);
        });
    }

    @Test
    void aWideWindowUsesLargerTypeAndCards(FxRobot robot) {
        robot.interact(() -> stage.setWidth(1520));
        showMain(robot);

        robot.interact(() -> {
            GridPane cards = (GridPane) stage.getScene().lookup("#welcomeCards");
            Label title = (Label) stage.getScene().lookup(".welcome-title");
            assertTrue(cards.getWidth() > 1200);
            assertTrue(title.getFont().getSize() > 50);
            assertDescriptionsAreComplete(cards);
        });
    }

    @Test
    void aReturningMemberOpensGeneralEvenIfItIsNotFirst(FxRobot robot) throws ApiException {
        Group group = new Group("g1", "Equipo", null, null, "owner", "member", null, null);
        Channel project = new Channel("c1", group.id(), "proyecto", null, "text", "member", null);
        Channel general = new Channel("c2", group.id(), "general", null, "text", "member", null);
        when(core.listGroups()).thenReturn(List.of(group));
        when(core.listChannels(group.id())).thenReturn(List.of(project, general));

        showMain(robot);

        assertNull(stage.getScene().lookup("#welcomePane"));
        Label title = (Label) stage.getScene().lookup("#sectionTitleLabel");
        assertEquals("# general", title.getText());
    }

    private void showMain(FxRobot robot) {
        robot.interact(() -> {
            views.show(View.MAIN);
            stage.show();
        });
        WaitForAsyncUtils.waitForFxEvents();
    }

    private static void assertDescriptionsAreComplete(GridPane cards) {
        var descriptions = cards.lookupAll(".welcome-card-description");
        assertEquals(2, descriptions.size());
        for (var node : descriptions) {
            Label label = (Label) node;
            Text rendered = (Text) label.lookup(".text");
            assertEquals(label.getText(), rendered.getText());
            assertTrue(label.getHeight() >= label.prefHeight(label.getWidth()) - 0.5);
        }
    }

    private static String openAndCloseDialog(FxRobot robot, Button action) {
        AtomicReference<String> title = new AtomicReference<>();
        robot.interact(() -> {
            Platform.runLater(() -> Window.getWindows().stream()
                    .filter(Stage.class::isInstance)
                    .map(Stage.class::cast)
                    .filter(dialog -> dialog.getOwner() == action.getScene().getWindow())
                    .findFirst().ifPresent(dialog -> {
                        title.set(dialog.getTitle());
                        dialog.close();
                    }));
            action.fire();
        });
        assertNotNull(title.get());
        return title.get();
    }
}
