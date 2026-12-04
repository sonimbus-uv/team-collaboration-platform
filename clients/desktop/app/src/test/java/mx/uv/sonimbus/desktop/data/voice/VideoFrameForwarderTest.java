package mx.uv.sonimbus.desktop.data.voice;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import dev.onvoid.webrtc.media.video.NativeI420Buffer;
import dev.onvoid.webrtc.media.video.VideoFrame;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import mx.uv.sonimbus.desktop.domain.voice.VideoImage;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

class VideoFrameForwarderTest {

    @BeforeAll
    static void loadNativeLibrary() throws ClassNotFoundException {
        Class.forName("dev.onvoid.webrtc.PeerConnectionFactory");
    }

    private final AtomicInteger released = new AtomicInteger();

    private VideoFrame redFrame() {
        NativeI420Buffer buffer = NativeI420Buffer.allocate(4, 4);
        fill(buffer.getDataY(), 76);
        fill(buffer.getDataU(), 85);
        fill(buffer.getDataV(), 255);
        return new VideoFrame(buffer, 0L) {
            @Override
            public void release() {
                released.incrementAndGet();
            }
        };
    }

    private static void fill(ByteBuffer plane, int value) {
        for (int i = 0; i < plane.limit(); i++) {
            plane.put(i, (byte) value);
        }
    }

    @Test
    void framesAreConvertedToBgra() {
        List<VideoImage> images = new ArrayList<>();
        new VideoFrameForwarder(images::add).onVideoFrame(redFrame());

        byte[] pixels = images.getFirst().bgra();
        assertTrue((pixels[0] & 255) < 20);
        assertTrue((pixels[1] & 255) < 20);
        assertTrue((pixels[2] & 255) > 235);
        assertEquals(255, pixels[3] & 255);
    }

    @Test
    void framesArrivingTooSoonAreDropped() {
        List<VideoImage> images = new ArrayList<>();
        AtomicLong now = new AtomicLong();
        VideoFrameForwarder forwarder = new VideoFrameForwarder(images::add, now::get);
        VideoFrame frame = redFrame();

        forwarder.onVideoFrame(frame);
        now.set(VideoFrameForwarder.MIN_INTERVAL_NANOS - 1);
        forwarder.onVideoFrame(frame);
        now.set(VideoFrameForwarder.MIN_INTERVAL_NANOS);
        forwarder.onVideoFrame(frame);

        assertEquals(2, images.size());
        assertEquals(3, released.get());
    }
}
