import request from "supertest";
import { createApp } from "../src/app.js";
import { FakeClock } from "../src/clock.js";
import { SEED } from "../src/config.js";

/** Fresh app + fake clock, logged in as the seeded caller. */
export async function setup() {
  const clock = new FakeClock();
  const { app, store, calls } = createApp({ clock });
  const api = request(app);

  const otp = await api.post("/auth/otp/request").send({ phone: SEED.callerPhone }).expect(200);
  const verify = await api
    .post("/auth/otp/verify")
    .send({ phone: SEED.callerPhone, code: otp.body.dev_code })
    .expect(200);
  const auth = { Authorization: `Bearer ${verify.body.token}` };

  const topUp = (amount: number) => api.post("/wallet/topups").set(auth).send({ amount });
  const balance = async () => (await api.get("/wallet").set(auth).expect(200)).body.balance_paise;
  const startCall = () => api.post("/calls").set(auth).send({ listener_id: SEED.listener.id });
  const heartbeat = (id: string) => api.post(`/calls/${id}/heartbeat`).set(auth);
  const end = (id: string) => api.post(`/calls/${id}/end`).set(auth);
  const charges = (callId: string) =>
    store.ledger.filter((e) => e.kind === "call_charge" && e.callId === callId);

  return { api, auth, clock, store, calls, topUp, balance, startCall, heartbeat, end, charges };
}
