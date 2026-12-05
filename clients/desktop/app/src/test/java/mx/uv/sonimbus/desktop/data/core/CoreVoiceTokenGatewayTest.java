package mx.uv.sonimbus.desktop.data.core;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.time.Duration;
import mx.uv.sonimbus.desktop.data.api.ApiErrorKind;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceError;
import org.junit.jupiter.api.Test;

class CoreVoiceTokenGatewayTest {

    private static VoiceError map(ApiErrorKind kind, int status) {
        return CoreVoiceTokenGateway.errorFor(new ApiException(kind, "create-voice-token", status, (Duration) null));
    }

    @Test
    void textChannelIsReportedAsNotAVoiceChannel() {
        assertEquals(VoiceError.NOT_A_VOICE_CHANNEL, map(ApiErrorKind.VALIDATION, 422));
    }

    @Test
    void membershipFailuresAreNoAccess() {
        assertEquals(VoiceError.NO_ACCESS, map(ApiErrorKind.NOT_FOUND, 404));
        assertEquals(VoiceError.NO_ACCESS, map(ApiErrorKind.FORBIDDEN, 403));
    }

    @Test
    void archivedGroupIsReported() {
        assertEquals(VoiceError.ARCHIVED, map(ApiErrorKind.CONFLICT, 409));
    }

    @Test
    void mediaServerOutageIsUnavailable() {
        assertEquals(VoiceError.UNAVAILABLE, map(ApiErrorKind.UNAVAILABLE, 503));
        assertEquals(VoiceError.UNAVAILABLE, map(ApiErrorKind.NETWORK, 0));
    }

    @Test
    void expiredSessionIsReportedApart() {
        assertEquals(VoiceError.SESSION_EXPIRED, map(ApiErrorKind.UNAUTHORIZED, 401));
    }
}
