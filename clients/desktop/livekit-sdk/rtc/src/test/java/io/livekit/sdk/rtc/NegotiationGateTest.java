package io.livekit.sdk.rtc;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class NegotiationGateTest {

  @Test
  void requestsDuringAnOfferAreCoalescedIntoOneMore() {
    NegotiationGate gate = new NegotiationGate();

    assertTrue(gate.begin());
    assertFalse(gate.begin());
    assertFalse(gate.begin());
    assertTrue(gate.finish());
    assertTrue(gate.begin());
    assertFalse(gate.finish());
  }

  @Test
  void resetForgetsTheOfferInFlight() {
    NegotiationGate gate = new NegotiationGate();
    gate.begin();
    gate.begin();

    gate.reset();

    assertTrue(gate.begin());
    assertFalse(gate.finish());
  }

  @Test
  void closingDiscardsPendingOffersAndRejectsLateCallbacksUntilReopened() {
    NegotiationGate gate = new NegotiationGate();
    assertTrue(gate.begin());
    assertFalse(gate.begin());

    gate.stop();
    assertFalse(gate.finish());
    gate.reset();
    assertFalse(gate.begin());

    gate.start();
    assertTrue(gate.begin());
    assertFalse(gate.finish());
  }
}
