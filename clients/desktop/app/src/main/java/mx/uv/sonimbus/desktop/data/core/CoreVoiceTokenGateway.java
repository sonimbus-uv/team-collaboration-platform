package mx.uv.sonimbus.desktop.data.core;

import java.time.format.DateTimeParseException;
import java.util.Objects;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceCredentials;
import mx.uv.sonimbus.desktop.domain.voice.VoiceError;
import mx.uv.sonimbus.desktop.domain.voice.VoiceException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceTokenGateway;

public final class CoreVoiceTokenGateway implements VoiceTokenGateway {

    private final CoreApi core;

    public CoreVoiceTokenGateway(CoreApi core) {
        this.core = Objects.requireNonNull(core);
    }

    @Override
    public VoiceCredentials issue(String channelId) throws VoiceException {
        try {
            VoiceToken token = core.createVoiceToken(channelId);
            return new VoiceCredentials(token.token(), token.url(), token.expiresInstant());
        } catch (ApiException e) {
            throw new VoiceException(errorFor(e), e);
        } catch (DateTimeParseException | NullPointerException e) {
            throw new VoiceException(VoiceError.UNEXPECTED, e);
        }
    }

    static VoiceError errorFor(ApiException e) {
        if (e.status() == 422) {
            return VoiceError.NOT_A_VOICE_CHANNEL;
        }
        return switch (e.kind()) {
            case UNAUTHORIZED -> VoiceError.SESSION_EXPIRED;
            case FORBIDDEN, NOT_FOUND -> VoiceError.NO_ACCESS;
            case CONFLICT -> VoiceError.ARCHIVED;
            case NETWORK, TIMEOUT, SERVER, UNAVAILABLE -> VoiceError.UNAVAILABLE;
            default -> VoiceError.UNEXPECTED;
        };
    }
}
