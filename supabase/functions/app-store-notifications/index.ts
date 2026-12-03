// App Store Server Notifications V2 endpoint (verify_jwt = false).
// Set this URL in App Store Connect → App → App Information → App Store Server Notifications.

import { json, serve } from "../_shared/http.ts";
import { applyTransaction, verifyNotification, verifyTransaction } from "../_shared/apple.ts";

serve(async (req) => {
  if (req.method !== "POST") return json({ ok: false }, 405);
  const { signedPayload } = await req.json().catch(() => ({})) as { signedPayload?: string };
  if (!signedPayload) return json({ ok: false }, 400);

  let note;
  try {
    note = await verifyNotification(signedPayload);
  } catch (e) {
    console.error("Notification verification failed", e);
    return json({ ok: false }, 400); // Apple will retry
  }

  const signedTx = note.value.data?.signedTransactionInfo;
  if (!signedTx) return json({ ok: true, ignored: note.value.notificationType });

  try {
    const tx = await verifyTransaction(signedTx);
    const result = await applyTransaction(tx.value, tx.env);
    console.log(`ASN ${note.value.notificationType}/${note.value.subtype ?? "-"} → ${result.userId} premium=${result.premium}`);
  } catch (e) {
    // Unknown account (e.g. purchase before sign-in): acknowledge so Apple
    // stops retrying; the app re-syncs on next launch.
    console.warn("ASN not applied", (e as Error).message);
  }
  return json({ ok: true });
});
