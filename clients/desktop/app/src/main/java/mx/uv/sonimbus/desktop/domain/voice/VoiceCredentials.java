package mx.uv.sonimbus.desktop.domain.voice;

import java.time.Instant;
import java.util.Objects;

public record VoiceCredentials(String token, String url, Instant expiresAt) {

    public VoiceCredentials {
        Objects.requireNonNull(token);
        Objects.requireNonNull(url);
        Objects.requireNonNull(expiresAt);
    }

    @Override
    public String toString() {
        return "VoiceCredentials[token=[REDACTED], url=" + url + ", expiresAt=" + expiresAt + "]";
    }
}
