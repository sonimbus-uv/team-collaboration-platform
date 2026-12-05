package mx.uv.sonimbus.desktop.ui.chat;

import mx.uv.sonimbus.desktop.data.core.Channel;
import mx.uv.sonimbus.desktop.data.core.Group;

public record TextChannelParams(Group group, Channel channel, String messageId) {
    public TextChannelParams(Group group, Channel channel) {
        this(group, channel, null);
    }
}
