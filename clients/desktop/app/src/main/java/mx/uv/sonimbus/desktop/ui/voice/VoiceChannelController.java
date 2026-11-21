package mx.uv.sonimbus.desktop.ui.voice;

import java.util.List;
import java.util.Objects;
import javafx.fxml.FXML;
import javafx.scene.control.Button;
import javafx.scene.Node;
import javafx.scene.control.Label;
import javafx.scene.control.ToggleButton;
import javafx.scene.layout.HBox;
import javafx.scene.layout.TilePane;
import javafx.scene.layout.VBox;
import javafx.scene.shape.SVGPath;
import mx.uv.sonimbus.desktop.domain.voice.VoiceError;
import mx.uv.sonimbus.desktop.domain.voice.VoiceException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceListener;
import mx.uv.sonimbus.desktop.domain.voice.VoiceParticipant;
import mx.uv.sonimbus.desktop.domain.voice.VoiceService;
import mx.uv.sonimbus.desktop.domain.voice.VoiceState;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.common.Dialogs;
import mx.uv.sonimbus.desktop.ui.navigation.Navigable;
import mx.uv.sonimbus.desktop.ui.navigation.Parameterized;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;

public class VoiceChannelController
        implements Parameterized<VoiceChannelParams>, Navigable {

    private final VoiceService voice;
    private final BackgroundTasks tasks;
    private final VoiceListener listener = new RoomListener();
    private VoiceChannelParams params;
    private ViewManager viewManager;
    private boolean closed;

    @FXML private VBox noticesBox;
    @FXML private HBox unavailableBox;
    @FXML private Label unavailableLabel;
    @FXML private Button retryButton;
    @FXML private HBox listenOnlyBox;
    @FXML private Label listenOnlyLabel;

    @FXML private Label participantsCountLabel;
    @FXML private TilePane participantsPane;

    @FXML private ToggleButton muteToggle;
    @FXML private SVGPath muteIcon;
    @FXML private Button leaveButton;

    public VoiceChannelController(VoiceService voice, BackgroundTasks tasks) {
        this.voice = Objects.requireNonNull(voice);
        this.tasks = Objects.requireNonNull(tasks);
    }

    @FXML
    private void initialize() {
        muteToggle.setDisable(true);
        participantsPane.sceneProperty().addListener((obs, old, scene) -> {
            if (old != null && scene == null) {
                close();
            }
        });
        renderParticipants(List.of());
    }

    @Override
    public Class<VoiceChannelParams> parametersType() {
        return VoiceChannelParams.class;
    }

    @Override
    public void setParameters(VoiceChannelParams parameters) {
        this.params = Objects.requireNonNull(parameters);
        voice.addListener(listener);
        connect();
    }

    @Override
    public void setViewManager(ViewManager viewManager) {
        this.viewManager = viewManager;
    }

    @FXML
    private void onToggleMute() {
        boolean muted = muteToggle.isSelected();
        showMuteState(muted);
        tasks.run(() -> {
            voice.setMicrophoneMuted(muted);
            return null;
        }, ignored -> { }, error -> showFailure(VoiceError.UNEXPECTED));
    }

    @FXML
    private void onLeave() {
        close();
        if (viewManager != null) {
            viewManager.closeContent();
        }
    }

    @FXML
    private void onRetry() {
        connect();
    }

    private void connect() {
        if (params == null || closed) {
            return;
        }
        hideNotices();
        muteToggle.setDisable(true);
        String channelId = params.channel().id();
        tasks.run(() -> {
            voice.join(channelId);
            return null;
        }, ignored -> {
            if (!closed) {
                refresh();
            }
        }, error -> {
            if (!closed) {
                showFailure(error instanceof VoiceException e ? e.error() : VoiceError.UNEXPECTED);
            }
        });
    }

    private void refresh() {
        renderParticipants(voice.participants());
        applyState(voice.state());
    }

    private void applyState(VoiceState state) {
        switch (state) {
            case CONNECTED -> {
                hideNotices();
                muteToggle.setDisable(false);
            }
            case LISTEN_ONLY -> {
                showNotice(listenOnlyBox);
                muteToggle.setDisable(true);
            }
            case UNAVAILABLE -> showUnavailable(VoiceMessages.UNAVAILABLE);
            case CONNECTING, RECONNECTING -> muteToggle.setDisable(true);
            case DISCONNECTED -> { }
        }
    }

    private void showFailure(VoiceError error) {
        switch (error) {
            case UNAVAILABLE -> showUnavailable(VoiceMessages.UNAVAILABLE);
            case SESSION_EXPIRED -> { }
            default -> Dialogs.showError(participantsPane, VoiceMessages.forError(error));
        }
    }

    private void showUnavailable(String message) {
        unavailableLabel.setText(message);
        muteToggle.setDisable(true);
        showNotice(unavailableBox);
    }

    private void showNotice(HBox notice) {
        hideNotices();
        setShown(notice, true);
        setShown(noticesBox, true);
    }

    private void hideNotices() {
        setShown(unavailableBox, false);
        setShown(listenOnlyBox, false);
        setShown(noticesBox, false);
    }

    private static void setShown(Node node, boolean shown) {
        node.setVisible(shown);
        node.setManaged(shown);
    }

    private void renderParticipants(List<VoiceParticipant> participants) {
        participantsPane.getChildren().setAll(participants.stream().map(ParticipantCard::of).toList());
        participantsCountLabel.setText("PARTICIPANTES (" + participants.size() + ")");
        participants.stream()
                .filter(VoiceParticipant::local)
                .findFirst()
                .ifPresent(local -> showMuteState(local.microphoneMuted()));
    }

    private void showMuteState(boolean muted) {
        muteToggle.setSelected(muted);
        muteToggle.setText(muted ? VoiceMessages.UNMUTE : VoiceMessages.MUTE);
        muteIcon.setContent(muted ? ParticipantCard.MICROPHONE_OFF_ICON : ParticipantCard.MICROPHONE_ICON);
    }

    private void close() {
        if (closed) {
            return;
        }
        closed = true;
        voice.removeListener(listener);
        voice.leave();
    }

    private final class RoomListener implements VoiceListener {

        @Override
        public void stateChanged(VoiceState state) {
            tasks.onUi(() -> {
                if (!closed) {
                    applyState(state);
                }
            });
        }

        @Override
        public void participantJoined(VoiceParticipant participant) {
            refreshOnUi();
        }

        @Override
        public void participantLeft(String participantId) {
            refreshOnUi();
        }

        @Override
        public void participantMuted(String participantId, boolean muted) {
            refreshOnUi();
        }

        private void refreshOnUi() {
            tasks.onUi(() -> {
                if (!closed) {
                    renderParticipants(voice.participants());
                }
            });
        }
    }
}
