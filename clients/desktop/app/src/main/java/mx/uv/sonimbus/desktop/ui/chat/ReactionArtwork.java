package mx.uv.sonimbus.desktop.ui.chat;

import java.util.List;
import java.util.Objects;
import java.util.Optional;
import javafx.geometry.Rectangle2D;
import javafx.scene.image.Image;
import javafx.scene.image.ImageView;

record ReactionArtwork(String emoji, String label, Rectangle2D viewport) {

    private static final String ATLAS_PATH =
            "/mx/uv/sonimbus/desktop/images/Gemini_Generated_Image_2yeu3k2yeu3k2yeu.png";

    private static final List<ReactionArtwork> EXPRESSIONS = List.of(
            new ReactionArtwork("👋", "Hola", 148, 157, 367, 320),
            new ReactionArtwork("😍", "Me encanta", 641, 157, 293, 281),
            new ReactionArtwork("😡", "Enojo", 1107, 157, 306, 281),
            new ReactionArtwork("👍", "Me gusta", 1599, 174, 267, 251),
            new ReactionArtwork("👎", "No me gusta", 182, 646, 265, 251),
            new ReactionArtwork("😴", "Sueño", 632, 621, 311, 296),
            new ReactionArtwork("🎉", "Buen trabajo", 1092, 621, 337, 300),
            new ReactionArtwork("😮", "Sorpresa", 1589, 626, 289, 281),
            new ReactionArtwork("😢", "Tristeza", 173, 1096, 285, 281),
            new ReactionArtwork("🤔", "Pensando", 636, 1083, 303, 320),
            new ReactionArtwork("😎", "Genial", 1101, 1089, 333, 314),
            new ReactionArtwork("😆", "Risa", 1578, 1096, 297, 281));

    private ReactionArtwork(String emoji, String label, int x, int y, int width, int height) {
        this(emoji, label, new Rectangle2D(x, y, width, height));
    }

    static List<ReactionArtwork> expressions() {
        return EXPRESSIONS;
    }

    static Optional<ReactionArtwork> forEmoji(String emoji) {
        return EXPRESSIONS.stream().filter(artwork -> artwork.emoji().equals(emoji)).findFirst();
    }

    ImageView graphic(double size) {
        ImageView image = new ImageView(Atlas.IMAGE);
        image.setViewport(viewport);
        image.setFitWidth(size);
        image.setFitHeight(size);
        image.setPreserveRatio(true);
        image.setSmooth(true);
        image.setMouseTransparent(true);
        return image;
    }

    private static final class Atlas {
        private static final Image IMAGE = new Image(Objects.requireNonNull(
                ReactionArtwork.class.getResource(ATLAS_PATH)).toExternalForm());
    }
}
