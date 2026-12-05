package mx.uv.sonimbus.desktop.data.voice;

import dev.onvoid.webrtc.media.FourCC;
import dev.onvoid.webrtc.media.video.I420Buffer;
import dev.onvoid.webrtc.media.video.VideoBufferConverter;
import dev.onvoid.webrtc.media.video.VideoFrame;
import dev.onvoid.webrtc.media.video.VideoTrackSink;
import java.util.Objects;
import java.util.function.Consumer;
import java.util.function.LongSupplier;
import mx.uv.sonimbus.desktop.domain.voice.VideoImage;

final class VideoFrameForwarder implements VideoTrackSink {

    static final long MIN_INTERVAL_NANOS = 66_000_000L;

    private final Consumer<VideoImage> target;
    private final LongSupplier clock;
    private long lastForwarded;
    private boolean forwarded;

    VideoFrameForwarder(Consumer<VideoImage> target) {
        this(target, System::nanoTime);
    }

    VideoFrameForwarder(Consumer<VideoImage> target, LongSupplier clock) {
        this.target = Objects.requireNonNull(target);
        this.clock = Objects.requireNonNull(clock);
    }

    @Override
    public void onVideoFrame(VideoFrame frame) {
        try {
            if (due()) {
                target.accept(convert(frame));
            }
        } finally {
            frame.release();
        }
    }

    private static VideoImage convert(VideoFrame frame) {
        I420Buffer buffer = frame.buffer.toI420();
        try {
            int width = buffer.getWidth();
            int height = buffer.getHeight();
            byte[] pixels = new byte[width * height * 4];
            VideoBufferConverter.convertFromI420(buffer, pixels, FourCC.ARGB);
            return new VideoImage(width, height, pixels);
        } catch (Exception e) {
            throw new IllegalStateException("video frame conversion failed", e);
        } finally {
            if (buffer != frame.buffer) {
                buffer.release();
            }
        }
    }

    private synchronized boolean due() {
        long now = clock.getAsLong();
        if (forwarded && now - lastForwarded < MIN_INTERVAL_NANOS) {
            return false;
        }
        forwarded = true;
        lastForwarded = now;
        return true;
    }
}
