package mx.uv.sonimbus.desktop.domain.voice;

import java.util.List;

public interface VoiceClient {

    void connect(VoiceCredentials credentials) throws VoiceException;

    void disconnect();

    void setMicrophoneMuted(boolean muted);

    void setCameraEnabled(boolean enabled) throws VoiceException;

    VoiceState state();

    List<VoiceParticipant> participants();

    void addListener(VoiceListener listener);

    void removeListener(VoiceListener listener);
}
