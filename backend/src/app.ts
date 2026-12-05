import express, { type NextFunction, type Request, type Response } from "express";
import { AuthService } from "./auth.js";
import { CallService } from "./calls.js";
import { systemClock, type Clock } from "./clock.js";
import { config } from "./config.js";
import { ApiError, badRequest } from "./errors.js";
import { Store, type User } from "./store.js";
import { walletView, WalletService } from "./wallet.js";

export interface AppDeps {
  store?: Store;
  clock?: Clock;
}

type AuthedRequest = Request & { user: User };

export function createApp(deps: AppDeps = {}) {
  const store = deps.store ?? new Store();
  const clock = deps.clock ?? systemClock;
  const auth = new AuthService(store, clock);
  const wallet = new WalletService(store, clock);
  const calls = new CallService(store, clock);

  const app = express();
  app.use(express.json());

  // Wrap handlers so thrown ApiErrors become JSON responses.
  const h =
    (fn: (req: Request, res: Response) => unknown) =>
    (req: Request, res: Response, next: NextFunction) => {
      try {
        const out = fn(req, res);
        if (!res.headersSent) res.json(out);
      } catch (e) {
        next(e);
      }
    };

  const requireAuth = (req: Request, _res: Response, next: NextFunction) => {
    try {
      (req as AuthedRequest).user = auth.userForAuthHeader(req.header("authorization"));
      next();
    } catch (e) {
      next(e);
    }
  };
  const userOf = (req: Request) => (req as AuthedRequest).user;

  /**
   * Optional Idempotency-Key support for POSTs that create things. A retried
   * request with the same key (from the same user, on the same route) gets the
   * original response back instead of running again.
   */
  const idempotent =
    (scope: string, fn: (req: Request) => unknown) => (req: Request, res: Response, next: NextFunction) => {
      const key = req.header("idempotency-key");
      if (key !== undefined && (key.length < 8 || key.length > 128)) {
        return next(badRequest("invalid_idempotency_key", "Idempotency-Key must be 8–128 chars"));
      }
      const storeKey = key ? `${userOf(req).id}:${scope}:${key}` : undefined;
      const prior = storeKey ? store.idempotency.get(storeKey) : undefined;
      if (prior) return res.status(prior.status).set("Idempotent-Replay", "true").json(prior.body);
      try {
        const body = fn(req);
        if (storeKey) store.idempotency.set(storeKey, { status: 201, body });
        res.status(201).json(body);
      } catch (e) {
        if (storeKey && e instanceof ApiError) {
          store.idempotency.set(storeKey, { status: e.status, body: errorBody(e) });
        }
        next(e);
      }
    };

  app.get("/health", (_req, res) => res.json({ ok: true }));

  // --- auth ---
  app.post("/auth/otp/request", h((req) => auth.requestOtp(req.body?.phone)));
  app.post("/auth/otp/verify", h((req) => auth.verifyOtp(req.body?.phone, req.body?.code)));

  // --- wallet ---
  app.get("/wallet", requireAuth, h((req) => walletView(userOf(req))));
  app.post(
    "/wallet/topups",
    requireAuth,
    idempotent("topup", (req) => wallet.topUp(userOf(req), req.body?.amount)),
  );

  // --- listeners ---
  app.get(
    "/listeners",
    requireAuth,
    h(() => ({
      listeners: [...store.listeners.values()].map((l) => ({
        ...l,
        rate_paise_per_minute: config.ratePaisePerMinute,
      })),
    })),
  );

  // --- calls ---
  app.post(
    "/calls",
    requireAuth,
    idempotent("call", (req) => calls.start(userOf(req), req.body?.listener_id)),
  );
  app.get("/calls/:id", requireAuth, h((req) => calls.get(userOf(req), req.params.id)));
  app.post("/calls/:id/heartbeat", requireAuth, h((req) => calls.heartbeat(userOf(req), req.params.id)));
  app.post("/calls/:id/end", requireAuth, h((req) => calls.end(userOf(req), req.params.id)));

  // --- errors ---
  app.use((_req: Request, _res: Response, next: NextFunction) =>
    next(new ApiError(404, "not_found", "Route not found")),
  );
  app.use((err: unknown, _req: Request, res: Response, _next: NextFunction) => {
    if (err instanceof ApiError) return res.status(err.status).json(errorBody(err));
    if (err instanceof SyntaxError) {
      return res.status(400).json({ error: { code: "invalid_json", message: "Body is not valid JSON" } });
    }
    console.error(err);
    res.status(500).json({ error: { code: "internal", message: "Something went wrong" } });
  });

  return { app, store, calls };
}

function errorBody(e: ApiError) {
  return { error: { code: e.code, message: e.message } };
}
