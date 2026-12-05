import { randomBytes, randomInt } from "node:crypto";
import type { Clock } from "./clock.js";
import { config } from "./config.js";
import { badRequest, unauthorized } from "./errors.js";
import type { Store, User } from "./store.js";

// E.164-ish: "+" then 8–15 digits. Good enough for a mock.
const PHONE_RE = /^\+[1-9]\d{7,14}$/;

export function normalizePhone(raw: unknown): string {
  if (typeof raw !== "string") throw badRequest("invalid_phone", "phone is required");
  const phone = raw.replace(/[\s-]/g, "");
  if (!PHONE_RE.test(phone)) {
    throw badRequest("invalid_phone", "phone must be in +<country><number> format");
  }
  return phone;
}

export class AuthService {
  constructor(
    private store: Store,
    private clock: Clock,
  ) {}

  /** Issues a fresh code (replacing any previous one). The "SMS" is a log line. */
  requestOtp(rawPhone: unknown) {
    const phone = normalizePhone(rawPhone);
    const code = randomInt(0, 1_000_000).toString().padStart(6, "0");
    this.store.otps.set(phone, {
      code,
      expiresAt: this.clock.now() + config.otpTtlMs,
      attempts: 0,
    });
    console.log(`[mock-sms] OTP for ${phone}: ${code}`);
    return {
      phone,
      expires_in_seconds: config.otpTtlMs / 1000,
      ...(config.devMode ? { dev_code: code } : {}),
    };
  }

  verifyOtp(rawPhone: unknown, rawCode: unknown) {
    const phone = normalizePhone(rawPhone);
    const code = typeof rawCode === "string" ? rawCode.trim() : "";
    const rec = this.store.otps.get(phone);
    const invalid = () => badRequest("invalid_code", "Code is incorrect or expired");

    if (!rec || rec.expiresAt <= this.clock.now()) {
      this.store.otps.delete(phone);
      throw invalid();
    }
    if (rec.code !== code) {
      rec.attempts += 1;
      if (rec.attempts >= config.otpMaxAttempts) this.store.otps.delete(phone);
      throw invalid();
    }
    this.store.otps.delete(phone); // single use

    const user = this.store.userByPhone(phone) ?? this.store.createUser(phone);
    const token = randomBytes(24).toString("base64url");
    this.store.sessions.set(token, {
      token,
      userId: user.id,
      expiresAt: this.clock.now() + config.sessionTtlMs,
    });
    return {
      token,
      expires_in_seconds: config.sessionTtlMs / 1000,
      user: { id: user.id, phone: user.phone },
    };
  }

  userForAuthHeader(header: string | undefined): User {
    const token = header?.startsWith("Bearer ") ? header.slice(7) : undefined;
    const session = token ? this.store.sessions.get(token) : undefined;
    if (!session || session.expiresAt <= this.clock.now()) throw unauthorized();
    const user = this.store.users.get(session.userId);
    if (!user) throw unauthorized();
    return user;
  }
}
