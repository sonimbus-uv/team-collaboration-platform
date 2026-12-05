package mx.uv.sonimbus.desktop.domain.voice;

import java.util.Objects;

public record VideoImage(int width, int height, byte[] bgra) {

    private static final int BYTES_PER_PIXEL = 4;

    public VideoImage {
        Objects.requireNonNull(bgra);
        if (width <= 0 || height <= 0 || bgra.length != width * height * BYTES_PER_PIXEL) {
            throw new IllegalArgumentException("invalid video image");
        }
    }
}
