package io.livekit.sdk.rtc;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertTrue;

import dev.onvoid.webrtc.RTCSessionDescription;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

class PeerConnectionEngineCloseTest {

  @Test
  void closeWithoutInitializeDoesNotThrow() {
    PeerConnectionEngine engine = new PeerConnectionEngine();
    assertDoesNotThrow(engine::close);
    assertDoesNotThrow(engine::close);
  }

  @Test
  void repeatedCloseAfterInitializeDoesNotThrow() {
    PeerConnectionEngine engine = new PeerConnectionEngine();
    engine.initialize(List.of());
    assertDoesNotThrow(engine::close);
    assertDoesNotThrow(engine::close);
  }

  @Test
  void concurrentCloseCallsCompleteWithoutFailure() throws Exception {
    PeerConnectionEngine engine = new PeerConnectionEngine();
    engine.initialize(List.of());
    int callers = 8;
    ExecutorService pool = Executors.newFixedThreadPool(callers);
    CountDownLatch start = new CountDownLatch(1);
    AtomicInteger failures = new AtomicInteger();
    for (int i = 0; i < callers; i++) {
      pool.submit(
          () -> {
            try {
              start.await();
              engine.close();
            } catch (Throwable t) {
              failures.incrementAndGet();
            }
          });
    }
    start.countDown();
    pool.shutdown();
    assertTrue(pool.awaitTermination(30, TimeUnit.SECONDS));
    assertTrue(failures.get() == 0);
  }

  @Test
  void engineCanBeInitializedAgainAfterClose() {
    PeerConnectionEngine engine = new PeerConnectionEngine();
    engine.initialize(List.of());
    engine.close();
    engine.initialize(List.of());
    assertDoesNotThrow(engine::close);
  }

  @Test
  void closingTheConnectionWithAPublisherOfferInFlightKeepsTheEngineUsable() {
    PeerConnectionEngine engine = new PeerConnectionEngine();
    for (int round = 0; round < 8; round++) {
      engine.initialize(List.of());
      try {
        engine.createPublisherOffer(
            new RtcEngine.SdpCallback() {
              @Override
              public void onSuccess(RTCSessionDescription description) {}

              @Override
              public void onFailure(String error) {}
            });
      } finally {
        engine.close();
      }
    }
  }

  @Test
  void negotiatesFromTheCallbackWhileAnotherOfferIsRunning() throws Exception {
    PeerConnectionEngine offerer = new PeerConnectionEngine();
    PeerConnectionEngine answerer = new PeerConnectionEngine();
    offerer.initialize(List.of());
    answerer.initialize(List.of());
    ExecutorService caller = Executors.newSingleThreadExecutor();
    try {
      CompletableFuture<RTCSessionDescription> offer = new CompletableFuture<>();
      offerer.createPublisherOffer(complete(offer));

      CompletableFuture<RTCSessionDescription> answer = new CompletableFuture<>();
      answerer.handleSubscriberOffer(offer.get(10, TimeUnit.SECONDS), complete(answer));

      CompletableFuture<RTCSessionDescription> otherOffer = new CompletableFuture<>();
      caller.execute(() -> answerer.createPublisherOffer(complete(otherOffer)));
      CompletableFuture.allOf(answer, otherOffer).get(10, TimeUnit.SECONDS);
    } finally {
      caller.shutdownNow();
      answerer.close();
      offerer.close();
    }
  }

  private static RtcEngine.SdpCallback complete(CompletableFuture<RTCSessionDescription> result) {
    return new RtcEngine.SdpCallback() {
      @Override
      public void onSuccess(RTCSessionDescription description) {
        result.complete(description);
      }

      @Override
      public void onFailure(String error) {
        result.completeExceptionally(new IllegalStateException(error));
      }
    };
  }
}
