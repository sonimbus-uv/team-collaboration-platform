package io.livekit.sdk.rtc;

import dev.onvoid.webrtc.*;
import dev.onvoid.webrtc.media.MediaStreamTrack;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;
import java.util.function.Consumer;

/**
 * WebRTC engine implementation using webrtc-java library. Manages publisher and subscriber peer
 * connections.
 */
public class PeerConnectionEngine implements RtcEngine, DataChannelManager.DataChannelListener {

  private PeerConnectionFactory factory;
  private volatile RTCPeerConnection publisherPc;
  private RTCPeerConnection subscriberPc;
  private RTCConfiguration rtcConfig;
  private volatile RtcEngineListener listener;
  private DataChannelManager dataChannelManager;
  private MediaDevicesHelper mediaDevicesHelper;
  private volatile ExecutorService signalingCallbacks;

  private final Map<String, RTCRtpSender> trackSenders = new ConcurrentHashMap<>();
  private final List<String> streamIds = new ArrayList<>();

  private volatile boolean initialized = false;
  private boolean closed = false;
  private boolean closing;

  public PeerConnectionEngine() {
    streamIds.add("livekit");
    this.dataChannelManager = new DataChannelManager();
    this.dataChannelManager.setListener(this);
  }

  @Override
  public synchronized void initialize(List<IceServerConfig> iceServers) {
    if (initialized || closing) {
      return;
    }
    closed = false;

    factory = new PeerConnectionFactory();

    rtcConfig = new RTCConfiguration();
    rtcConfig.bundlePolicy = RTCBundlePolicy.MAX_BUNDLE;

    for (IceServerConfig config : iceServers) {
      RTCIceServer iceServer = new RTCIceServer();
      for (String url : config.getUrls()) {
        iceServer.urls.add(url);
      }
      if (config.getUsername() != null) {
        iceServer.username = config.getUsername();
      }
      if (config.getCredential() != null) {
        iceServer.password = config.getCredential();
      }
      rtcConfig.iceServers.add(iceServer);
    }

    ExecutorService callbacks = Executors.newSingleThreadExecutor(action -> {
      Thread thread = new Thread(action, "livekit-rtc-signaling");
      thread.setDaemon(true);
      return thread;
    });
    signalingCallbacks = callbacks;
    publisherPc = factory.createPeerConnection(rtcConfig, new PublisherObserver(callbacks));
    subscriberPc = factory.createPeerConnection(rtcConfig, new SubscriberObserver(callbacks));

    // Create data channels on publisher connection
    dataChannelManager.createDataChannels(publisherPc);

    // Initialize media devices helper
    mediaDevicesHelper = new MediaDevicesHelper(factory);

    initialized = true;
  }

  @Override
  public synchronized void createPublisherOffer(SdpCallback callback) {
    RTCPeerConnection connection = publisherPc;
    if (connection == null) {
      callback.onFailure("Publisher connection not initialized");
      return;
    }

    RTCOfferOptions options = new RTCOfferOptions();
    ExecutorService callbacks = signalingCallbacks;
    connection.createOffer(
        options,
        new CreateSessionDescriptionObserver() {
          @Override
          public void onSuccess(RTCSessionDescription description) {
            dispatch(callbacks, () -> {
              synchronized (PeerConnectionEngine.this) {
                if (publisherPc == connection) {
                  setLocalDescription(connection, description, callback, callbacks);
                }
              }
            });
          }

          @Override
          public void onFailure(String error) {
            dispatch(callbacks, () -> callback.onFailure("Failed to create offer: " + error));
          }
        });
  }

  @Override
  public synchronized void setPublisherAnswer(RTCSessionDescription answer, SdpCallback callback) {
    if (publisherPc == null) {
      callback.onFailure("Publisher connection not initialized");
      return;
    }

    ExecutorService callbacks = signalingCallbacks;
    publisherPc.setRemoteDescription(
        answer,
        new SetSessionDescriptionObserver() {
          @Override
          public void onSuccess() {
            dispatch(callbacks, () -> callback.onSuccess(answer));
          }

          @Override
          public void onFailure(String error) {
            dispatch(callbacks, () -> callback.onFailure("Failed to set remote description: " + error));
          }
        });
  }

  @Override
  public synchronized void handleSubscriberOffer(RTCSessionDescription offer, SdpCallback callback) {
    RTCPeerConnection connection = subscriberPc;
    if (connection == null) {
      callback.onFailure("Subscriber connection not initialized");
      return;
    }

    ExecutorService callbacks = signalingCallbacks;
    connection.setRemoteDescription(
        offer,
        new SetSessionDescriptionObserver() {
          @Override
          public void onSuccess() {
            dispatch(callbacks, () -> {
              synchronized (PeerConnectionEngine.this) {
                if (subscriberPc == connection) {
                  createSubscriberAnswer(connection, callback, callbacks);
                }
              }
            });
          }

          @Override
          public void onFailure(String error) {
            dispatch(callbacks, () -> callback.onFailure("Failed to set remote offer: " + error));
          }
        });
  }

  private void createSubscriberAnswer(
      RTCPeerConnection connection, SdpCallback callback, ExecutorService callbacks) {
    connection.createAnswer(
        new RTCAnswerOptions(),
        new CreateSessionDescriptionObserver() {
          @Override
          public void onSuccess(RTCSessionDescription answer) {
            dispatch(callbacks, () -> {
              synchronized (PeerConnectionEngine.this) {
                if (subscriberPc == connection) {
                  setLocalDescription(connection, answer, callback, callbacks);
                }
              }
            });
          }

          @Override
          public void onFailure(String error) {
            dispatch(callbacks, () -> callback.onFailure("Failed to create answer: " + error));
          }
        });
  }

  private void setLocalDescription(
      RTCPeerConnection connection, RTCSessionDescription description, SdpCallback callback,
      ExecutorService callbacks) {
    connection.setLocalDescription(
        description,
        new SetSessionDescriptionObserver() {
          @Override
          public void onSuccess() {
            dispatch(callbacks, () -> callback.onSuccess(description));
          }

          @Override
          public void onFailure(String error) {
            dispatch(callbacks, () -> callback.onFailure("Failed to set local description: " + error));
          }
        });
  }

  private void dispatch(ExecutorService callbacks, Runnable event) {
    if (callbacks != signalingCallbacks) {
      return;
    }
    try {
      callbacks.execute(() -> {
        if (callbacks == signalingCallbacks) {
          event.run();
        }
      });
    } catch (RejectedExecutionException closedCallbacks) {
      if (callbacks == signalingCallbacks) {
        throw closedCallbacks;
      }
    }
  }

  private void dispatchToListener(ExecutorService callbacks, Consumer<RtcEngineListener> event) {
    dispatch(callbacks, () -> {
      RtcEngineListener target = listener;
      if (target != null) {
        event.accept(target);
      }
    });
  }

  @Override
  public synchronized void addIceCandidate(RTCIceCandidate candidate, int target) {
    RTCPeerConnection pc = (target == TARGET_PUBLISHER) ? publisherPc : subscriberPc;
    if (pc != null) {
      pc.addIceCandidate(candidate);
    }
  }

  @Override
  public void addAudioTrack(LocalAudioTrack track) {
    RTCPeerConnection connection = publisherPc;
    if (connection == null || track.getNativeTrack() == null) {
      return;
    }

    RTCRtpSender sender = connection.addTrack(track.getNativeTrack(), streamIds);
    if (sender != null) {
      trackSenders.put(track.getId(), sender);
    }
  }

  @Override
  public void addVideoTrack(LocalVideoTrack track) {
    RTCPeerConnection connection = publisherPc;
    if (connection == null || track.getNativeTrack() == null) {
      return;
    }

    RTCRtpSender sender = connection.addTrack(track.getNativeTrack(), streamIds);
    if (sender != null) {
      trackSenders.put(track.getId(), sender);
    }
  }

  @Override
  public void removeTrack(String trackId) {
    RTCPeerConnection connection = publisherPc;
    RTCRtpSender sender = trackSenders.remove(trackId);
    if (sender != null && connection != null) {
      connection.removeTrack(sender);
    }
  }

  @Override
  public void setTrackMuted(String trackId, boolean muted) {
    RTCRtpSender sender = trackSenders.get(trackId);
    if (sender != null && sender.getTrack() != null) {
      sender.getTrack().setEnabled(!muted);
    }
  }

  @Override
  public void close() {
    PeerConnectionFactory oldFactory;
    RTCPeerConnection oldPublisher;
    RTCPeerConnection oldSubscriber;
    MediaDevicesHelper oldMediaDevices;
    ExecutorService oldCallbacks;
    synchronized (this) {
      if (closed) {
        return;
      }
      closed = true;
      closing = true;
      initialized = false;
      oldFactory = factory;
      oldPublisher = publisherPc;
      oldSubscriber = subscriberPc;
      oldMediaDevices = mediaDevicesHelper;
      oldCallbacks = signalingCallbacks;
      signalingCallbacks = null;
      factory = null;
      publisherPc = null;
      subscriberPc = null;
      mediaDevicesHelper = null;
      trackSenders.clear();
    }
    try {
      if (oldCallbacks != null) {
        oldCallbacks.shutdown();
      }
      dataChannelManager.close();
      if (oldMediaDevices != null) {
        oldMediaDevices.dispose();
      }
      if (oldPublisher != null) {
        oldPublisher.close();
      }
      if (oldSubscriber != null) {
        oldSubscriber.close();
      }
      if (oldFactory != null) {
        oldFactory.dispose();
      }
    } finally {
      synchronized (this) {
        closing = false;
      }
    }
  }

  @Override
  public void setListener(RtcEngineListener listener) {
    this.listener = listener;
  }

  /** Update ICE servers configuration for ICE restart. */
  public synchronized void updateIceServers(List<IceServerConfig> iceServers) {
    if (!initialized) {
      return;
    }
    rtcConfig.iceServers.clear();
    for (IceServerConfig config : iceServers) {
      RTCIceServer iceServer = new RTCIceServer();
      for (String url : config.getUrls()) {
        iceServer.urls.add(url);
      }
      if (config.getUsername() != null) {
        iceServer.username = config.getUsername();
      }
      if (config.getCredential() != null) {
        iceServer.password = config.getCredential();
      }
      rtcConfig.iceServers.add(iceServer);
    }

    if (publisherPc != null) {
      publisherPc.setConfiguration(rtcConfig);
    }
    if (subscriberPc != null) {
      subscriberPc.setConfiguration(rtcConfig);
    }
  }

  /** Trigger ICE restart on publisher connection. */
  public synchronized void restartPublisherIce() {
    if (publisherPc != null) {
      publisherPc.restartIce();
    }
  }

  /** Trigger ICE restart on subscriber connection. */
  public synchronized void restartSubscriberIce() {
    if (subscriberPc != null) {
      subscriberPc.restartIce();
    }
  }

  /** Send data through the data channel. */
  public boolean sendData(byte[] data, boolean reliable) {
    return dataChannelManager.send(data, reliable);
  }

  /** Check if reliable data channel is open. */
  public boolean isReliableDataChannelOpen() {
    return dataChannelManager.isReliableOpen();
  }

  /** Check if lossy data channel is open. */
  public boolean isLossyDataChannelOpen() {
    return dataChannelManager.isLossyOpen();
  }

  /** Get the data channel manager. */
  public DataChannelManager getDataChannelManager() {
    return dataChannelManager;
  }

  /** Get the media devices helper for device enumeration and track creation. */
  public MediaDevicesHelper getMediaDevicesHelper() {
    return mediaDevicesHelper;
  }

  // DataChannelManager.DataChannelListener implementation

  @Override
  public void onDataChannelOpen(boolean reliable) {
    // Channel opened, no-op for now
  }

  @Override
  public void onDataReceived(byte[] data, boolean reliable) {
    if (listener != null) {
      listener.onDataReceived(data, reliable);
    }
  }

  // Publisher PeerConnection observer
  private class PublisherObserver implements PeerConnectionObserver {
    private final ExecutorService callbacks;

    PublisherObserver(ExecutorService callbacks) {
      this.callbacks = callbacks;
    }

    @Override
    public void onIceCandidate(RTCIceCandidate candidate) {
      dispatchToListener(callbacks, target -> target.onIceCandidate(candidate, TARGET_PUBLISHER));
    }

    @Override
    public void onIceConnectionChange(RTCIceConnectionState state) {
      dispatchToListener(callbacks, target -> target.onPublisherIceConnectionChange(state));
    }

    @Override
    public void onSignalingChange(RTCSignalingState state) {}

    @Override
    public void onIceGatheringChange(RTCIceGatheringState state) {}

    @Override
    public void onRenegotiationNeeded() {
      dispatchToListener(callbacks, RtcEngineListener::onPublisherNegotiationNeeded);
    }

    @Override
    public void onConnectionChange(RTCPeerConnectionState state) {}

    @Override
    public void onAddStream(dev.onvoid.webrtc.media.MediaStream stream) {}

    @Override
    public void onRemoveStream(dev.onvoid.webrtc.media.MediaStream stream) {}

    @Override
    public void onDataChannel(RTCDataChannel dataChannel) {}

    @Override
    public void onTrack(RTCRtpTransceiver transceiver) {}
  }

  // Subscriber PeerConnection observer
  private class SubscriberObserver implements PeerConnectionObserver {
    private final ExecutorService callbacks;

    SubscriberObserver(ExecutorService callbacks) {
      this.callbacks = callbacks;
    }

    @Override
    public void onIceCandidate(RTCIceCandidate candidate) {
      dispatchToListener(callbacks, target -> target.onIceCandidate(candidate, TARGET_SUBSCRIBER));
    }

    @Override
    public void onIceConnectionChange(RTCIceConnectionState state) {
      dispatchToListener(callbacks, target -> target.onSubscriberIceConnectionChange(state));
    }

    @Override
    public void onSignalingChange(RTCSignalingState state) {}

    @Override
    public void onIceGatheringChange(RTCIceGatheringState state) {}

    @Override
    public void onRenegotiationNeeded() {}

    @Override
    public void onConnectionChange(RTCPeerConnectionState state) {}

    @Override
    public void onAddStream(dev.onvoid.webrtc.media.MediaStream stream) {}

    @Override
    public void onRemoveStream(dev.onvoid.webrtc.media.MediaStream stream) {}

    @Override
    public void onDataChannel(RTCDataChannel dataChannel) {}

    @Override
    public void onTrack(RTCRtpTransceiver transceiver) {
      if (listener != null && transceiver.getReceiver() != null) {
        MediaStreamTrack track = transceiver.getReceiver().getTrack();
        if (track != null) {
          listener.onRemoteTrackReceived(track, transceiver, new String[] {"livekit"});
        }
      }
    }
  }
}
