package mx.uv.sonimbus.desktop.data.session;

import com.sun.jna.Platform;
import com.sun.jna.platform.win32.Crypt32Util;
import mx.uv.sonimbus.desktop.domain.session.RefreshTokenStore;

import java.io.IOException;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.Arrays;
import java.util.Optional;
import java.util.UUID;

public final class WindowsRefreshTokenStore implements RefreshTokenStore {
    private static final int MAX_ENCRYPTED_BYTES = 4096;
    private final Path file;

    private WindowsRefreshTokenStore(Path file) {
        this.file = file;
    }

    public static RefreshTokenStore forServer(Path directory, URI authServer) {
        if (!Platform.isWindows()) {
            return RefreshTokenStore.NONE;
        }
        var serverId = UUID.nameUUIDFromBytes(authServer.toString().getBytes(StandardCharsets.UTF_8));
        return new WindowsRefreshTokenStore(directory.resolve("refresh-" + serverId + ".dpapi"));
    }

    @Override
    public Optional<String> read() throws IOException {
        if (Files.notExists(file)) {
            return Optional.empty();
        }
        try (var input = Files.newInputStream(file)) {
            byte[] encrypted = input.readNBytes(MAX_ENCRYPTED_BYTES + 1);
            if (encrypted.length > MAX_ENCRYPTED_BYTES) {
                throw new IOException("Invalid Windows session file");
            }
            byte[] clear = Crypt32Util.cryptUnprotectData(encrypted);
            try {
                return Optional.of(new String(clear, StandardCharsets.US_ASCII));
            } finally {
                Arrays.fill(clear, (byte) 0);
            }
        } catch (RuntimeException failure) {
            throw new IOException("Windows session storage is unavailable", failure);
        }
    }

    @Override
    public void write(String token) throws IOException {
        byte[] clear = token.getBytes(StandardCharsets.US_ASCII);
        byte[] encrypted;
        try {
            encrypted = Crypt32Util.cryptProtectData(clear);
        } catch (RuntimeException failure) {
            throw new IOException("Windows session storage is unavailable", failure);
        } finally {
            Arrays.fill(clear, (byte) 0);
        }

        Files.createDirectories(file.getParent());
        Path temporary = Files.createTempFile(file.getParent(), "refresh-", ".tmp");
        try {
            Files.write(temporary, encrypted);
            Files.move(temporary, file, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } finally {
            Files.deleteIfExists(temporary);
        }
    }

    @Override
    public void clear() throws IOException {
        Files.deleteIfExists(file);
    }
}
