// Premium gate for server-enforced features.
// The app sends its latest StoreKit transaction with Premium requests. If the
// profile isn't marked Premium yet (sync missed, sandbox renewal, etc.) the
// transaction is verified against Apple's certificates and applied on the spot,
// so a paying user is never refused.

import { isPremium } from "./auth.ts";
import { HttpError } from "./http.ts";
import { applyTransaction, verifyTransaction } from "./apple.ts";

export async function ensurePremium(userId: string, signedTransaction: unknown, feature = "This feature"): Promise<void> {
  if (await isPremium(userId)) return;
  if (typeof signedTransaction === "string" && signedTransaction.split(".").length === 3) {
    try {
      const verified = await verifyTransaction(signedTransaction);
      await applyTransaction(verified.value, verified.env, userId);
    } catch (e) {
      console.error("Inline premium verification failed", e);
    }
    if (await isPremium(userId)) return;
  }
  throw new HttpError(402, "premium_required", `${feature} is part of LOCKED Premium. If you've subscribed, tap Restore purchases.`);
}
