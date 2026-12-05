// In-memory data store. Node runs request handlers on one thread and every
// mutation below is synchronous, so each request's read-check-write sequence
// is atomic: two concurrent heartbeats can never both see "minute not billed".
// Swapping this for SQLite would mean wrapping the same sequences in a
// transaction (BEGIN IMMEDIATE), which is noted in NOTES.md.
import { SEED } from "./config.js";

export interface User {
  id: string;
  phone: string;
  balancePaise: number;
}

export interface Listener {
  id: string;
  name: string;
}

export interface OtpRecord {
  code: string;
  expiresAt: number;
  attempts: number;
}

export interface Session {
  token: string;
  userId: string;
  expiresAt: number;
}

export type LedgerKind = "topup" | "call_charge";

export interface LedgerEntry {
  id: string;
  userId: string;
  kind: LedgerKind;
  amountPaise: number; // positive = credit, negative = debit
  balanceAfterPaise: number;
  callId?: string;
  minute?: number; // which minute of the call this charge pays for
  at: number;
}

export type CallStatus = "connected" | "ended";
export type EndReason = "caller_hung_up" | "balance_exhausted" | "heartbeat_timeout";

export interface Call {
  id: string;
  callerId: string;
  listenerId: string;
  status: CallStatus;
  ratePaisePerMinute: number;
  connectedAt: number;
  endedAt?: number;
  endReason?: EndReason;
  /** Number of minutes already paid for. Minute N covers [(N-1)*60s, N*60s). */
  billedMinutes: number;
  lastHeartbeatAt: number;
}

export interface IdempotentResult {
  status: number;
  body: unknown;
}

let seq = 0;
export const newId = (prefix: string) =>
  `${prefix}_${Date.now().toString(36)}${(++seq).toString(36).padStart(4, "0")}`;

export class Store {
  users = new Map<string, User>();
  usersByPhone = new Map<string, string>();
  listeners = new Map<string, Listener>();
  otps = new Map<string, OtpRecord>(); // by phone
  sessions = new Map<string, Session>(); // by token
  ledger: LedgerEntry[] = [];
  calls = new Map<string, Call>();
  idempotency = new Map<string, IdempotentResult>();

  constructor() {
    this.createUser(SEED.callerPhone); // starts at ₹0
    this.listeners.set(SEED.listener.id, { ...SEED.listener });
  }

  createUser(phone: string): User {
    const user: User = { id: newId("usr"), phone, balancePaise: 0 };
    this.users.set(user.id, user);
    this.usersByPhone.set(phone, user.id);
    return user;
  }

  userByPhone(phone: string): User | undefined {
    const id = this.usersByPhone.get(phone);
    return id ? this.users.get(id) : undefined;
  }

  /**
   * The only place a balance changes. Rejects anything that would take the
   * balance negative, so a bug elsewhere fails loudly instead of overdrawing.
   */
  applyLedger(
    user: User,
    entry: Omit<LedgerEntry, "id" | "userId" | "balanceAfterPaise">,
  ): LedgerEntry {
    const next = user.balancePaise + entry.amountPaise;
    if (next < 0) throw new Error(`ledger would overdraw ${user.id}`);
    user.balancePaise = next;
    const row: LedgerEntry = {
      ...entry,
      id: newId("txn"),
      userId: user.id,
      balanceAfterPaise: next,
    };
    this.ledger.push(row);
    return row;
  }

  activeCallFor(callerId: string): Call | undefined {
    for (const c of this.calls.values()) {
      if (c.callerId === callerId && c.status === "connected") return c;
    }
    return undefined;
  }
}
