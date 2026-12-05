import { describe, expect, it } from "vitest";
import { setup } from "./helpers.js";

describe("billing", () => {
  // REQUIRED TEST 1
  it("bills only once for two heartbeats in the same minute", async () => {
    const t = await setup();
    await t.topUp(5).expect(201);
    const call = (await t.startCall().expect(201)).body;
    expect(call.balance_paise).toBe(400); // minute 1 debited on connect

    // Move into minute 2, then send two heartbeats in that minute
    // (one sent at the same instant, one a few seconds later).
    t.clock.advanceSeconds(65);
    const [a, b] = await Promise.all([t.heartbeat(call.id), t.heartbeat(call.id)]);
    t.clock.advanceSeconds(10);
    const c = await t.heartbeat(call.id).expect(200);

    expect(a.status).toBe(200);
    expect(b.status).toBe(200);
    expect(c.body.billed_minutes).toBe(2);
    expect(c.body.balance_paise).toBe(300); // ₹5 − ₹1 (minute 1) − ₹1 (minute 2)
    expect(t.charges(call.id).map((e) => e.minute)).toEqual([1, 2]); // no duplicate minute 2
  });

  // REQUIRED TEST 2
  it("auto-ends the call at zero balance with no extra debit", async () => {
    const t = await setup();
    await t.topUp(2).expect(201);
    const call = (await t.startCall().expect(201)).body; // pays minute 1 → ₹1 left

    t.clock.advanceSeconds(61);
    const hb1 = (await t.heartbeat(call.id).expect(200)).body; // pays minute 2 → ₹0
    expect(hb1.status).toBe("connected");
    expect(hb1.balance_paise).toBe(0);

    // Minute 3 starts but can't be paid for: the server ends the call.
    t.clock.advanceSeconds(60); // elapsed 121s
    const hb2 = (await t.heartbeat(call.id).expect(200)).body;
    expect(hb2.status).toBe("ended");
    expect(hb2.end_reason).toBe("balance_exhausted");
    expect(hb2.elapsed_seconds).toBe(120); // ended when the paid time ran out
    expect(hb2.billed_minutes).toBe(2);
    expect(hb2.balance_paise).toBe(0);

    // Late heartbeats, the background sweep and a hang-up after the end
    // must not debit anything more.
    t.clock.advanceSeconds(30);
    await t.heartbeat(call.id).expect(200);
    t.calls.sweep();
    const ended = (await t.end(call.id).expect(200)).body;
    expect(ended.end_reason).toBe("balance_exhausted");
    expect(await t.balance()).toBe(0);
    expect(t.charges(call.id)).toHaveLength(2);
  });

  it("auto-ends at zero from the server sweep even with no heartbeat", async () => {
    const t = await setup();
    await t.topUp(1).expect(201);
    const call = (await t.startCall().expect(201)).body;
    expect(call.balance_paise).toBe(0);

    t.clock.advanceSeconds(30);
    await t.heartbeat(call.id).expect(200);
    t.clock.advanceSeconds(31); // 61s elapsed, last heartbeat 31s ago (still alive)
    t.calls.sweep();

    const after = (await t.api.get(`/calls/${call.id}`).set(t.auth).expect(200)).body;
    expect(after.status).toBe("ended");
    expect(after.end_reason).toBe("balance_exhausted");
    expect(after.elapsed_seconds).toBe(60);
    expect(t.charges(call.id)).toHaveLength(1);
  });

  it("bills ₹2 for a 61-second call", async () => {
    const t = await setup();
    await t.topUp(5).expect(201);
    const call = (await t.startCall().expect(201)).body;
    t.clock.advanceSeconds(61);
    const ended = (await t.end(call.id).expect(200)).body; // no heartbeat in between
    expect(ended.status).toBe("ended");
    expect(ended.end_reason).toBe("caller_hung_up");
    expect(ended.charged_paise).toBe(200);
    expect(await t.balance()).toBe(300);
  });

  it("bills ₹1 for a call that ends inside the first minute", async () => {
    const t = await setup();
    await t.topUp(5).expect(201);
    const call = (await t.startCall().expect(201)).body;
    t.clock.advanceSeconds(59);
    await t.heartbeat(call.id).expect(200);
    const ended = (await t.end(call.id).expect(200)).body;
    expect(ended.charged_paise).toBe(100);
  });

  it("ends a call whose client stops sending heartbeats, billing only up to the last one", async () => {
    const t = await setup();
    await t.topUp(5).expect(201);
    const call = (await t.startCall().expect(201)).body;
    t.clock.advanceSeconds(15);
    await t.heartbeat(call.id).expect(200);
    t.clock.advanceSeconds(120); // client went silent
    t.calls.sweep();
    const after = (await t.api.get(`/calls/${call.id}`).set(t.auth).expect(200)).body;
    expect(after.status).toBe("ended");
    expect(after.end_reason).toBe("heartbeat_timeout");
    expect(after.elapsed_seconds).toBe(15);
    expect(after.charged_paise).toBe(100);
  });
});
