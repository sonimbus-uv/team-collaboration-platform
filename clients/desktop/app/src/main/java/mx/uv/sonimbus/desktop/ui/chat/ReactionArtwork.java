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

    private static final double REFERENCE_WIDTH = 2336;
    private static final double REFERENCE_HEIGHT = 1752;

    private static final List<ReactionArtwork> EXPRESSIONS = List.of(
            new ReactionArtwork("👋", "Hola", 170, 181, 416, 362),
            new ReactionArtwork("😍", "Me encanta", 733, 181, 332, 317),
            new ReactionArtwork("😡", "Enojo", 1264, 181, 347, 317),
            new ReactionArtwork("👍", "Me gusta", 1825, 199, 302, 284),
            new ReactionArtwork("👎", "No me gusta", 208, 738, 301, 284),
            new ReactionArtwork("😴", "Sueño", 722, 709, 353, 336),
            new ReactionArtwork("🎉", "Buen trabajo", 1246, 709, 383, 340),
            new ReactionArtwork("😮", "Sorpresa", 1814, 715, 327, 318),
            new ReactionArtwork("😢", "Tristeza", 198, 1251, 324, 319),
            new ReactionArtwork("🤔", "Pensando", 727, 1236, 343, 363),
            new ReactionArtwork("😎", "Genial", 1257, 1244, 378, 355),
            new ReactionArtwork("😆", "Risa", 1801, 1251, 337, 319));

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
        double scaleX = Atlas.IMAGE.getWidth() / REFERENCE_WIDTH;
        double scaleY = Atlas.IMAGE.getHeight() / REFERENCE_HEIGHT;
        image.setViewport(new Rectangle2D(
                viewport.getMinX() * scaleX, viewport.getMinY() * scaleY,
                viewport.getWidth() * scaleX, viewport.getHeight() * scaleY));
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
