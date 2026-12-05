// Every error leaves the API as { error: { code, message } } with a matching status.
export class ApiError extends Error {
  constructor(
    public status: number,
    public code: string,
    message: string,
  ) {
    super(message);
  }
}

export const badRequest = (code: string, msg: string) => new ApiError(400, code, msg);
export const unauthorized = (msg = "Missing or invalid token") =>
  new ApiError(401, "unauthorized", msg);
export const notFound = (what: string) => new ApiError(404, "not_found", `${what} not found`);
export const conflict = (code: string, msg: string) => new ApiError(409, code, msg);
export const insufficientBalance = () =>
  new ApiError(402, "insufficient_balance", "Top up your wallet to place a call");
