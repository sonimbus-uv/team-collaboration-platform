package mx.uv.sonimbus.desktop.domain.voice;

public interface VoiceListener {

    default void stateChanged(VoiceState state) {
    }

    default void participantJoined(VoiceParticipant participant) {
    }

    default void participantLeft(String participantId) {
    }

    default void participantMuted(String participantId, boolean muted) {
    }

    default void participantCameraChanged(String participantId, boolean enabled) {
    }
}
