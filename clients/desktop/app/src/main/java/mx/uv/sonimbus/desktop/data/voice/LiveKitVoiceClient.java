package mx.uv.sonimbus.desktop.data.voice;

import io.livekit.sdk.DisconnectReason;
import io.livekit.sdk.Participant;
import io.livekit.sdk.RemoteParticipant;
import io.livekit.sdk.Room;
import io.livekit.sdk.RoomListener;
import io.livekit.sdk.TrackPublication;
import io.livekit.sdk.TrackSource;
import io.livekit.sdk.TrackType;
import io.livekit.sdk.rtc.LocalAudioTrack;
import io.livekit.sdk.rtc.RtcClient;
import java.util.ArrayList;
import java.util.List;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Supplier;
import livekit.LivekitRtc;
import mx.uv.sonimbus.desktop.domain.voice.VoiceClient;
import mx.uv.sonimbus.desktop.domain.voice.VoiceCredentials;
import mx.uv.sonimbus.desktop.domain.voice.VoiceError;
import mx.uv.sonimbus.desktop.domain.voice.VoiceException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceListener;
import mx.uv.sonimbus.desktop.domain.voice.VoiceParticipant;
import mx.uv.sonimbus.desktop.domain.voice.VoiceState;

public final class LiveKitVoiceClient implements VoiceClient {

    private static final long CONNECT_TIMEOUT_SECONDS = 15;

    private final Supplier<RtcClient> clients;
    private final List<VoiceListener> listeners = new CopyOnWriteArrayList<>();
    private volatile VoiceState state = VoiceState.DISCONNECTED;
    private volatile Session session;

    public LiveKitVoiceClient() {
        this(RtcClient::new);
    }

    LiveKitVoiceClient(Supplier<RtcClient> clients) {
        this.clients = Objects.requireNonNull(clients);
    }

    @Override
    public synchronized void connect(VoiceCredentials credentials) throws VoiceException {
        Objects.requireNonNull(credentials);
        disconnect();
        changeState(VoiceState.CONNECTING);
        Session opened;
        try {
            opened = new Session(clients.get());
        } catch (RuntimeException | LinkageError e) {
            changeState(VoiceState.UNAVAILABLE);
            throw new VoiceException(VoiceError.UNAVAILABLE, e);
        }
        session = opened;
        try {
            opened.client.connect(credentials.url(), credentials.token())
                    .get(CONNECT_TIMEOUT_SECONDS, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            failConnect(opened);
            throw new VoiceException(VoiceError.UNAVAILABLE, e);
        } catch (ExecutionException | TimeoutException | RuntimeException e) {
            failConnect(opened);
            throw new VoiceException(VoiceError.UNAVAILABLE, e);
        }
        publishMicrophone(opened);
        opened.client.getRoom().getRemoteParticipants().values().forEach(opened::declineVideo);
        if (opened.closed.get()) {
            throw new VoiceException(VoiceError.UNAVAILABLE);
        }
        changeState(opened.listenOnly ? VoiceState.LISTEN_ONLY : VoiceState.CONNECTED);
    }

    @Override
    public void disconnect() {
        Session current = session;
        session = null;
        if (current != null) {
            current.close();
        }
        if (state != VoiceState.DISCONNECTED) {
            changeState(VoiceState.DISCONNECTED);
        }
    }

    @Override
    public void setMicrophoneMuted(boolean muted) {
        Session current = session;
        if (current == null || current.listenOnly || current.closed.get()) {
            return;
        }
        current.microphoneMuted = muted;
        current.client.setMicrophoneEnabled(!muted);
        notifyListeners(l -> l.participantMuted(localIdentity(current), muted));
    }

    @Override
    public void setCameraEnabled(boolean enabled) {
    }

    @Override
    public VoiceState state() {
        return state;
    }

    @Override
    public List<VoiceParticipant> participants() {
        Session current = session;
        if (current == null || current.closed.get()) {
            return List.of();
        }
        Room room = current.client.getRoom();
        List<VoiceParticipant> result = new ArrayList<>();
        Participant local = room.getLocalParticipant();
        if (local != null) {
            result.add(toParticipant(local, current));
        }
        if (room.getRemoteParticipants() != null) {
            for (RemoteParticipant remote : room.getRemoteParticipants().values()) {
                result.add(toParticipant(remote, null));
            }
        }
        return result;
    }

    @Override
    public void addListener(VoiceListener listener) {
        listeners.add(Objects.requireNonNull(listener));
    }

    @Override
    public void removeListener(VoiceListener listener) {
        listeners.remove(listener);
    }

    private void publishMicrophone(Session opened) {
        try {
            LocalAudioTrack track = opened.client.createAudioTrack();
            if (track == null) {
                opened.listenOnly = true;
                return;
            }
            opened.client.publishAudioTrack(track);
        } catch (IllegalStateException e) {
            opened.listenOnly = true;
        }
    }

    private void failConnect(Session opened) {
        if (session == opened) {
            session = null;
        }
        opened.close();
        changeState(VoiceState.UNAVAILABLE);
    }

    private static String localIdentity(Session current) {
        Participant local = current.client.getRoom().getLocalParticipant();
        return local == null ? "local" : local.getIdentity();
    }

    private static VoiceParticipant toParticipant(Participant participant, Session localSession) {
        boolean local = localSession != null;
        String identity = participant.getIdentity();
        String name = participant.getName();
        boolean microphoneMuted = local
                ? localSession.listenOnly || localSession.microphoneMuted
                : !hasActive(participant, TrackSource.MICROPHONE);
        boolean cameraEnabled = hasActive(participant, TrackSource.CAMERA);
        return new VoiceParticipant(
                identity, name == null || name.isBlank() ? identity : name, local, microphoneMuted, cameraEnabled);
    }

    private static boolean hasActive(Participant participant, TrackSource source) {
        TrackPublication publication = participant.getTrackPublicationBySource(source);
        return publication != null && !publication.isMuted();
    }

    private void changeState(VoiceState next) {
        if (state == next) {
            return;
        }
        state = next;
        notifyListeners(l -> l.stateChanged(next));
    }

    private void notifyListeners(java.util.function.Consumer<VoiceListener> action) {
        for (VoiceListener listener : listeners) {
            action.accept(listener);
        }
    }

    private final class Session {

        final RtcClient client;
        final AtomicBoolean closed = new AtomicBoolean();
        volatile boolean listenOnly;
        volatile boolean microphoneMuted;
        private final Set<String> declinedVideo = ConcurrentHashMap.newKeySet();
        private final RoomListener roomListener = new Events(this);

        Session(RtcClient client) {
            this.client = Objects.requireNonNull(client);
            client.getRoom().addListener(roomListener);
        }

        void declineVideo(Participant participant) {
            declineVideo(participant, null);
        }

        void declineVideo(Participant participant, TrackPublication extra) {
            List<String> sids = new ArrayList<>();
            for (TrackPublication publication : participant.getTrackPublications().values()) {
                collectVideo(publication, sids);
            }
            collectVideo(extra, sids);
            if (sids.isEmpty() || closed.get()) {
                return;
            }
            client.getSignalClient().sendUpdateSubscription(LivekitRtc.UpdateSubscription.newBuilder()
                    .addAllTrackSids(sids)
                    .setSubscribe(false)
                    .build());
        }

        private void collectVideo(TrackPublication publication, List<String> sids) {
            if (publication != null
                    && publication.getType() == TrackType.VIDEO
                    && publication.getSid() != null
                    && declinedVideo.add(publication.getSid())) {
                sids.add(publication.getSid());
            }
        }

        void close() {
            if (!closed.compareAndSet(false, true)) {
                return;
            }
            try {
                client.getRoom().removeListener(roomListener);
            } finally {
                client.shutdown();
            }
        }
    }

    private final class Events implements RoomListener {

        private final Session owner;

        Events(Session owner) {
            this.owner = owner;
        }

        private boolean active() {
            return !owner.closed.get() && session == owner;
        }

        @Override
        public void onReconnecting(Room room) {
            if (active()) {
                changeState(VoiceState.RECONNECTING);
            }
        }

        @Override
        public void onReconnected(Room room) {
            if (active()) {
                changeState(owner.listenOnly ? VoiceState.LISTEN_ONLY : VoiceState.CONNECTED);
            }
        }

        @Override
        public void onDisconnected(Room room, DisconnectReason reason) {
            if (active()) {
                changeState(VoiceState.UNAVAILABLE);
            }
        }

        @Override
        public void onError(Room room, Exception error) {
            if (active()) {
                changeState(VoiceState.UNAVAILABLE);
            }
        }

        @Override
        public void onParticipantConnected(Room room, RemoteParticipant participant) {
            if (active()) {
                owner.declineVideo(participant);
                VoiceParticipant joined = toParticipant(participant, null);
                notifyListeners(l -> l.participantJoined(joined));
            }
        }

        @Override
        public void onParticipantDisconnected(Room room, RemoteParticipant participant) {
            if (active()) {
                String id = participant.getIdentity();
                notifyListeners(l -> l.participantLeft(id));
            }
        }

        @Override
        public void onTrackPublished(Room room, TrackPublication publication, Participant participant) {
            if (active() && participant instanceof RemoteParticipant) {
                owner.declineVideo(participant, publication);
            }
            publicationChanged(publication, participant);
        }

        @Override
        public void onTrackMuted(Room room, TrackPublication publication, Participant participant) {
            publicationChanged(publication, participant);
        }

        @Override
        public void onTrackUnmuted(Room room, TrackPublication publication, Participant participant) {
            publicationChanged(publication, participant);
        }

        private void publicationChanged(TrackPublication publication, Participant participant) {
            if (!active()) {
                return;
            }
            String id = participant.getIdentity();
            if (publication.getType() == TrackType.AUDIO) {
                boolean muted = !hasActive(participant, TrackSource.MICROPHONE);
                notifyListeners(l -> l.participantMuted(id, muted));
            } else if (publication.getType() == TrackType.VIDEO) {
                boolean enabled = hasActive(participant, TrackSource.CAMERA);
                notifyListeners(l -> l.participantCameraChanged(id, enabled));
            }
        }
    }
}
