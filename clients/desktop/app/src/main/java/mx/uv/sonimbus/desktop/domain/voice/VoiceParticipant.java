package mx.uv.sonimbus.desktop.domain.voice;

import java.util.Objects;

public record VoiceParticipant(
        String id, String name, boolean local, boolean microphoneMuted, boolean cameraEnabled) {

    public VoiceParticipant {
        Objects.requireNonNull(id);
        Objects.requireNonNull(name);
    }

    public VoiceParticipant withMicrophoneMuted(boolean muted) {
        return new VoiceParticipant(id, name, local, muted, cameraEnabled);
    }

    public VoiceParticipant withCameraEnabled(boolean enabled) {
        return new VoiceParticipant(id, name, local, microphoneMuted, enabled);
    }
}
