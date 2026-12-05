import { describe, expect, it } from "vitest";
import { SEED } from "../src/config.js";
import { setup } from "./helpers.js";

describe("auth", () => {
  it("rejects a wrong code, then an expired one", async () => {
    const t = await setup();
    await t.api.post("/auth/otp/request").send({ phone: SEED.callerPhone }).expect(200);
    const bad = await t.api.post("/auth/otp/verify").send({ phone: SEED.callerPhone, code: "000000x" });
    expect(bad.status).toBe(400);

    const otp = await t.api.post("/auth/otp/request").send({ phone: SEED.callerPhone }).expect(200);
    t.clock.advanceSeconds(121);
    await t.api
      .post("/auth/otp/verify")
      .send({ phone: SEED.callerPhone, code: otp.body.dev_code })
      .expect(400);
  });

  it("requires a token for wallet and calls", async () => {
    const t = await setup();
    await t.api.get("/wallet").expect(401);
    await t.api.post("/calls").send({ listener_id: SEED.listener.id }).expect(401);
  });
});

describe("wallet", () => {
  it("seeded caller starts at 0 and top-up credits it", async () => {
    const t = await setup();
    expect(await t.balance()).toBe(0);
    const res = await t.topUp(5).expect(201);
    expect(res.body.balance_paise).toBe(500);
    await t.topUp(0).expect(400);
    await t.topUp(2.5).expect(400);
  });
});

describe("start call", () => {
  it("refuses to start with an empty wallet", async () => {
    const t = await setup();
    const res = await t.startCall().expect(402);
    expect(res.body.error.code).toBe("insufficient_balance");
  });

  it("is safe against a double tap: same Idempotency-Key replays, a second call is refused", async () => {
    const t = await setup();
    await t.topUp(5).expect(201);
    const send = (key: string) =>
      t.api
        .post("/calls")
        .set(t.auth)
        .set("Idempotency-Key", key)
        .send({ listener_id: SEED.listener.id });

    const [first, replay] = await Promise.all([send("tap-aaaaaaaa"), send("tap-aaaaaaaa")]);
    expect(first.status).toBe(201);
    expect(replay.status).toBe(201);
    expect(replay.body.id).toBe(first.body.id);

    // A different key while the call is live is a conflict, not a second call.
    const other = await send("tap-bbbbbbbb");
    expect(other.status).toBe(409);
    expect(other.body.error.code).toBe("call_in_progress");

    expect(await t.balance()).toBe(400); // charged exactly once
  });

  it("does not let another user touch my call", async () => {
    const t = await setup();
    await t.topUp(5).expect(201);
    const call = (await t.startCall().expect(201)).body;

    const otp = await t.api.post("/auth/otp/request").send({ phone: "+919999999999" });
    const v = await t.api.post("/auth/otp/verify").send({ phone: "+919999999999", code: otp.body.dev_code });
    await t.api.post(`/calls/${call.id}/end`).set({ Authorization: `Bearer ${v.body.token}` }).expect(404);
  });
});
