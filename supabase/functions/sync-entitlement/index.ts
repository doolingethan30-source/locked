// Called by the app right after a purchase/restore with the StoreKit 2
// transaction JWS, so server-enforced Premium features unlock immediately.

import { HttpError, json, readJson, serve } from "../_shared/http.ts";
import { requireUser } from "../_shared/auth.ts";
import { applyTransaction, verifyTransaction } from "../_shared/apple.ts";

interface Body {
  signed_transaction: string;
}

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const user = await requireUser(req);
  const { signed_transaction } = await readJson<Body>(req);
  if (!signed_transaction || signed_transaction.split(".").length !== 3) throw new HttpError(400, "invalid_transaction");

  let verified;
  try {
    verified = await verifyTransaction(signed_transaction);
  } catch (e) {
    console.error("Transaction verification failed", e);
    const reason = e instanceof Error ? e.message : String(e);
    throw new HttpError(400, "verification_failed", `Couldn't verify this purchase (${reason.slice(0, 120)}).`);
  }
  try {
    const result = await applyTransaction(verified.value, verified.env, user.id);
    return json({ premium: result.premium, expires_at: result.expiresAt });
  } catch (e) {
    throw new HttpError(409, "entitlement_conflict", (e as Error).message);
  }
});
