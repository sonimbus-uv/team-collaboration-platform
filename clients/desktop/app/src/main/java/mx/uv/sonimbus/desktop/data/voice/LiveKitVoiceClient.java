package mx.uv.sonimbus.desktop.data.voice;

import io.livekit.sdk.DisconnectReason;
import io.livekit.sdk.Participant;
import io.livekit.sdk.RemoteParticipant;
import io.livekit.sdk.Room;
import io.livekit.sdk.RoomListener;
import io.livekit.sdk.TrackPublication;
import io.livekit.sdk.TrackSource;
import io.livekit.sdk.Track;
import io.livekit.sdk.TrackType;
import io.livekit.sdk.rtc.LocalAudioTrack;
import io.livekit.sdk.rtc.LocalVideoTrack;
import io.livekit.sdk.rtc.RemoteVideoTrack;
import io.livekit.sdk.rtc.RtcClient;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Supplier;
import mx.uv.sonimbus.desktop.domain.voice.VideoImage;
import mx.uv.sonimbus.desktop.domain.voice.VoiceClient;
import mx.uv.sonimbus.desktop.domain.voice.VoiceCredentials;
import mx.uv.sonimbus.desktop.domain.voice.VoiceError;
import mx.uv.sonimbus.desktop.domain.voice.VoiceException;
import mx.uv.sonimbus.desktop.domain.voice.VoiceListener;
import mx.uv.sonimbus.desktop.domain.voice.VoiceParticipant;
import mx.uv.sonimbus.desktop.domain.voice.VoiceState;

public final class LiveKitVoiceClient implements VoiceClient {

    private static final System.Logger LOG = System.getLogger(LiveKitVoiceClient.class.getName());
    private static final long CONNECT_TIMEOUT_SECONDS = 15;
    private static final String CAMERA_TRACK = "camera";
    private static final int CAMERA_WIDTH = 640;
    private static final int CAMERA_HEIGHT = 480;
    private static final int CAMERA_FRAME_RATE = 30;
    private static final Duration CAMERA_START_TIMEOUT = Duration.ofSeconds(3);

    private final Supplier<RtcClient> clients;
    private final Duration cameraStartTimeout;
    private final List<VoiceListener> listeners = new CopyOnWriteArrayList<>();
    private volatile VoiceState state = VoiceState.DISCONNECTED;
    private volatile Session session;

    public LiveKitVoiceClient() {
        this(RtcClient::new);
    }

    LiveKitVoiceClient(Supplier<RtcClient> clients) {
        this(clients, CAMERA_START_TIMEOUT);
    }

    LiveKitVoiceClient(Supplier<RtcClient> clients, Duration cameraStartTimeout) {
        this.clients = Objects.requireNonNull(clients);
        this.cameraStartTimeout = Objects.requireNonNull(cameraStartTimeout);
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
        opened.client.getRoom().getRemoteParticipants().values().forEach(opened::showPublishedVideo);
        if (opened.closed.get()) {
            throw new VoiceException(VoiceError.UNAVAILABLE);
        }
        changeState(opened.listenOnly ? VoiceState.LISTEN_ONLY : VoiceState.CONNECTED);
    }

    @Override
    public void disconnect() {
        Session current = session;
        session = null;
        changeState(VoiceState.DISCONNECTED);
        if (current != null) {
            current.close();
        }
    }

    @Override
    public void setMicrophoneMuted(boolean muted) {
        Session current = session;
        if (current == null || current.listenOnly || current.closed.get()) {
            return;
        }
        current.client.setMicrophoneEnabled(!muted);
        current.microphoneMuted = muted;
        notifyListeners(l -> l.participantMuted(localIdentity(current), muted));
    }

    @Override
    public synchronized void setCameraEnabled(boolean enabled) throws VoiceException {
        Session current = session;
        if (current == null || current.listenOnly || current.closed.get() || current.cameraEnabled == enabled) {
            return;
        }
        try {
            if (enabled) {
                current.publishCamera();
            } else {
                current.stopCamera();
            }
        } catch (RuntimeException | LinkageError e) {
            LOG.log(System.Logger.Level.WARNING, "No se pudo cambiar el estado de la cámara", e);
            throw new VoiceException(VoiceError.CAMERA_UNAVAILABLE, e);
        } finally {
            boolean cameraEnabled = current.camera != null;
            if (current.cameraEnabled != cameraEnabled) {
                current.cameraEnabled = cameraEnabled;
                String identity = localIdentity(current);
                notifyListeners(l -> l.participantCameraChanged(identity, cameraEnabled));
            }
        }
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
        boolean cameraEnabled = local
                ? localSession.cameraEnabled
                : hasActive(participant, TrackSource.CAMERA);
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

    private record Attachment(String identity, VideoFrameForwarder forwarder) {
    }

    private final class Session {

        final RtcClient client;
        final AtomicBoolean closed = new AtomicBoolean();
        volatile boolean listenOnly;
        volatile boolean microphoneMuted;
        volatile boolean cameraEnabled;
        private LocalVideoTrack camera;
        private VideoFrameForwarder preview;
        private final Map<RemoteVideoTrack, Attachment> remoteVideo = new ConcurrentHashMap<>();
        private final RoomListener roomListener = new Events(this);

        Session(RtcClient client) {
            this.client = Objects.requireNonNull(client);
            client.getRoom().addListener(roomListener);
        }

        void publishCamera() {
            LocalVideoTrack track = client.createVideoTrack(
                    null, CAMERA_TRACK, CAMERA_WIDTH, CAMERA_HEIGHT, CAMERA_FRAME_RATE);
            if (track == null) {
                throw new IllegalStateException("no camera track");
            }
            CountDownLatch firstFrame = new CountDownLatch(1);
            VideoFrameForwarder forwarder = new VideoFrameForwarder(image -> {
                firstFrame.countDown();
                forward(localIdentity(this), image);
            });
            boolean publishing = false;
            try {
                if (track.getNativeTrack() == null) {
                    throw new IllegalStateException("missing native camera track");
                }
                track.getNativeTrack().addSink(forwarder);
                waitForCamera(firstFrame);
                publishing = true;
                client.publishVideoTrack(track);
                camera = track;
                preview = forwarder;
            } catch (RuntimeException | LinkageError failure) {
                try {
                    releaseCamera(track, forwarder, publishing);
                } catch (RuntimeException | LinkageError cleanup) {
                    failure.addSuppressed(cleanup);
                }
                throw failure;
            }
        }

        private void waitForCamera(CountDownLatch firstFrame) {
            try {
                if (!firstFrame.await(cameraStartTimeout.toMillis(), TimeUnit.MILLISECONDS)) {
                    throw new IllegalStateException("camera did not produce a frame");
                }
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
                throw new IllegalStateException("camera start interrupted", interrupted);
            }
        }

        void stopCamera() {
            LocalVideoTrack track = camera;
            VideoFrameForwarder forwarder = preview;
            camera = null;
            preview = null;
            try {
                client.setCameraEnabled(false);
            } finally {
                releaseCamera(track, forwarder, true);
            }
        }

        private void releaseCamera(LocalVideoTrack track, VideoFrameForwarder forwarder, boolean published) {
            try {
                if (track.getNativeTrack() != null) {
                    track.getNativeTrack().removeSink(forwarder);
                }
            } finally {
                try {
                    if (published) {
                        client.unpublishTrack(track.getId());
                    }
                } finally {
                    track.dispose();
                }
            }
        }

        void showPublishedVideo(RemoteParticipant participant) {
            for (TrackPublication publication : participant.getTrackPublications().values()) {
                showVideo(publication.getTrack(), participant);
            }
        }

        void showVideo(Track track, Participant participant) {
            if (!(track instanceof RemoteVideoTrack video) || closed.get() || remoteVideo.containsKey(video)) {
                return;
            }
            String identity = participant.getIdentity();
            hideVideoOf(identity);
            VideoFrameForwarder forwarder = new VideoFrameForwarder(image -> forward(identity, image));
            remoteVideo.put(video, new Attachment(identity, forwarder));
            video.addSink(forwarder);
        }

        void hideVideo(Track track) {
            if (track instanceof RemoteVideoTrack video) {
                Attachment attachment = remoteVideo.remove(video);
                if (attachment != null) {
                    video.removeSink(attachment.forwarder());
                }
            }
        }

        void hideVideoOf(String identity) {
            remoteVideo.entrySet().stream()
                    .filter(entry -> entry.getValue().identity().equals(identity))
                    .map(Map.Entry::getKey)
                    .toList()
                    .forEach(this::hideVideo);
        }

        private void forward(String identity, VideoImage image) {
            if (!closed.get() && session == this) {
                notifyListeners(l -> l.videoFrame(identity, image));
            }
        }

        private void releaseSinks() {
            List.copyOf(remoteVideo.keySet()).forEach(this::hideVideo);
            if (camera != null && camera.getNativeTrack() != null) {
                camera.getNativeTrack().removeSink(preview);
            }
        }

        void close() {
            if (!closed.compareAndSet(false, true)) {
                return;
            }
            try {
                client.getRoom().removeListener(roomListener);
                releaseSinks();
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
            if (!active()) {
                return;
            }
            if (reason == DisconnectReason.DUPLICATE_IDENTITY) {
                session = null;
                owner.close();
                changeState(VoiceState.REPLACED);
            } else {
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
                VoiceParticipant joined = toParticipant(participant, null);
                notifyListeners(l -> l.participantJoined(joined));
            }
        }

        @Override
        public void onParticipantDisconnected(Room room, RemoteParticipant participant) {
            if (active()) {
                String id = participant.getIdentity();
                owner.hideVideoOf(id);
                notifyListeners(l -> l.participantLeft(id));
            }
        }

        @Override
        public void onTrackPublished(Room room, TrackPublication publication, Participant participant) {
            publicationChanged(publication, participant);
        }

        @Override
        public void onTrackSubscribed(
                Room room, Track track, TrackPublication publication, RemoteParticipant participant) {
            if (active()) {
                owner.showVideo(track, participant);
                publicationChanged(publication, participant);
            }
        }

        @Override
        public void onTrackUnsubscribed(
                Room room, Track track, TrackPublication publication, RemoteParticipant participant) {
            if (active()) {
                owner.hideVideo(track);
                publicationChanged(publication, participant);
            }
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
