package io.livekit.sdk.rtc;

final class NegotiationGate {

  private boolean inFlight;
  private boolean pending;
  private boolean stopped;

  synchronized boolean begin() {
    if (stopped) {
      return false;
    }
    if (inFlight) {
      pending = true;
      return false;
    }
    inFlight = true;
    return true;
  }

  synchronized boolean finish() {
    boolean again = pending;
    inFlight = false;
    pending = false;
    return again;
  }

  synchronized void reset() {
    inFlight = false;
    pending = false;
  }

  synchronized void stop() {
    stopped = true;
    reset();
  }

  synchronized void start() {
    stopped = false;
    reset();
  }
}
