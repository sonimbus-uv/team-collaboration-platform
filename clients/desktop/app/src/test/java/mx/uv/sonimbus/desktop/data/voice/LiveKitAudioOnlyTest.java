package mx.uv.sonimbus.desktop.data.voice;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import io.livekit.sdk.RemoteParticipant;
import io.livekit.sdk.Room;
import io.livekit.sdk.RoomListener;
import io.livekit.sdk.TrackPublication;
import io.livekit.sdk.TrackType;
import io.livekit.sdk.rtc.LocalAudioTrack;
import io.livekit.sdk.rtc.RtcClient;
import io.livekit.sdk.signaling.SignalClient;
import java.time.Instant;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import livekit.LivekitRtc;
import mx.uv.sonimbus.desktop.domain.voice.VoiceCredentials;
import mx.uv.sonimbus.desktop.domain.voice.VoiceService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

class LiveKitAudioOnlyTest {

    private static final VoiceCredentials CREDENTIALS =
            new VoiceCredentials("test-token", "ws://localhost:7880", Instant.parse("2030-01-01T00:00:00Z"));

    private RtcClient rtc;
    private Room room;
    private SignalClient signal;
    private LiveKitVoiceClient client;

    @BeforeEach
    void setUp() {
        rtc = mock(RtcClient.class);
        room = mock(Room.class);
        signal = mock(SignalClient.class);
        when(rtc.getRoom()).thenReturn(room);
        when(rtc.getSignalClient()).thenReturn(signal);
        when(rtc.connect(anyString(), anyString())).thenReturn(CompletableFuture.completedFuture(room));
        when(rtc.createAudioTrack()).thenReturn(mock(LocalAudioTrack.class));
        when(room.getRemoteParticipants()).thenReturn(Map.of());
        client = new LiveKitVoiceClient(() -> rtc);
    }

    private void verifyNoVideoPublished() {
        verify(rtc, never()).createVideoTrack();
        verify(rtc, never()).createVideoTrack(any(), any(), anyInt(), anyInt(), anyInt());
        verify(rtc, never()).publishVideoTrack(any());
    }

    private static TrackPublication publication(String sid, TrackType type) {
        TrackPublication publication = mock(TrackPublication.class);
        when(publication.getSid()).thenReturn(sid);
        when(publication.getType()).thenReturn(type);
        return publication;
    }

    private static RemoteParticipant remote(String identity, TrackPublication... publications) {
        RemoteParticipant participant = mock(RemoteParticipant.class);
        when(participant.getIdentity()).thenReturn(identity);
        java.util.Map<String, TrackPublication> bySid = new java.util.LinkedHashMap<>();
        for (TrackPublication publication : publications) {
            bySid.put(publication.getSid(), publication);
        }
        when(participant.getTrackPublications()).thenReturn(bySid);
        return participant;
    }

    @Test
    void connectingNeverCreatesNorPublishesVideo() throws Exception {
        client.connect(CREDENTIALS);

        verify(rtc).publishAudioTrack(any());
        verifyNoVideoPublished();
    }

    @Test
    void enablingTheCameraDoesNotPublishVideo() throws Exception {
        client.connect(CREDENTIALS);

        client.setCameraEnabled(true);

        verifyNoVideoPublished();
        assertFalse(client.participants().stream().anyMatch(p -> p.local() && p.cameraEnabled()));
    }

    @Test
    void enablingTheCameraThroughTheServiceDoesNotPublishVideo() throws Exception {
        VoiceService service = new VoiceService(channelId -> CREDENTIALS, client);
        service.join("channel-1");

        service.setCameraEnabled(true);

        verifyNoVideoPublished();
    }

    @Test
    void listenOnlyFallbackNeverTriesVideo() throws Exception {
        when(rtc.createAudioTrack()).thenThrow(new IllegalStateException("no microphone"));

        client.connect(CREDENTIALS);
        client.setCameraEnabled(true);

        verifyNoVideoPublished();
    }

    @Test
    void remoteVideoAlreadyPublishedIsDeclinedOnJoin() throws Exception {
        RemoteParticipant ana = remote("user-1", publication("TR_audio", TrackType.AUDIO), publication("TR_video", TrackType.VIDEO));
        when(room.getRemoteParticipants()).thenReturn(Map.of("user-1", ana));

        client.connect(CREDENTIALS);

        ArgumentCaptor<LivekitRtc.UpdateSubscription> sent = ArgumentCaptor.forClass(LivekitRtc.UpdateSubscription.class);
        verify(signal).sendUpdateSubscription(sent.capture());
        assertEquals(java.util.List.of("TR_video"), sent.getValue().getTrackSidsList());
        assertFalse(sent.getValue().getSubscribe());
    }

    @Test
    void remoteVideoPublishedLaterIsDeclinedOnlyOnce() throws Exception {
        client.connect(CREDENTIALS);
        ArgumentCaptor<RoomListener> captor = ArgumentCaptor.forClass(RoomListener.class);
        verify(room).addListener(captor.capture());
        RoomListener events = captor.getValue();
        TrackPublication video = publication("TR_cam", TrackType.VIDEO);
        RemoteParticipant luis = remote("user-2");

        events.onTrackPublished(room, video, luis);
        events.onTrackPublished(room, video, luis);

        ArgumentCaptor<LivekitRtc.UpdateSubscription> sent = ArgumentCaptor.forClass(LivekitRtc.UpdateSubscription.class);
        verify(signal, times(1)).sendUpdateSubscription(sent.capture());
        assertEquals(java.util.List.of("TR_cam"), sent.getValue().getTrackSidsList());
        assertFalse(sent.getValue().getSubscribe());
    }

    @Test
    void remoteAudioIsNeverDeclined() throws Exception {
        client.connect(CREDENTIALS);
        ArgumentCaptor<RoomListener> captor = ArgumentCaptor.forClass(RoomListener.class);
        verify(room).addListener(captor.capture());

        captor.getValue().onTrackPublished(room, publication("TR_mic", TrackType.AUDIO), remote("user-2"));

        verify(signal, never()).sendUpdateSubscription(any());
    }

    @Test
    void videoPublishedByAParticipantWhoJoinsLaterIsDeclined() throws Exception {
        client.connect(CREDENTIALS);
        ArgumentCaptor<RoomListener> captor = ArgumentCaptor.forClass(RoomListener.class);
        verify(room).addListener(captor.capture());
        RemoteParticipant luis = remote("user-2", publication("TR_cam2", TrackType.VIDEO));

        captor.getValue().onParticipantConnected(room, luis);

        verify(signal).sendUpdateSubscription(any());
    }
}
