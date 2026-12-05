import { config } from "./config.js";
import type { Clock } from "./clock.js";
import { badRequest } from "./errors.js";
import type { Store, User } from "./store.js";

export function walletView(user: User) {
  return { balance_paise: user.balancePaise, currency: "INR" };
}

export class WalletService {
  constructor(
    private store: Store,
    private clock: Clock,
  ) {}

  /** Mock top-up: `amount` is whole rupees, as in the brief's example. */
  topUp(user: User, rawAmount: unknown) {
    const amount = rawAmount;
    if (
      typeof amount !== "number" ||
      !Number.isInteger(amount) ||
      amount < 1 ||
      amount > config.maxTopupRupees
    ) {
      throw badRequest(
        "invalid_amount",
        `amount must be a whole number of rupees between 1 and ${config.maxTopupRupees}`,
      );
    }
    const entry = this.store.applyLedger(user, {
      kind: "topup",
      amountPaise: amount * 100,
      at: this.clock.now(),
    });
    return { topup: { id: entry.id, amount_paise: entry.amountPaise }, ...walletView(user) };
  }
}
