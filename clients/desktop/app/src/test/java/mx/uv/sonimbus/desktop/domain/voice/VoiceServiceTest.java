package mx.uv.sonimbus.desktop.domain.voice;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import mx.uv.sonimbus.desktop.data.voice.FakeVoiceClient;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class VoiceServiceTest {

    private final List<String> requestedChannels = new ArrayList<>();
    private final List<String> events = new ArrayList<>();
    private FakeVoiceClient client;
    private VoiceService service;
    private VoiceException tokenFailure;

    @BeforeEach
    void setUp() {
        client = new FakeVoiceClient("Yo", List.of(new VoiceParticipant("p1", "Ana", false, false, false)));
        service = new VoiceService(channelId -> {
            requestedChannels.add(channelId);
            if (tokenFailure != null) {
                throw tokenFailure;
            }
            return new VoiceCredentials("jwt", "ws://h", Instant.parse("2026-11-21T12:05:00Z"));
        }, client);
        service.addListener(new VoiceListener() {
            @Override
            public void stateChanged(VoiceState state) {
                events.add("state:" + state);
            }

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
    }

    @Test
    void joinRequestsATokenForTheChannelAndConnects() throws VoiceException {
        service.join("c1");

        assertEquals(List.of("c1"), requestedChannels);
        assertEquals(VoiceState.CONNECTED, service.state());
        assertEquals(List.of("local", "p1"), service.participants().stream().map(VoiceParticipant::id).toList());
        assertTrue(service.participants().get(0).local());
    }

    @Test
    void connectionPassesThroughConnectingBeforeConnected() throws VoiceException {
        service.join("c1");

        assertEquals(List.of("state:CONNECTING", "state:CONNECTED", "joined:local", "joined:p1"), events);
    }

    @Test
    void joiningTheChannelAlreadyInCallKeepsTheConnection() throws VoiceException {
        service.join("c1");
        service.join("c1");

        assertEquals(List.of("c1"), requestedChannels);
    }

    @Test
    void joiningAfterLeavingOrLosingTheCallReconnects() throws VoiceException {
        service.join("c1");
        service.leave();
        service.join("c1");
        client.simulateState(VoiceState.UNAVAILABLE);
        service.join("c1");

        assertEquals(List.of("c1", "c1", "c1"), requestedChannels);
        assertTrue(service.inCall());
    }

    @Test
    void tokenFailureDoesNotTouchTheClient() {
        tokenFailure = new VoiceException(VoiceError.UNAVAILABLE);

        VoiceException e = assertThrows(VoiceException.class, () -> service.join("c1"));

        assertEquals(VoiceError.UNAVAILABLE, e.error());
        assertEquals(VoiceState.DISCONNECTED, service.state());
        assertTrue(events.isEmpty());
    }

    @Test
    void clientConnectFailureLeavesTheStateUnavailable() {
        client.failNextConnect(new VoiceException(VoiceError.UNAVAILABLE));

        assertThrows(VoiceException.class, () -> service.join("c1"));

        assertEquals(VoiceState.UNAVAILABLE, service.state());
    }

    @Test
    void retryAfterFailureConnects() throws VoiceException {
        client.failNextConnect(new VoiceException(VoiceError.UNAVAILABLE));
        assertThrows(VoiceException.class, () -> service.join("c1"));

        service.join("c1");

        assertEquals(VoiceState.CONNECTED, service.state());
        assertEquals(List.of("c1", "c1"), requestedChannels);
    }

    @Test
    void mutingUpdatesTheLocalParticipantAndNotifies() throws VoiceException {
        service.join("c1");
        events.clear();

        service.setMicrophoneMuted(true);

        assertTrue(client.localMuted());
        assertTrue(service.participants().get(0).microphoneMuted());
        assertEquals(List.of("muted:local:true"), events);
    }

    @Test
    void listenOnlyIgnoresMicrophoneAndCamera() throws VoiceException {
        client.joinAsListenOnly(true);
        service.join("c1");

        service.setMicrophoneMuted(true);
        service.setCameraEnabled(true);

        assertEquals(VoiceState.LISTEN_ONLY, service.state());
        assertFalse(client.localMuted());
        assertFalse(client.localCameraEnabled());
    }

    @Test
    void remoteEventsReachListeners() throws VoiceException {
        service.join("c1");
        events.clear();

        client.simulateJoin(new VoiceParticipant("p2", "Luis", false, false, false));
        client.simulateMuted("p2", true);
        client.simulateLeave("p1");

        assertEquals(List.of("joined:p2", "muted:p2:true", "left:p1"), events);
        assertEquals(List.of("local", "p2"), service.participants().stream().map(VoiceParticipant::id).toList());
    }

    @Test
    void leaveClearsParticipantsAndDisconnects() throws VoiceException {
        service.join("c1");

        service.leave();

        assertEquals(VoiceState.DISCONNECTED, service.state());
        assertTrue(service.participants().isEmpty());
    }

    @Test
    void joiningAgainWhileConnectedReconnects() throws VoiceException {
        service.join("c1");
        service.join("c2");

        assertEquals(List.of("c1", "c2"), requestedChannels);
        assertEquals(VoiceState.CONNECTED, service.state());
        assertEquals(2, service.participants().size());
    }

    @Test
    void removedListenersStopReceivingEvents() throws VoiceException {
        VoiceListener extra = new VoiceListener() {
            @Override
            public void participantLeft(String participantId) {
                events.add("extra");
            }
        };
        service.addListener(extra);
        service.join("c1");
        service.removeListener(extra);
        events.clear();

        client.simulateLeave("p1");

        assertEquals(List.of("left:p1"), events);
    }

    @Test
    void credentialsNeverPrintTheToken() {
        VoiceCredentials credentials = new VoiceCredentials("jwt-secret", "ws://h", Instant.EPOCH);

        assertFalse(credentials.toString().contains("jwt-secret"));
    }
}
