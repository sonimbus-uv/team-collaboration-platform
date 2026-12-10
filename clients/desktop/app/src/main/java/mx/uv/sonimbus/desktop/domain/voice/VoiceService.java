package mx.uv.sonimbus.desktop.domain.voice;

import java.util.List;
import java.util.Objects;

public final class VoiceService {

    private final VoiceTokenGateway tokens;
    private final VoiceClient client;
    private volatile String currentChannelId;

    public VoiceService(VoiceTokenGateway tokens, VoiceClient client) {
        this.tokens = Objects.requireNonNull(tokens);
        this.client = Objects.requireNonNull(client);
    }

    public void join(String channelId) throws VoiceException {
        Objects.requireNonNull(channelId);
        if (channelId.equals(currentChannelId) && inCall()) {
            return;
        }
        if (client.state() != VoiceState.DISCONNECTED) {
            client.disconnect();
        }
        currentChannelId = channelId;
        client.connect(tokens.issue(channelId));
    }

    public boolean inCall() {
        VoiceState state = client.state();
        return state == VoiceState.CONNECTING
                || state == VoiceState.CONNECTED
                || state == VoiceState.LISTEN_ONLY
                || state == VoiceState.RECONNECTING;
    }

    public boolean isCurrentChannel(String channelId) {
        return channelId.equals(currentChannelId);
    }

    public void leave() {
        currentChannelId = null;
        client.disconnect();
    }

    public void setMicrophoneMuted(boolean muted) {
        if (client.state() == VoiceState.LISTEN_ONLY) {
            return;
        }
        client.setMicrophoneMuted(muted);
    }

    public void setCameraEnabled(boolean enabled) throws VoiceException {
        if (client.state() == VoiceState.LISTEN_ONLY) {
            return;
        }
        client.setCameraEnabled(enabled);
    }

    public VoiceState state() {
        return client.state();
    }

    public List<VoiceParticipant> participants() {
        return client.participants();
    }

    public void addListener(VoiceListener listener) {
        client.addListener(listener);
    }

    public void removeListener(VoiceListener listener) {
        client.removeListener(listener);
    }
}
