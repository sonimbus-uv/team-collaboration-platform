package io.livekit.sdk.rtc;

import dev.onvoid.webrtc.media.video.VideoDeviceSource;
import dev.onvoid.webrtc.media.video.VideoTrack;

/** Wrapper for a local video track to be published. */
public class LocalVideoTrack {
  private final String id;
  private final String name;
  private final VideoTrack nativeTrack;
  private final int width;
  private final int height;
  private final VideoDeviceSource source;
  private String sid;
  private boolean muted;
  private boolean disposed;

  public LocalVideoTrack(String id, String name, VideoTrack nativeTrack, int width, int height) {
    this(id, name, nativeTrack, width, height, null);
  }

  public LocalVideoTrack(
      String id,
      String name,
      VideoTrack nativeTrack,
      int width,
      int height,
      VideoDeviceSource source) {
    this.id = id;
    this.name = name;
    this.nativeTrack = nativeTrack;
    this.width = width;
    this.height = height;
    this.source = source;
    this.muted = false;
  }

  public String getId() {
    return id;
  }

  public String getName() {
    return name;
  }

  public String getSid() {
    return sid;
  }

  public void setSid(String sid) {
    this.sid = sid;
  }

  public VideoTrack getNativeTrack() {
    return nativeTrack;
  }

  public int getWidth() {
    return width;
  }

  public int getHeight() {
    return height;
  }

  public boolean isMuted() {
    return muted;
  }

  public synchronized void setMuted(boolean muted) {
    if (disposed || this.muted == muted) {
      return;
    }
    if (source != null) {
      setCaptureRunning(source, !muted);
    }
    if (nativeTrack != null) {
      nativeTrack.setEnabled(!muted);
    }
    this.muted = muted;
  }

  static void setCaptureRunning(VideoDeviceSource source, boolean running) {
    try {
      if (running) {
        source.start();
      } else {
        source.stop();
      }
    } catch (Error nativeFailure) {
      if (nativeFailure.getClass() != Error.class) {
        throw nativeFailure;
      }
      throw new IllegalStateException("The native camera could not change capture state", nativeFailure);
    }
  }

  public synchronized void dispose() {
    if (disposed) {
      return;
    }
    disposed = true;
    if (nativeTrack != null) {
      nativeTrack.dispose();
    }
    if (source != null) {
      try {
        if (!muted) {
          setCaptureRunning(source, false);
        }
      } finally {
        source.dispose();
      }
    }
  }
}
