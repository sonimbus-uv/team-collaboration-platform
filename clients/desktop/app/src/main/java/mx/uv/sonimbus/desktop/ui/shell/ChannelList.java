package mx.uv.sonimbus.desktop.ui.shell;

import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;
import java.util.function.Predicate;
import javafx.css.PseudoClass;
import javafx.scene.control.Button;
import javafx.scene.control.ContextMenu;
import javafx.scene.control.Label;
import javafx.scene.control.MenuItem;
import javafx.scene.layout.StackPane;
import javafx.scene.layout.VBox;
import javafx.scene.shape.SVGPath;
import mx.uv.sonimbus.desktop.data.core.Channel;

public final class ChannelList extends VBox {

    private static final PseudoClass SELECTED = PseudoClass.getPseudoClass("selected");

    private List<Channel> channels = List.of();
    private String selectedId;
    private Actions actions;

    record Actions(Consumer<Channel> open, Predicate<Channel> canManage,
                   Consumer<Channel> edit, Consumer<Channel> delete) {
    }

    void configure(Actions channelActions) {
        actions = channelActions;
    }

    public List<Channel> channels() {
        return channels;
    }

    public void setChannels(List<Channel> updated) {
        channels = List.copyOf(updated);
        getChildren().setAll(channels.stream().map(this::createRow).toList());
    }

    void replace(Channel updated) {
        var replacement = new ArrayList<>(channels);
        for (int index = 0; index < replacement.size(); index++) {
            if (replacement.get(index).id().equals(updated.id())) {
                replacement.set(index, updated);
                channels = List.copyOf(replacement);
                getChildren().set(index, createRow(updated));
                return;
            }
        }
    }

    void remove(Channel channel) {
        setChannels(channels.stream().filter(item -> !item.id().equals(channel.id())).toList());
    }

    void select(Channel channel) {
        selectedId = channel == null ? null : channel.id();
        for (var node : getChildren()) {
            var row = (ChannelRow) node;
            row.pseudoClassStateChanged(SELECTED, row.channel.id().equals(selectedId));
        }
    }

    void refreshPermissions() {
        for (var node : getChildren()) {
            var row = (ChannelRow) node;
            row.setContextMenu(actions.canManage().test(row.channel) ? row.menu : null);
        }
    }

    private ChannelRow createRow(Channel channel) {
        var row = new ChannelRow(channel, actions);
        row.pseudoClassStateChanged(SELECTED, channel.id().equals(selectedId));
        row.setContextMenu(actions.canManage().test(channel) ? row.menu : null);
        return row;
    }

    private static final class ChannelRow extends Button {

        private final Channel channel;
        private final ContextMenu menu;

        private ChannelRow(Channel channel, Actions actions) {
            super(channel.name());
            this.channel = channel;
            getStyleClass().add("channel-row");
            setAccessibleText((channel.isText() ? "Canal de texto " : "Canal de voz ") + channel.name());
            setWrapText(true);
            setMinSize(0, USE_PREF_SIZE);
            setMaxWidth(Double.MAX_VALUE);
            setGraphic(channelIcon(channel.isText()));
            setOnAction(event -> actions.open().accept(channel));

            MenuItem edit = new MenuItem("Editar canal");
            edit.setOnAction(event -> actions.edit().accept(channel));
            MenuItem delete = new MenuItem("Eliminar canal");
            delete.setOnAction(event -> actions.delete().accept(channel));
            menu = new ContextMenu(edit, delete);
        }

        private static StackPane channelIcon(boolean textChannel) {
            StackPane icon = new StackPane();
            icon.getStyleClass().add("sidebar-channel-icon");
            if (textChannel) {
                Label hash = new Label("#");
                hash.getStyleClass().add("sidebar-channel-hash");
                icon.getChildren().add(hash);
            } else {
                SVGPath rings = new SVGPath();
                rings.setContent("M8 1a7 7 0 1 1 0 14a7 7 0 1 1 0-14z M8 4a4 4 0 1 1 0 8a4 4 0 1 1 0-8z");
                rings.getStyleClass().add("sidebar-resource-icon");
                icon.getChildren().add(rings);
            }
            return icon;
        }
    }
}
