# Design notes

## 1. The server is the only thing that bills

Every charge is made in `backend/src/calls.ts` and every balance change goes through `Store.applyLedger`. That function writes a ledger row and **refuses any change that would take a balance below zero**, so an overdraft bug throws instead of silently corrupting money. The iOS app never computes a charge: it shows `balance_paise`, `charged_paise` and `billed_minutes` exactly as the server returns them.

Money is stored as **integer paise** to avoid floating-point rounding.

## 2. Billing model: prepaid minutes, first minute debited on connect

The brief allowed either holding ₹1 at start or debiting the first minute on connect. **I chose to debit on connect.** A hold needs a second balance concept ("available" vs "held") plus release/capture logic. Debiting is simpler and gives the same guarantee: you can't start a call you can't pay for.

The core rule is one line:

```
minutes_due = max(1, ceil(elapsed / 60s))
```

On each settle the server debits `minutes_due − billed_minutes` minutes, one at a time. `billed_minutes` only ever increases, so settling is **idempotent**: two heartbeats in the same minute both compute the same `minutes_due`, and the second one debits nothing. A 61 s call → `ceil(61/60) = 2` → ₹2. A 60.000 s call → 1 → ₹1.

## 3. What "auto-end at zero" means

Read literally, "end when the balance reaches zero" would end a ₹5 call the moment minute 5 is paid for, giving the caller 4 minutes for ₹5. Instead, **a call ends when a new minute starts and the balance can't pay for it**. The end time is recorded as the boundary of the last paid minute, not the (later) moment the server noticed. So ₹N buys exactly N minutes, nothing extra is debited, and `elapsed_seconds` on an exhausted call is always a multiple of 60.

## 4. Heartbeats are liveness; a server sweep keeps billing on time

If billing only ran inside heartbeat requests, a ₹1 call could talk until 1:14 (the next heartbeat) and charges would depend on client timing. So `server.ts` runs `calls.sweep()` every second. It:

- settles every live call at the current time (minute charges and zero-balance auto-end happen on time), and
- ends calls with **no heartbeat for 45 s** (3 missed) as `heartbeat_timeout`, billing only up to the last heartbeat (the last proof the caller was there).

The heartbeat route calls the same `settle()`, so its response always carries up-to-date numbers. Tests call `sweep()` directly with a `FakeClock`, so no test sleeps.

The client also helps: when the server says the balance can't pay for another minute, the app schedules one extra heartbeat just after the paid time runs out. The "ended" screen then appears about 1 s after the server ends the call, not up to 15 s later.

## 5. Concurrency

Node runs handlers on one thread, and each read-check-debit sequence in `calls.ts` is synchronous (no `await` in the middle). So two heartbeats that arrive at the same moment are handled one after the other, and the second sees the updated `billed_minutes`. The test fires them with `Promise.all` to exercise this.

**With a real database** this guarantee goes away. The same sequences would need a transaction with a row lock on the call (Postgres `SELECT … FOR UPDATE`, or SQLite `BEGIN IMMEDIATE`). Alternatively, a unique constraint on `(call_id, minute)` in the ledger would make a duplicate minute charge impossible at the database level, which I'd add either way.

## 6. Double-tap safety on "Call"

Three layers, any one of which would be enough on its own for a normal double tap:

1. **Client state:** `HomeView.startCall` checks and sets `startingListenerID` on the main actor before its first `await`, so a second tap returns immediately. The button is also disabled while the request is in flight.
2. **Idempotency-Key:** each tap generates a UUID key. A network-error retry reuses the same key, and the server replays the original response instead of creating a second call.
3. **One live call per caller:** a second `POST /calls` with a different key gets `409 call_in_progress`.

## 7. Auth

The OTP is 6 digits from `crypto.randomInt`, valid for 2 minutes, single use, and burned after 5 wrong guesses. The "SMS" is a log line, and `dev_code` is returned only outside `NODE_ENV=production`. Sessions are random 192-bit bearer tokens held server-side for 24 h; the app keeps its token in the Keychain. Another user's call returns 404, the same as a missing call, so call ids can't be probed.

## 8. iOS structure

- `@Observable` + `@MainActor` view models, async/await `URLSession`, no third-party dependencies.
- `CallViewModel.run()` is started from `.task`, so its heartbeat and clock loops are cancelled automatically when the screen goes away.
- **Elapsed time:** the big timer starts from the server's `elapsed_seconds` and counts locally between heartbeats, then snaps back to the server value on each response. This is display only. Balance and charges are never interpolated.
- **Out-of-order responses:** once the app has seen `ended`, a late heartbeat response saying `connected` is ignored.
- Dates are deliberately not decoded. The UI needs only `elapsed_seconds`, which avoids `JSONDecoder`'s `.iso8601` strategy rejecting JavaScript's fractional-second timestamps.

## Trade-offs and what I'd do next

- **In-memory store:** a restart loses everything. Next step: SQLite/Postgres with the transaction and unique constraint from §5.
- **Background calls:** heartbeats stop when the app is suspended, so the server ends the call after 45 s. A real app would use CallKit plus the audio background mode. The VoIP session keeps the app alive, and the system call UI handles interruptions.
- **Not built (optional items):** refresh tokens, signed payment webhooks, listener search and pagination. A real top-up would be a payment-provider webhook (verified signature, idempotent on the provider's event id) calling the same `applyLedger`.
- **Scaling:** the 1 s sweep is fine for one process. Across many instances, I'd move the call deadline into the database (`paid_through_at`) and have a single scheduler, or a queue with delayed jobs, end expired calls.

## One thing the AI got wrong that I fixed by hand

> _TODO: fill in yourself._ Describe a specific mistake from your own session, what was wrong, how you noticed it, and the fix.
