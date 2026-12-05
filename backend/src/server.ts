import { createApp } from "./app.js";
import { config, SEED } from "./config.js";

const { app, calls } = createApp();

// Server-side billing clock: settle active calls every second, so minute
// boundaries, zero-balance auto-end and dead clients are handled even when
// heartbeats are late or stop.
setInterval(() => calls.sweep(), config.sweepIntervalMs).unref();

app.listen(config.port, () => {
  console.log(`Pulse API on http://localhost:${config.port}`);
  console.log(`Seeded caller ${SEED.callerPhone} (₹0), listener "${SEED.listener.name}" (${SEED.listener.id})`);
  if (config.devMode) console.log("Dev mode: OTP responses include dev_code");
});
