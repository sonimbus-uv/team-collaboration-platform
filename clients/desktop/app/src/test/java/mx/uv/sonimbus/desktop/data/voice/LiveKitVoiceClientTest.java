package mx.uv.sonimbus.desktop.data.voice;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import io.livekit.sdk.DisconnectReason;
import io.livekit.sdk.LocalParticipant;
import io.livekit.sdk.RemoteParticipant;
import io.livekit.sdk.Room;
import io.livekit.sdk.RoomListener;
import io.livekit.sdk.TrackPublication;
import io.livekit.sdk.TrackSource;
import io.livekit.sdk.TrackType;
import io.livekit.sdk.rtc.LocalAudioTrack;
import io.livekit.sdk.rtc.RtcClient;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicReference;
import mx.uv.sonimbus.desktop.domain.voice.VoiceCredentials;
import mx.uv.sonimbus.desktop.domain.voice.VoiceError;
import mx.uv.sonimbus.desktop.domain.voice.VoiceException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceListener;
import mx.uv.sonimbus.desktop.domain.voice.VoiceParticipant;
import mx.uv.sonimbus.desktop.domain.voice.VoiceState;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.mockito.InOrder;

class LiveKitVoiceClientTest {

    private static final VoiceCredentials CREDENTIALS =
            new VoiceCredentials("test-token", "ws://localhost:7880", Instant.parse("2030-01-01T00:00:00Z"));

    private RtcClient rtc;
    private Room room;
    private LocalAudioTrack track;
    private LiveKitVoiceClient client;
    private final List<VoiceState> states = new ArrayList<>();

    @BeforeEach
    void setUp() {
        rtc = mock(RtcClient.class);
        room = mock(Room.class);
        track = mock(LocalAudioTrack.class);
        when(rtc.getRoom()).thenReturn(room);
        when(rtc.connect(anyString(), anyString())).thenReturn(CompletableFuture.completedFuture(room));
        when(rtc.createAudioTrack()).thenReturn(track);
        when(room.getRemoteParticipants()).thenReturn(Map.of());
        client = new LiveKitVoiceClient(() -> rtc);
        client.addListener(new VoiceListener() {
            @Override
            public void stateChanged(VoiceState state) {
                states.add(state);
            }
        });
    }

    private RoomListener roomListener() {
        ArgumentCaptor<RoomListener> captor = ArgumentCaptor.forClass(RoomListener.class);
        verify(room).addListener(captor.capture());
        return captor.getValue();
    }

    @Test
    void connectPublishesMicrophoneAndReportsConnected() throws Exception {
        client.connect(CREDENTIALS);

        verify(rtc).connect("ws://localhost:7880", "test-token");
        verify(rtc).publishAudioTrack(track);
        assertEquals(VoiceState.CONNECTED, client.state());
        assertEquals(List.of(VoiceState.CONNECTING, VoiceState.CONNECTED), states);
    }

    @Test
    void trackCreationFailureFallsBackToListenOnly() throws Exception {
        when(rtc.createAudioTrack()).thenThrow(new IllegalStateException("no microphone"));

        client.connect(CREDENTIALS);

        verify(rtc, never()).publishAudioTrack(any());
        assertEquals(VoiceState.LISTEN_ONLY, client.state());
    }

    @Test
    void missingTrackFallsBackToListenOnly() throws Exception {
        when(rtc.createAudioTrack()).thenReturn(null);

        client.connect(CREDENTIALS);

        assertEquals(VoiceState.LISTEN_ONLY, client.state());
    }

    @Test
    void connectionFailureMapsToUnavailableAndReleasesClientOnce() {
        when(rtc.connect(anyString(), anyString()))
                .thenReturn(CompletableFuture.failedFuture(new RuntimeException("refused")));

        VoiceException failure = assertThrows(VoiceException.class, () -> client.connect(CREDENTIALS));

        assertEquals(VoiceError.UNAVAILABLE, failure.error());
        assertEquals(VoiceState.UNAVAILABLE, client.state());
        verify(rtc, times(1)).shutdown();
    }

    @Test
    void nativeLoadFailureMapsToUnavailable() {
        LiveKitVoiceClient broken = new LiveKitVoiceClient(() -> {
            throw new UnsatisfiedLinkError("webrtc-java");
        });

        VoiceException failure = assertThrows(VoiceException.class, () -> broken.connect(CREDENTIALS));

        assertEquals(VoiceError.UNAVAILABLE, failure.error());
        assertEquals(VoiceState.UNAVAILABLE, broken.state());
    }

    @Test
    void disconnectClosesOnceEvenWhenCalledTwice() throws Exception {
        client.connect(CREDENTIALS);

        client.disconnect();
        client.disconnect();

        InOrder order = inOrder(room, rtc);
        order.verify(room).removeListener(any());
        order.verify(rtc).shutdown();
        verify(rtc, times(1)).shutdown();
        assertEquals(VoiceState.DISCONNECTED, client.state());
    }

    @Test
    void disconnectRunsOnTheCallingThread() throws Exception {
        AtomicReference<Thread> closer = new AtomicReference<>();
        doAnswer(invocation -> {
            closer.set(Thread.currentThread());
            return null;
        }).when(rtc).shutdown();
        client.connect(CREDENTIALS);

        client.disconnect();

        assertSame(Thread.currentThread(), closer.get());
    }

    @Test
    void errorFromTheForkMapsToUnavailable() throws Exception {
        client.connect(CREDENTIALS);

        roomListener().onError(room, new RuntimeException("engine"));

        assertEquals(VoiceState.UNAVAILABLE, client.state());
    }

    @Test
    void reconnectionCyclesThroughReconnecting() throws Exception {
        client.connect(CREDENTIALS);
        RoomListener events = roomListener();

        events.onReconnecting(room);
        assertEquals(VoiceState.RECONNECTING, client.state());
        events.onReconnected(room);
        assertEquals(VoiceState.CONNECTED, client.state());
    }

    @Test
    void reconnectionKeepsListenOnly() throws Exception {
        when(rtc.createAudioTrack()).thenThrow(new IllegalStateException("no microphone"));
        client.connect(CREDENTIALS);
        RoomListener events = roomListener();

        events.onReconnecting(room);
        events.onReconnected(room);

        assertEquals(VoiceState.LISTEN_ONLY, client.state());
    }

    @Test
    void unexpectedServerDisconnectMapsToUnavailable() throws Exception {
        client.connect(CREDENTIALS);

        roomListener().onDisconnected(room, DisconnectReason.SERVER_SHUTDOWN);

        assertEquals(VoiceState.UNAVAILABLE, client.state());
    }

    @Test
    void duplicateIdentityEndsTheSessionAsReplaced() throws Exception {
        client.connect(CREDENTIALS);
        RoomListener events = roomListener();

        events.onDisconnected(room, DisconnectReason.DUPLICATE_IDENTITY);

        assertEquals(VoiceState.REPLACED, client.state());
        verify(rtc, times(1)).shutdown();
        assertTrue(client.participants().isEmpty());
        events.onError(room, new RuntimeException("late"));
        assertEquals(VoiceState.REPLACED, client.state());
    }

    @Test
    void eventsAfterDisconnectAreIgnored() throws Exception {
        client.connect(CREDENTIALS);
        RoomListener events = roomListener();
        client.disconnect();

        events.onError(room, new RuntimeException("late"));

        assertEquals(VoiceState.DISCONNECTED, client.state());
    }

    @Test
    void muteIsForwardedToTheForkAndReflectedInParticipants() throws Exception {
        LocalParticipant local = new LocalParticipant("PA_1", "me");
        local.setName("Yo");
        when(room.getLocalParticipant()).thenReturn(local);
        client.connect(CREDENTIALS);

        client.setMicrophoneMuted(true);

        verify(rtc).setMicrophoneEnabled(false);
        VoiceParticipant self = client.participants().get(0);
        assertTrue(self.local());
        assertEquals("Yo", self.name());
        assertTrue(self.microphoneMuted());

        client.setMicrophoneMuted(false);
        verify(rtc).setMicrophoneEnabled(true);
        assertFalse(client.participants().get(0).microphoneMuted());
    }

    @Test
    void muteIsIgnoredInListenOnly() throws Exception {
        when(rtc.createAudioTrack()).thenThrow(new IllegalStateException("no microphone"));
        client.connect(CREDENTIALS);

        client.setMicrophoneMuted(false);

        verify(rtc, never()).setMicrophoneEnabled(anyBoolean());
    }

    @Test
    void remoteParticipantsAreMappedWithMuteState() throws Exception {
        TrackPublication active = mock(TrackPublication.class);
        when(active.isMuted()).thenReturn(false);
        RemoteParticipant ana = mock(RemoteParticipant.class);
        when(ana.getIdentity()).thenReturn("user-1");
        when(ana.getName()).thenReturn("Ana");
        when(ana.getTrackPublicationBySource(TrackSource.MICROPHONE)).thenReturn(active);
        RemoteParticipant luis = mock(RemoteParticipant.class);
        when(luis.getIdentity()).thenReturn("user-2");
        when(luis.getName()).thenReturn(null);
        when(room.getRemoteParticipants()).thenReturn(Map.of("user-1", ana, "user-2", luis));
        client.connect(CREDENTIALS);

        List<VoiceParticipant> remotes =
                client.participants().stream().filter(p -> !p.local()).toList();

        assertEquals(2, remotes.size());
        VoiceParticipant mappedAna = remotes.stream().filter(p -> p.id().equals("user-1")).findFirst().orElseThrow();
        VoiceParticipant mappedLuis = remotes.stream().filter(p -> p.id().equals("user-2")).findFirst().orElseThrow();
        assertFalse(mappedAna.microphoneMuted());
        assertEquals("Ana", mappedAna.name());
        assertTrue(mappedLuis.microphoneMuted());
        assertEquals("user-2", mappedLuis.name());
    }

    @Test
    void participantEventsAreForwardedToListeners() throws Exception {
        List<String> events = new ArrayList<>();
        client.addListener(new VoiceListener() {
            @Override
            public void participantJoined(VoiceParticipant participant) {
                events.add("joined:" + participant.id());
            }

            @Override
            public void participantLeft(String participantId) {
                events.add("left:" + participantId);
            }

            @Override
            public void participantMuted(String participantId, boolean muted) {
                events.add("muted:" + participantId + ":" + muted);
            }
        });
        client.connect(CREDENTIALS);
        RoomListener roomEvents = roomListener();
        RemoteParticipant ana = mock(RemoteParticipant.class);
        when(ana.getIdentity()).thenReturn("user-1");
        when(ana.getName()).thenReturn("Ana");
        TrackPublication muted = mock(TrackPublication.class);
        when(muted.getType()).thenReturn(TrackType.AUDIO);
        when(muted.isMuted()).thenReturn(true);
        when(ana.getTrackPublicationBySource(TrackSource.MICROPHONE)).thenReturn(muted);

        roomEvents.onParticipantConnected(room, ana);
        roomEvents.onTrackMuted(room, muted, ana);
        roomEvents.onParticipantDisconnected(room, ana);

        assertEquals(List.of("joined:user-1", "muted:user-1:true", "left:user-1"), events);
    }

    @Test
    void participantsAreEmptyWhenNotConnected() {
        assertTrue(client.participants().isEmpty());
        assertEquals(VoiceState.DISCONNECTED, client.state());
    }

    @Test
    void reconnectingToAnotherChannelClosesThePreviousSessionFirst() throws Exception {
        RtcClient second = mock(RtcClient.class);
        Room secondRoom = mock(Room.class);
        when(second.getRoom()).thenReturn(secondRoom);
        when(second.connect(anyString(), anyString())).thenReturn(CompletableFuture.completedFuture(secondRoom));
        when(second.createAudioTrack()).thenReturn(mock(LocalAudioTrack.class));
        when(secondRoom.getRemoteParticipants()).thenReturn(Map.of());
        List<RtcClient> pending = new ArrayList<>(List.of(rtc, second));
        LiveKitVoiceClient sequential = new LiveKitVoiceClient(() -> pending.remove(0));

        sequential.connect(CREDENTIALS);
        sequential.connect(CREDENTIALS);

        verify(rtc, times(1)).shutdown();
        verify(second, never()).shutdown();
        assertEquals(VoiceState.CONNECTED, sequential.state());
    }
}
