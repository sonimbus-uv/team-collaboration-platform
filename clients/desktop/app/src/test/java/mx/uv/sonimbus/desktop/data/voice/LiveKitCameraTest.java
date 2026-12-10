package mx.uv.sonimbus.desktop.data.voice;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import dev.onvoid.webrtc.media.video.NativeI420Buffer;
import dev.onvoid.webrtc.media.video.VideoFrame;
import dev.onvoid.webrtc.media.video.VideoTrack;
import dev.onvoid.webrtc.media.video.VideoTrackSink;
import io.livekit.sdk.RemoteParticipant;
import io.livekit.sdk.Room;
import io.livekit.sdk.RoomListener;
import io.livekit.sdk.TrackPublication;
import io.livekit.sdk.rtc.LocalAudioTrack;
import io.livekit.sdk.rtc.LocalVideoTrack;
import io.livekit.sdk.rtc.RemoteVideoTrack;
import io.livekit.sdk.rtc.RtcClient;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import mx.uv.sonimbus.desktop.domain.voice.VoiceCredentials;
import mx.uv.sonimbus.desktop.domain.voice.VoiceError;
import mx.uv.sonimbus.desktop.domain.voice.VoiceException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceListener;
import mx.uv.sonimbus.desktop.domain.voice.VoiceState;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

class LiveKitCameraTest {

    private static final VoiceCredentials CREDENTIALS =
            new VoiceCredentials("test-token", "ws://localhost:7880", Instant.parse("2030-01-01T00:00:00Z"));

    private RtcClient rtc;
    private Room room;
    private LocalVideoTrack camera;
    private VideoTrack nativeCamera;
    private LiveKitVoiceClient client;

    @BeforeAll
    static void loadWebRtc() throws ClassNotFoundException {
        Class.forName("dev.onvoid.webrtc.PeerConnectionFactory");
    }

    @BeforeEach
    void setUp() {
        rtc = mock(RtcClient.class);
        room = mock(Room.class);
        camera = mock(LocalVideoTrack.class);
        nativeCamera = mock(VideoTrack.class);
        when(camera.getNativeTrack()).thenReturn(nativeCamera);
        when(camera.getId()).thenReturn("camera-1");
        when(rtc.getRoom()).thenReturn(room);
        when(rtc.connect(anyString(), anyString())).thenReturn(CompletableFuture.completedFuture(room));
        when(rtc.createAudioTrack()).thenReturn(mock(LocalAudioTrack.class));
        when(rtc.createVideoTrack(isNull(), anyString(), anyInt(), anyInt(), anyInt())).thenReturn(camera);
        when(room.getRemoteParticipants()).thenReturn(Map.of());
        client = new LiveKitVoiceClient(() -> rtc, Duration.ofMillis(10));
    }

    private boolean localCameraEnabled() {
        return client.participants().stream().anyMatch(p -> p.local() && p.cameraEnabled());
    }

    private RoomListener roomListener() {
        ArgumentCaptor<RoomListener> captor = ArgumentCaptor.forClass(RoomListener.class);
        verify(room).addListener(captor.capture());
        return captor.getValue();
    }

    @Test
    void connectingKeepsTheCameraOff() throws Exception {
        client.connect(CREDENTIALS);

        verify(rtc, never()).publishVideoTrack(any());
    }

    @Test
    void cameraIsReleasedAndPublishedAgainWhenItIsReopened() throws Exception {
        when(room.getLocalParticipant()).thenReturn(new io.livekit.sdk.LocalParticipant("PA_1", "me"));
        startSimulatedCapture();
        client.connect(CREDENTIALS);

        client.setCameraEnabled(true);
        assertTrue(localCameraEnabled());
        client.setCameraEnabled(false);
        assertFalse(localCameraEnabled());
        client.setCameraEnabled(true);

        verify(rtc, times(2)).publishVideoTrack(camera);
        verify(rtc).setCameraEnabled(false);
        verify(rtc).unpublishTrack("camera-1");
        verify(camera).dispose();
    }

    @Test
    void localCaptureAndRemoteVideoKeepSeparateFrameSinks() throws Exception {
        when(room.getLocalParticipant()).thenReturn(new io.livekit.sdk.LocalParticipant("PA_1", "me"));
        startSimulatedCapture();
        List<String> rendered = new ArrayList<>();
        client.addListener(new VoiceListener() {
            @Override
            public void videoFrame(String participantId, mx.uv.sonimbus.desktop.domain.voice.VideoImage image) {
                rendered.add(participantId);
            }
        });
        client.connect(CREDENTIALS);
        RemoteVideoTrack video = mock(RemoteVideoTrack.class);
        RemoteParticipant remote = mock(RemoteParticipant.class);
        when(remote.getIdentity()).thenReturn("user-1");
        roomListener().onTrackSubscribed(room, video, mock(TrackPublication.class), remote);
        ArgumentCaptor<VideoTrackSink> sink = ArgumentCaptor.forClass(VideoTrackSink.class);
        verify(video).addSink(sink.capture());

        client.setCameraEnabled(true);
        sink.getValue().onVideoFrame(new VideoFrame(NativeI420Buffer.allocate(4, 4), 0L));

        assertEquals(List.of("me", "user-1"), rendered);
        assertTrue(localCameraEnabled());
        verify(video, never()).removeSink(any());
    }

    private void startSimulatedCapture() {
        doAnswer(invocation -> {
            VideoTrackSink sink = invocation.getArgument(0);
            sink.onVideoFrame(new VideoFrame(NativeI420Buffer.allocate(4, 4), 0L));
            return null;
        }).when(nativeCamera).addSink(any());
    }

    @Test
    void cameraThatDoesNotProduceFramesIsReleasedWithoutPublishing() throws Exception {
        when(room.getLocalParticipant()).thenReturn(new io.livekit.sdk.LocalParticipant("PA_1", "me"));
        client.connect(CREDENTIALS);

        VoiceException failure = assertThrows(VoiceException.class, () -> client.setCameraEnabled(true));

        assertEquals(VoiceError.CAMERA_UNAVAILABLE, failure.error());
        assertFalse(localCameraEnabled());
        assertEquals(VoiceState.CONNECTED, client.state());
        verify(rtc, never()).publishVideoTrack(any());
        verify(camera).dispose();
    }

    @Test
    void missingCameraIsReportedAndTheCallContinues() throws Exception {
        when(rtc.createVideoTrack(isNull(), anyString(), anyInt(), anyInt(), anyInt()))
                .thenThrow(new IllegalStateException("no camera"));
        client.connect(CREDENTIALS);

        VoiceException failure = assertThrows(VoiceException.class, () -> client.setCameraEnabled(true));

        assertEquals(VoiceError.CAMERA_UNAVAILABLE, failure.error());
        assertEquals(VoiceState.CONNECTED, client.state());
        assertFalse(localCameraEnabled());
    }

    @Test
    void listenOnlyNeverOpensTheCamera() throws Exception {
        when(rtc.createAudioTrack()).thenThrow(new IllegalStateException("no microphone"));
        client.connect(CREDENTIALS);

        client.setCameraEnabled(true);

        verify(rtc, never()).publishVideoTrack(any());
    }

    @Test
    void remoteVideoAlreadyPublishedIsShownOnJoinAndReleasedOnLeave() throws Exception {
        RemoteVideoTrack video = mock(RemoteVideoTrack.class);
        TrackPublication publication = mock(TrackPublication.class);
        when(publication.getTrack()).thenReturn(video);
        RemoteParticipant ana = mock(RemoteParticipant.class);
        when(ana.getIdentity()).thenReturn("user-1");
        when(ana.getTrackPublications()).thenReturn(Map.of("TR_video", publication));
        when(room.getRemoteParticipants()).thenReturn(Map.of("user-1", ana));

        client.connect(CREDENTIALS);
        client.disconnect();

        verify(video).addSink(any());
        verify(video).removeSink(any());
    }

    @Test
    void subscribedRemoteVideoIsAttachedOnce() throws Exception {
        client.connect(CREDENTIALS);
        RoomListener events = roomListener();
        RemoteVideoTrack video = mock(RemoteVideoTrack.class);
        TrackPublication publication = mock(TrackPublication.class);
        RemoteParticipant ana = mock(RemoteParticipant.class);
        when(ana.getIdentity()).thenReturn("user-1");

        events.onTrackSubscribed(room, video, publication, ana);
        events.onTrackSubscribed(room, video, publication, ana);
        events.onTrackUnsubscribed(room, video, publication, ana);

        verify(video, times(1)).addSink(any());
        verify(video, times(1)).removeSink(any());
    }

    @Test
    void videoIsReleasedWhenItsPublisherLeavesOrRepublishes() throws Exception {
        client.connect(CREDENTIALS);
        RoomListener events = roomListener();
        RemoteVideoTrack first = mock(RemoteVideoTrack.class);
        RemoteVideoTrack second = mock(RemoteVideoTrack.class);
        TrackPublication publication = mock(TrackPublication.class);
        RemoteParticipant ana = mock(RemoteParticipant.class);
        when(ana.getIdentity()).thenReturn("user-1");
        when(ana.getName()).thenReturn("Ana");

        events.onTrackSubscribed(room, first, publication, ana);
        events.onTrackSubscribed(room, second, publication, ana);
        events.onParticipantDisconnected(room, ana);

        verify(first).removeSink(any());
        verify(second).removeSink(any());
    }
}
