// Call lifecycle and billing. The server is the only thing that decides what
// is charged; heartbeats are liveness signals that also trigger a settle.
//
// Billing model ("prepaid minutes"):
//   - Minute N covers elapsed time [(N-1)*60s, N*60s).
//   - Minute 1 is debited when the call connects (start requires ≥ ₹1).
//   - Whenever we settle at time t, the minutes due are
//         due = max(1, ceil(elapsed / 60s))
//     and we debit (due - billedMinutes) minutes, one at a time.
//     `billedMinutes` only ever goes up, so settling twice in the same minute
//     charges nothing the second time. That is what makes heartbeats idempotent.
//   - If a newly started minute can't be paid, the call ends at the boundary of
//     the last paid minute with reason "balance_exhausted", and nothing is debited.
//     So a ₹5 balance buys exactly 5 minutes, and the balance never goes negative.
import type { Clock } from "./clock.js";
import { config } from "./config.js";
import { badRequest, conflict, insufficientBalance, notFound } from "./errors.js";
import { newId, type Call, type EndReason, type Store, type User } from "./store.js";

const MINUTE_MS = 60_000;

export class CallService {
  constructor(
    private store: Store,
    private clock: Clock,
  ) {}

  start(caller: User, listenerId: unknown) {
    if (typeof listenerId !== "string") {
      throw badRequest("invalid_listener", "listener_id is required");
    }
    const listener = this.store.listeners.get(listenerId);
    if (!listener) throw notFound("Listener");

    // One live call per caller. Together with the Idempotency-Key handling in
    // the route, this is the server-side guard against a double-tapped Call button.
    const existing = this.store.activeCallFor(caller.id);
    if (existing) {
      throw conflict("call_in_progress", `Call ${existing.id} is already in progress`);
    }

    const rate = config.ratePaisePerMinute;
    if (caller.balancePaise < rate) throw insufficientBalance();

    // Mock media: the listener auto-accepts, so the call connects immediately.
    const now = this.clock.now();
    const call: Call = {
      id: newId("call"),
      callerId: caller.id,
      listenerId: listener.id,
      status: "connected",
      ratePaisePerMinute: rate,
      connectedAt: now,
      billedMinutes: 0,
      lastHeartbeatAt: now,
    };
    this.store.calls.set(call.id, call);
    this.chargeMinute(call, caller, now); // debit minute 1 on connect
    return this.view(call);
  }

  heartbeat(caller: User, callId: string) {
    const call = this.getOwned(caller, callId);
    if (call.status === "connected") {
      const now = this.clock.now();
      call.lastHeartbeatAt = now;
      this.settle(call, now);
    }
    // An ended call still returns 200 with its final state so the client can
    // finish cleanly after the server ended it.
    return this.view(call);
  }

  end(caller: User, callId: string) {
    const call = this.getOwned(caller, callId);
    if (call.status === "connected") {
      const now = this.clock.now();
      this.settle(call, now); // charge a minute that started since the last settle
      if (call.status === "connected") this.finish(call, now, "caller_hung_up");
    }
    return this.view(call); // ending twice is a no-op
  }

  get(caller: User, callId: string) {
    return this.view(this.getOwned(caller, callId));
  }

  /**
   * Called by the server every second. It bills minute boundaries on time
   * without waiting for a heartbeat, ends calls that run out of balance, and
   * ends calls whose client has stopped sending heartbeats.
   */
  sweep() {
    const now = this.clock.now();
    for (const call of this.store.calls.values()) {
      if (call.status !== "connected") continue;
      const silentFor = now - call.lastHeartbeatAt;
      if (silentFor > config.heartbeatTimeoutMs) {
        // The last proof of life is the last heartbeat. Bill up to it, then stop.
        this.settle(call, call.lastHeartbeatAt);
        if (call.status === "connected") {
          this.finish(call, call.lastHeartbeatAt, "heartbeat_timeout");
        }
      } else {
        this.settle(call, now);
      }
    }
  }

  // ---- internals ---------------------------------------------------------

  private settle(call: Call, at: number) {
    const caller = this.store.users.get(call.callerId)!;
    const elapsed = Math.max(0, at - call.connectedAt);
    const due = Math.max(1, Math.ceil(elapsed / MINUTE_MS));
    while (call.billedMinutes < due) {
      if (caller.balancePaise < call.ratePaisePerMinute) {
        // Can't pay for the minute that just started. End when the paid time ran out.
        this.finish(call, call.connectedAt + call.billedMinutes * MINUTE_MS, "balance_exhausted");
        return;
      }
      this.chargeMinute(call, caller, at);
    }
  }

  private chargeMinute(call: Call, caller: User, at: number) {
    const minute = call.billedMinutes + 1;
    this.store.applyLedger(caller, {
      kind: "call_charge",
      amountPaise: -call.ratePaisePerMinute,
      callId: call.id,
      minute,
      at,
    });
    call.billedMinutes = minute;
  }

  private finish(call: Call, at: number, reason: EndReason) {
    call.status = "ended";
    call.endedAt = at;
    call.endReason = reason;
  }

  private getOwned(caller: User, callId: string): Call {
    const call = this.store.calls.get(callId);
    // Same 404 for "doesn't exist" and "not yours", so call ids can't be probed.
    if (!call || call.callerId !== caller.id) throw notFound("Call");
    return call;
  }

  view(call: Call) {
    const caller = this.store.users.get(call.callerId)!;
    const listener = this.store.listeners.get(call.listenerId)!;
    const now = this.clock.now();
    const until = call.endedAt ?? now;
    const elapsedMs = Math.max(0, until - call.connectedAt);
    const paidThroughSeconds = call.billedMinutes * 60;
    return {
      id: call.id,
      status: call.status,
      end_reason: call.endReason ?? null,
      listener: { id: listener.id, name: listener.name },
      rate_paise_per_minute: call.ratePaisePerMinute,
      connected_at: new Date(call.connectedAt).toISOString(),
      ended_at: call.endedAt ? new Date(call.endedAt).toISOString() : null,
      elapsed_seconds: Math.floor(elapsedMs / 1000),
      billed_minutes: call.billedMinutes,
      charged_paise: call.billedMinutes * call.ratePaisePerMinute,
      /** Seconds of talk time already paid for. */
      paid_through_seconds: paidThroughSeconds,
      balance_paise: caller.balancePaise,
      server_time: new Date(now).toISOString(),
    };
  }
}
