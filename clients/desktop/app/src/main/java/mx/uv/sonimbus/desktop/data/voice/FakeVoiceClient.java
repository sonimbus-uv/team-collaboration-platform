package mx.uv.sonimbus.desktop.data.voice;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.function.UnaryOperator;
import mx.uv.sonimbus.desktop.domain.voice.VideoImage;
import mx.uv.sonimbus.desktop.domain.voice.VoiceClient;
import mx.uv.sonimbus.desktop.domain.voice.VoiceCredentials;
import mx.uv.sonimbus.desktop.domain.voice.VoiceException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceListener;
import mx.uv.sonimbus.desktop.domain.voice.VoiceParticipant;
import mx.uv.sonimbus.desktop.domain.voice.VoiceState;

public final class FakeVoiceClient implements VoiceClient {

    public static final String LOCAL_ID = "local";

    private final List<VoiceListener> listeners = new CopyOnWriteArrayList<>();
    private final Map<String, VoiceParticipant> participants = new LinkedHashMap<>();
    private final List<VoiceParticipant> initialRemotes;
    private final String localName;
    private VoiceState state = VoiceState.DISCONNECTED;
    private VoiceException nextFailure;
    private boolean listenOnly;
    private boolean localMuted;
    private boolean localCameraEnabled;

    public FakeVoiceClient(String localName, List<VoiceParticipant> initialRemotes) {
        this.localName = localName;
        this.initialRemotes = List.copyOf(initialRemotes);
    }

    public static FakeVoiceClient withDemoParticipants() {
        return new FakeVoiceClient("Tú", List.of(
                new VoiceParticipant("demo-1", "Ana López", false, false, false),
                new VoiceParticipant("demo-2", "Luis Ortega", false, true, false)));
    }

    public synchronized void failNextConnect(VoiceException failure) {
        this.nextFailure = failure;
    }

    public synchronized void joinAsListenOnly(boolean listenOnly) {
        this.listenOnly = listenOnly;
    }

    @Override
    public void connect(VoiceCredentials credentials) throws VoiceException {
        List<VoiceParticipant> joined = new ArrayList<>();
        synchronized (this) {
            changeState(VoiceState.CONNECTING);
            if (nextFailure != null) {
                VoiceException failure = nextFailure;
                nextFailure = null;
                changeState(VoiceState.UNAVAILABLE);
                throw failure;
            }
            localMuted = false;
            localCameraEnabled = false;
            participants.clear();
            VoiceParticipant local = new VoiceParticipant(LOCAL_ID, localName, true, false, false);
            participants.put(local.id(), local);
            joined.add(local);
            for (VoiceParticipant remote : initialRemotes) {
                participants.put(remote.id(), remote);
                joined.add(remote);
            }
            changeState(listenOnly ? VoiceState.LISTEN_ONLY : VoiceState.CONNECTED);
        }
        joined.forEach(p -> listeners.forEach(l -> l.participantJoined(p)));
    }

    @Override
    public void disconnect() {
        synchronized (this) {
            if (state == VoiceState.DISCONNECTED) {
                return;
            }
            participants.clear();
            changeState(VoiceState.DISCONNECTED);
        }
    }

    @Override
    public void setMicrophoneMuted(boolean muted) {
        synchronized (this) {
            localMuted = muted;
        }
        update(LOCAL_ID, p -> p.withMicrophoneMuted(muted));
        listeners.forEach(l -> l.participantMuted(LOCAL_ID, muted));
    }

    @Override
    public void setCameraEnabled(boolean enabled) {
        synchronized (this) {
            localCameraEnabled = enabled;
        }
        update(LOCAL_ID, p -> p.withCameraEnabled(enabled));
        listeners.forEach(l -> l.participantCameraChanged(LOCAL_ID, enabled));
    }

    public synchronized boolean localMuted() {
        return localMuted;
    }

    public synchronized boolean localCameraEnabled() {
        return localCameraEnabled;
    }

    public void simulateJoin(VoiceParticipant participant) {
        synchronized (this) {
            participants.put(participant.id(), participant);
        }
        listeners.forEach(l -> l.participantJoined(participant));
    }

    public void simulateLeave(String participantId) {
        synchronized (this) {
            participants.remove(participantId);
        }
        listeners.forEach(l -> l.participantLeft(participantId));
    }

    public void simulateMuted(String participantId, boolean muted) {
        update(participantId, p -> p.withMicrophoneMuted(muted));
        listeners.forEach(l -> l.participantMuted(participantId, muted));
    }

    public void simulateCamera(String participantId, boolean enabled) {
        update(participantId, p -> p.withCameraEnabled(enabled));
        listeners.forEach(l -> l.participantCameraChanged(participantId, enabled));
    }

    public void simulateFrame(String participantId, VideoImage image) {
        listeners.forEach(l -> l.videoFrame(participantId, image));
    }

    public void simulateState(VoiceState newState) {
        synchronized (this) {
            changeState(newState);
        }
    }

    @Override
    public synchronized VoiceState state() {
        return state;
    }

    @Override
    public synchronized List<VoiceParticipant> participants() {
        return List.copyOf(participants.values());
    }

    @Override
    public void addListener(VoiceListener listener) {
        listeners.add(listener);
    }

    @Override
    public void removeListener(VoiceListener listener) {
        listeners.remove(listener);
    }

    private synchronized void update(String id, UnaryOperator<VoiceParticipant> change) {
        participants.computeIfPresent(id, (key, current) -> change.apply(current));
    }

    private void changeState(VoiceState newState) {
        state = newState;
        listeners.forEach(l -> l.stateChanged(newState));
    }
}
