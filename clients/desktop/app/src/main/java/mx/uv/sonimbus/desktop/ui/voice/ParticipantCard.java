package mx.uv.sonimbus.desktop.ui.voice;

import javafx.scene.Node;
import javafx.scene.control.Label;
import javafx.scene.image.ImageView;
import javafx.scene.layout.StackPane;
import javafx.scene.layout.VBox;
import javafx.scene.shape.SVGPath;
import mx.uv.sonimbus.desktop.domain.voice.VoiceParticipant;
import mx.uv.sonimbus.desktop.ui.common.Initials;

final class ParticipantCard {

    static final String MICROPHONE_ICON =
            "M12 3a3 3 0 0 1 3 3v5a3 3 0 0 1-6 0V6a3 3 0 0 1 3-3Z M5 11a7 7 0 0 0 14 0M12 18v3";
    static final String MICROPHONE_OFF_ICON = MICROPHONE_ICON + " M3 3L21 21";

    private ParticipantCard() {
    }

    static final double VIDEO_WIDTH = 224;
    static final double VIDEO_HEIGHT = 126;

    static VBox of(VoiceParticipant participant, ImageView video) {
        Label initials = new Label(Initials.of(participant.name()));
        initials.getStyleClass().add("avatar-initials");
        StackPane avatar = new StackPane(initials);
        avatar.getStyleClass().add("avatar-large");

        Label name = new Label(participant.name());
        name.getStyleClass().add("participant-name");

        Node picture = participant.cameraEnabled() && video != null ? video : avatar;

        VBox card = new VBox(picture, name, statusChip(participant.microphoneMuted()));
        card.getStyleClass().add("participant-card");
        if (participant.local()) {
            card.getStyleClass().add("self");
        }
        card.setAccessibleText(participant.name() + ", " + statusText(participant.microphoneMuted()));
        return card;
    }

    static String statusText(boolean muted) {
        return muted ? VoiceMessages.MUTED : VoiceMessages.MICROPHONE_ACTIVE;
    }

    private static Label statusChip(boolean muted) {
        SVGPath icon = new SVGPath();
        icon.setContent(muted ? MICROPHONE_OFF_ICON : MICROPHONE_ICON);
        icon.getStyleClass().addAll("icon-stroke", "icon-small");
        Label chip = new Label(statusText(muted), icon);
        chip.getStyleClass().addAll("status-chip", muted ? "status-danger" : "status-success");
        return chip;
    }
}
