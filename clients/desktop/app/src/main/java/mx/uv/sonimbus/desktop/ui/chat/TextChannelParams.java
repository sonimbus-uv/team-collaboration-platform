package mx.uv.sonimbus.desktop.ui.chat;

import java.util.function.Consumer;
import mx.uv.sonimbus.desktop.data.core.Channel;
import mx.uv.sonimbus.desktop.data.core.Group;

public record TextChannelParams(Group group, Channel channel, String messageId, Consumer<Channel> accessLost) {
    public TextChannelParams(Group group, Channel channel) {
        this(group, channel, null);
    }

    public TextChannelParams(Group group, Channel channel, String messageId) {
        this(group, channel, messageId, ignored -> { });
    }
}
