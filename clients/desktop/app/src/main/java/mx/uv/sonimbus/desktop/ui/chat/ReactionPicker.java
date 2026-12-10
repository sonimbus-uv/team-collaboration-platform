package mx.uv.sonimbus.desktop.ui.chat;

import java.util.function.Consumer;
import javafx.scene.Node;
import javafx.scene.control.Button;
import javafx.scene.control.ContextMenu;
import javafx.scene.control.CustomMenuItem;
import javafx.scene.control.MenuItem;
import javafx.scene.control.Tooltip;
import javafx.scene.layout.GridPane;

final class ReactionPicker {

    private static final int COLUMNS = 4;
    private static final int ICON_SIZE = 42;

    private ReactionPicker() {
    }

    static void show(Node anchor, double screenX, double screenY, Consumer<String> onSelect, Runnable onOther) {
        ContextMenu popup = new ContextMenu();
        GridPane grid = new GridPane();
        grid.getStyleClass().add("reaction-picker-grid");
        grid.setAccessibleText("Reacciones predeterminadas");
        var choices = ReactionArtwork.expressions();
        for (int index = 0; index < choices.size(); index++) {
            ReactionArtwork choice = choices.get(index);
            Button button = new Button();
            button.setGraphic(choice.graphic(ICON_SIZE));
            button.getStyleClass().add("reaction-picker-choice");
            button.setAccessibleText(choice.label());
            button.setTooltip(new Tooltip(choice.label()));
            button.setOnAction(event -> {
                popup.hide();
                onSelect.accept(choice.emoji());
            });
            grid.add(button, index % COLUMNS, index / COLUMNS);
        }
        MenuItem other = new MenuItem("Usar otro emoji…");
        other.setOnAction(event -> onOther.run());
        popup.getItems().setAll(new CustomMenuItem(grid, false), other);
        popup.show(anchor, screenX, screenY);
    }
}
