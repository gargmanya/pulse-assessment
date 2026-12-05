// All money is stored and computed in integer paise (₹1 = 100 paise) to avoid
// floating-point drift. The API exposes paise; clients format for display.
export const config = {
  port: Number(process.env.PORT ?? 3000),
  /** When true, OTP responses include `dev_code`. Never enable in production. */
  devMode: process.env.NODE_ENV !== "production",

  otpTtlMs: 2 * 60 * 1000, // OTP valid for 2 minutes
  otpMaxAttempts: 5, // wrong guesses before the code is burned
  sessionTtlMs: 24 * 60 * 60 * 1000, // access token lifetime

  ratePaisePerMinute: 100, // ₹1 per started minute
  maxTopupRupees: 10_000,

  /** A connected call with no heartbeat for this long is ended by the server. */
  heartbeatTimeoutMs: 45 * 1000, // 3 missed heartbeats at ~15s
  /** How often the server re-settles active calls on its own. */
  sweepIntervalMs: 1000,
};

export const SEED = {
  callerPhone: "+910000000001",
  listener: { id: "lst_asha", name: "Asha" },
};
