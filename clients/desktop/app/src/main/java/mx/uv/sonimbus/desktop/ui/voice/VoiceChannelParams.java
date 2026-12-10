package mx.uv.sonimbus.desktop.ui.voice;

import java.util.function.Consumer;
import mx.uv.sonimbus.desktop.data.core.Channel;
import mx.uv.sonimbus.desktop.data.core.Group;

public record VoiceChannelParams(Group group, Channel channel, Consumer<Channel> accessLost) {
    public VoiceChannelParams(Group group, Channel channel) {
        this(group, channel, ignored -> { });
    }
}
