package mx.uv.sonimbus.desktop.domain.session;

import java.io.IOException;
import java.util.Optional;

public interface RefreshTokenStore {
    RefreshTokenStore NONE = new RefreshTokenStore() {};

    default Optional<String> read() throws IOException {
        return Optional.empty();
    }

    default void write(String token) throws IOException {}

    default void clear() throws IOException {}
}
