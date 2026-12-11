package mx.uv.sonimbus.desktop.ui.voice;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.ConcurrentHashMap;
import javafx.fxml.FXML;
import javafx.scene.control.Button;
import javafx.scene.Node;
import javafx.scene.control.Label;
import javafx.scene.control.ToggleButton;
import javafx.scene.image.ImageView;
import javafx.scene.image.PixelFormat;
import javafx.scene.image.WritableImage;
import javafx.scene.layout.HBox;
import javafx.scene.layout.TilePane;
import javafx.scene.layout.VBox;
import javafx.scene.shape.SVGPath;
import mx.uv.sonimbus.desktop.domain.voice.VideoImage;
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
    private final VoiceActions actions;
    private final BackgroundTasks tasks;
    private final VoiceListener listener = new RoomListener();
    private final Map<String, VideoImage> pendingFrames = new ConcurrentHashMap<>();
    private final Map<String, ImageView> videos = new HashMap<>();
    private VoiceChannelParams params;
    private ViewManager viewManager;
    private boolean closed;
    private boolean mutePending;
    private boolean cameraPending;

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
    @FXML private ToggleButton cameraToggle;
    @FXML private Button leaveButton;

    public VoiceChannelController(VoiceService voice, VoiceActions actions, BackgroundTasks tasks) {
        this.voice = Objects.requireNonNull(voice);
        this.actions = Objects.requireNonNull(actions);
        this.tasks = Objects.requireNonNull(tasks);
    }

    @FXML
    private void initialize() {
        muteToggle.setDisable(true);
        cameraToggle.setDisable(true);
        participantsPane.sceneProperty().addListener((obs, old, scene) -> {
            if (old != null && scene == null) {
                detach();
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
        mutePending = true;
        showMuteState(muted);
        muteToggle.setDisable(true);
        actions.mute(muted, () -> finishMediaChange(null, false), error -> finishMediaChange(error, false));
    }

    @FXML
    private void onToggleCamera() {
        boolean enabled = cameraToggle.isSelected();
        cameraPending = true;
        showCameraState(enabled);
        cameraToggle.setDisable(true);
        actions.camera(enabled, () -> finishMediaChange(null, true), error -> finishMediaChange(error, true));
    }

    private void finishMediaChange(Throwable error, boolean camera) {
        if (camera) {
            cameraPending = false;
        } else {
            mutePending = false;
        }
        if (!closed) {
            refresh();
            if (error != null) {
                showFailure(error instanceof VoiceException failure ? failure.error() : VoiceError.UNEXPECTED);
            }
        }
    }

    @FXML
    private void onLeave() {
        detach();
        actions.leave();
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
        cameraToggle.setDisable(true);
        showCameraState(false);
        videos.clear();
        String channelId = params.channel().id();
        actions.join(channelId, () -> {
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
                muteToggle.setDisable(mutePending);
                cameraToggle.setDisable(cameraPending);
            }
            case LISTEN_ONLY -> {
                showNotice(listenOnlyBox);
                muteToggle.setDisable(true);
                cameraToggle.setDisable(true);
            }
            case UNAVAILABLE -> showUnavailable(VoiceMessages.UNAVAILABLE);
            case REPLACED -> {
                renderParticipants(List.of());
                showUnavailable(VoiceMessages.REPLACED);
            }
            case CONNECTING, RECONNECTING -> {
                muteToggle.setDisable(true);
                cameraToggle.setDisable(true);
            }
            case DISCONNECTED -> {
                muteToggle.setDisable(true);
                cameraToggle.setDisable(true);
            }
        }
    }

    private void showFailure(VoiceError error) {
        switch (error) {
            case UNAVAILABLE -> showUnavailable(VoiceMessages.UNAVAILABLE);
            case NO_ACCESS -> {
                showUnavailable(VoiceMessages.forError(error));
                params.accessLost().accept(params.channel());
            }
            case SESSION_EXPIRED -> { }
            default -> Dialogs.showError(participantsPane, VoiceMessages.forError(error));
        }
    }

    private void showUnavailable(String message) {
        unavailableLabel.setText(message);
        muteToggle.setDisable(true);
        cameraToggle.setDisable(true);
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
        videos.keySet().retainAll(participants.stream()
                .filter(VoiceParticipant::cameraEnabled)
                .map(VoiceParticipant::id)
                .toList());
        participantsPane.getChildren().setAll(participants.stream()
                .map(participant -> ParticipantCard.of(participant, videos.get(participant.id())))
                .toList());
        participantsCountLabel.setText("PARTICIPANTES (" + participants.size() + ")");
        participants.stream()
                .filter(VoiceParticipant::local)
                .findFirst()
                .ifPresent(local -> {
                    if (!mutePending) {
                        showMuteState(local.microphoneMuted());
                    }
                    if (!cameraPending) {
                        showCameraState(local.cameraEnabled());
                    }
                });
    }

    private void showCameraState(boolean enabled) {
        cameraToggle.setSelected(enabled);
        cameraToggle.setText(enabled ? VoiceMessages.CAMERA_OFF : VoiceMessages.CAMERA_ON);
    }

    private void drawFrame(String participantId) {
        VideoImage frame = pendingFrames.remove(participantId);
        if (closed || frame == null || voice.participants().stream()
                .noneMatch(p -> p.id().equals(participantId) && p.cameraEnabled())) {
            return;
        }
        ImageView view = videos.get(participantId);
        boolean added = view == null;
        if (added) {
            view = new ImageView();
            view.setFitWidth(ParticipantCard.VIDEO_WIDTH);
            view.setFitHeight(ParticipantCard.VIDEO_HEIGHT);
            view.setPreserveRatio(true);
            videos.put(participantId, view);
        }
        WritableImage image = view.getImage() instanceof WritableImage current
                && (int) current.getWidth() == frame.width()
                && (int) current.getHeight() == frame.height()
                ? current
                : new WritableImage(frame.width(), frame.height());
        image.getPixelWriter().setPixels(0, 0, frame.width(), frame.height(),
                PixelFormat.getByteBgraInstance(), frame.bgra(), 0, frame.width() * 4);
        view.setImage(image);
        if (added) {
            renderParticipants(voice.participants());
        }
    }

    private void showMuteState(boolean muted) {
        muteToggle.setSelected(muted);
        muteToggle.setText(muted ? VoiceMessages.UNMUTE : VoiceMessages.MUTE);
        muteIcon.setContent(muted ? ParticipantCard.MICROPHONE_OFF_ICON : ParticipantCard.MICROPHONE_ICON);
    }

    private void detach() {
        if (closed) {
            return;
        }
        closed = true;
        voice.removeListener(listener);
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

        @Override
        public void participantCameraChanged(String participantId, boolean enabled) {
            refreshOnUi();
        }

        @Override
        public void videoFrame(String participantId, VideoImage image) {
            if (pendingFrames.put(participantId, image) == null) {
                tasks.onUi(() -> drawFrame(participantId));
            }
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
