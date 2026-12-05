# Pulse

A small paid audio-call app. A caller spends wallet credits to talk to a listener, billed **₹1 per started minute**. Media is mocked. The server owns the balance and all billing; the iOS app only displays what the server returns.

- **Backend:** Node 20+ / TypeScript / Express, in-memory store (`backend/`)
- **Client:** iOS 17+, Swift + SwiftUI (`ios/`)

```
backend/
  src/
    app.ts        routes, auth middleware, Idempotency-Key handling
    auth.ts       OTP request/verify (mock SMS), bearer sessions
    wallet.ts     balance + mock top-up
    calls.ts      call lifecycle + billing (the core logic)
    store.ts      in-memory data + ledger (the only place balances change)
    server.ts     starts HTTP + the 1-second billing sweep
  test/           vitest + supertest, fake clock (no sleeps)
ios/
  Pulse.xcodeproj
  Pulse/
    App/          entry point, AppModel (session), Config (API URL)
    API/          APIClient (URLSession async/await) + Codable models
    Features/     Login, Home (wallet, top-up, listeners), Call (in-call screen)
    Support/      Keychain token store, display formatting
```

## Run the backend

```bash
cd backend
npm install
npm start            # http://localhost:3000   (npm run dev = auto-reload)
```

On startup the server seeds:

| Account | Value |
|---|---|
| Caller phone | `+910000000001`, balance **₹0** |
| Listener | **Asha**, id `lst_asha`, ₹1/min |

Any other valid phone (`+<country><number>`) can also log in. A new account is created with ₹0.

Data is in memory, so restarting the server resets everything to the seed.

## Run the tests

```bash
cd backend
npm test             # 12 tests
npm run typecheck
```

The two required tests are in `test/billing.test.ts`:

1. **"bills only once for two heartbeats in the same minute"**: two concurrent heartbeats plus a third later in the same minute produce one charge for minute 2.
2. **"auto-ends the call at zero balance with no extra debit"**: a ₹2 balance pays for 2 minutes, then the call ends at exactly 2:00 with reason `balance_exhausted`. Late heartbeats, the server sweep and a hang-up after that debit nothing more.

The suite also covers: a 61 s call bills ₹2, a sub-minute call bills ₹1, server-side auto-end with no heartbeat, dead-client timeout, double-tap start (same Idempotency-Key replays; a second live call returns 409), an empty-wallet start (402), OTP expiry, and auth checks.

## Run the iOS app

Needs Xcode 16 or later (the project uses folder-synced groups).

1. Start the backend (above).
2. Open `ios/Pulse.xcodeproj`, pick an iPhone simulator, press **Run**.
   - To run on a physical iPhone: pick your team under *Signing & Capabilities*. Then point the app at your Mac's LAN IP by setting `PULSE_API_URL=http://<mac-ip>:3000` in *Edit Scheme → Run → Environment Variables*. Without it the app uses `http://localhost:3000`, which works in the simulator.
3. Log in with the pre-filled `+910000000001` → **Send code** → **Fill dev code** → **Verify**.

If Xcode won't open the project file, `ios/project.yml` regenerates it: `brew install xcodegen && cd ios && xcodegen`.

## How to top up

- **In the app:** tap **+₹5 / +₹10 / +₹50** on the home screen (mock, no payment).
- **With curl:**

```bash
B=http://localhost:3000
CODE=$(curl -s -XPOST $B/auth/otp/request -H 'Content-Type: application/json' \
  -d '{"phone":"+910000000001"}' | sed -E 's/.*"dev_code":"([0-9]+)".*/\1/')
TOKEN=$(curl -s -XPOST $B/auth/otp/verify -H 'Content-Type: application/json' \
  -d "{\"phone\":\"+910000000001\",\"code\":\"$CODE\"}" | sed -E 's/.*"token":"([^"]+)".*/\1/')
curl -s -XPOST $B/wallet/topups -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"amount":5}'
```

The OTP is also printed in the server log as `[mock-sms] OTP for +910000000001: 123456`.

## API

All bodies are JSON. Authenticated routes need `Authorization: Bearer <token>`. Money is **integer paise** (₹1 = 100). Errors look like `{ "error": { "code": "...", "message": "..." } }`.

| Method & path | Body | Returns |
|---|---|---|
| `POST /auth/otp/request` | `{ "phone" }` | `{ phone, expires_in_seconds, dev_code }`. `dev_code` is only present when `NODE_ENV` ≠ `production` |
| `POST /auth/otp/verify` | `{ "phone", "code" }` | `{ token, expires_in_seconds, user }` |
| `GET /wallet` | – | `{ balance_paise, currency }` |
| `POST /wallet/topups` | `{ "amount" }`, whole rupees 1–10000 | `201 { topup, balance_paise, currency }` |
| `GET /listeners` | – | `{ listeners: [{ id, name, rate_paise_per_minute }] }` |
| `POST /calls` | `{ "listener_id" }` | `201` call. `402 insufficient_balance`, `409 call_in_progress` |
| `GET /calls/:id` | – | call |
| `POST /calls/:id/heartbeat` | – | call (send about every 15 s while connected) |
| `POST /calls/:id/end` | – | call (safe to repeat) |

`POST /calls` and `POST /wallet/topups` accept an optional `Idempotency-Key` header (8–128 chars). A retry with the same key returns the original response with `Idempotent-Replay: true`.

A **call** object:

```json
{
  "id": "call_…", "status": "connected | ended",
  "end_reason": null | "caller_hung_up" | "balance_exhausted" | "heartbeat_timeout",
  "listener": { "id": "lst_asha", "name": "Asha" },
  "rate_paise_per_minute": 100,
  "connected_at": "ISO-8601", "ended_at": "ISO-8601 | null",
  "elapsed_seconds": 75, "billed_minutes": 2, "charged_paise": 200,
  "paid_through_seconds": 120, "balance_paise": 300,
  "server_time": "ISO-8601"
}
```

Field names that differ from the brief: `amount` on top-up is rupees as suggested, but every balance in a response is `balance_paise`. There is also an extra `GET /listeners` so the app doesn't hard-code Asha's id.

## Billing rules (summary)

- **The first minute is debited on connect.** Starting a call needs at least ₹1.
- Minute *N* covers `[(N−1)·60s, N·60s)`. At any moment the minutes owed are `max(1, ceil(elapsed / 60s))`. The server debits only the difference from `billed_minutes`, so repeated heartbeats in one minute charge nothing.
- If a new minute starts and the balance can't pay for it, the call ends **at the end of the last paid minute** (`balance_exhausted`) with no debit. A ₹5 balance buys exactly 5 minutes, and the balance never goes negative.
- The server re-settles every live call once a second, so charges and auto-end happen on time even between heartbeats. A call with no heartbeat for 45 s ends as `heartbeat_timeout`, billed only up to the last heartbeat.

See `NOTES.md` for the reasoning.

## Demo-video script (3–5 min)

1. `npm start` in a terminal next to the simulator. `npm test` passing is a good opener.
2. Log in with `+910000000001` using the dev code. Balance shows ₹0.
3. Tap **Call** on Asha with ₹0 → "Top up your wallet" (402).
4. Top up **₹2** and start the call. Balance drops to ₹1.00 at once (minute 1 debited on connect).
5. Let it run past 1:00. At the next heartbeat the balance shows ₹0.00, Charged ₹2.00, and the orange "call ends at 2:00" warning appears.
6. At 2:00 the server ends the call and the screen shows "your balance ran out". Tap Done; the wallet shows ₹0.
7. Top up ₹5, call again, hang up at about 1:05 → charged ₹2, balance ₹3.
