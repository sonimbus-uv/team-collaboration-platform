package mx.uv.sonimbus.desktop.data.voice;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import io.livekit.sdk.Room;
import io.livekit.sdk.rtc.LocalAudioTrack;
import io.livekit.sdk.rtc.RtcClient;
import java.time.Instant;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import mx.uv.sonimbus.desktop.domain.voice.VoiceCredentials;
import mx.uv.sonimbus.desktop.domain.voice.VoiceError;
import mx.uv.sonimbus.desktop.domain.voice.VoiceException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceService;
import mx.uv.sonimbus.desktop.domain.voice.VoiceState;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class VoiceServiceOverLiveKitTest {

    private RtcClient rtc;

    @BeforeEach
    void setUp() {
        rtc = mock(RtcClient.class);
        Room room = mock(Room.class);
        when(rtc.getRoom()).thenReturn(room);
        when(room.getRemoteParticipants()).thenReturn(Map.of());
        when(rtc.connect(anyString(), anyString())).thenReturn(CompletableFuture.completedFuture(room));
        when(rtc.createAudioTrack()).thenReturn(mock(LocalAudioTrack.class));
    }

    private VoiceService service() {
        return new VoiceService(
                channelId -> new VoiceCredentials("test-token", "ws://localhost:7880", Instant.parse("2030-01-01T00:00:00Z")),
                new LiveKitVoiceClient(() -> rtc));
    }

    @Test
    void joinAndLeaveReleaseTheClientOnce() throws Exception {
        VoiceService service = service();

        service.join("channel-1");
        assertEquals(VoiceState.CONNECTED, service.state());
        service.leave();
        service.leave();

        assertEquals(VoiceState.DISCONNECTED, service.state());
        verify(rtc, times(1)).shutdown();
    }

    @Test
    void tokenFailureDoesNotTouchTheFork() {
        VoiceService failing = new VoiceService(
                channelId -> {
                    throw new VoiceException(VoiceError.NO_ACCESS);
                },
                new LiveKitVoiceClient(() -> rtc));

        VoiceException failure = assertThrows(VoiceException.class, () -> failing.join("channel-1"));

        assertEquals(VoiceError.NO_ACCESS, failure.error());
        verify(rtc, never()).connect(anyString(), anyString());
    }

    @Test
    void muteReachesTheFork() throws Exception {
        VoiceService service = service();
        service.join("channel-1");

        service.setMicrophoneMuted(true);

        verify(rtc).setMicrophoneEnabled(false);
    }
}
