package mx.uv.sonimbus.desktop.data.core;

import java.time.Instant;

public record VoiceToken(String token, String url, String expiresAt) {

    public Instant expiresInstant() {
        return Instant.parse(expiresAt);
    }

    @Override
    public String toString() {
        return "VoiceToken[token=[REDACTED], url=" + url + ", expiresAt=" + expiresAt + "]";
    }
}
