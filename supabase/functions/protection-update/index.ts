// The only way to change Adult Content Protection settings.
//  • Strengthening-only changes apply immediately (partners are notified).
//  • Anything that weakens protection becomes a change request:
//      – with a partner: they're emailed a one-time approval code and the
//        change applies as soon as it's entered (no waiting period).
//      – without a partner: the change applies straight away.
//  • action "cancel" withdraws the pending request.

import { HttpError, json, readJson, requireEnv, serve } from "../_shared/http.ts";
import { admin, requireUser } from "../_shared/auth.ts";
import { formatCode, hmacHex } from "../_shared/crypto.ts";
import { notifiablePartners } from "../_shared/partners.ts";
import {
  applyChange, describeChange, loadSettings, logEvent, notifyPartners, validateChange, weakenings,
} from "../_shared/protection.ts";
import { ensurePremium } from "../_shared/premium.ts";
import { codeFor } from "../_shared/review.ts";

interface Body {
  action?: "change" | "cancel";
  change?: unknown;
  signed_transaction?: string;
}

const HOUR = 3600_000;

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const user = await requireUser(req);
  const body = await readJson<Body>(req);
  const db = admin();

  if (body.action === "cancel") {
    const { data } = await db.from("protection_change_requests")
      .update({ status: "cancelled" })
      .eq("user_id", user.id).in("status", ["pending", "approved"])
      .select("id");
    if (data?.length) await logEvent(user.id, "cancelled", "Change request withdrawn");
    return json({ status: "cancelled" });
  }

  await ensurePremium(user.id, body.signed_transaction, "Adult Content Protection");
  const change = validateChange(body.change);
  const current = await loadSettings(user.id);
  const weak = weakenings(current, change);
  const description = describeChange(current, change);

  if (weak.length === 0) {
    const updated = await applyChange(user.id, change);
    await logEvent(user.id, "tightened", description.join("; "));
    await notifyPartners(user.id, "{name} updated their content protection", description);
    return json({ status: "applied", settings: publicView(updated) });
  }

  // Weakening → request. One open request at a time.
  await db.from("protection_change_requests").update({ status: "superseded" })
    .eq("user_id", user.id).in("status", ["pending", "approved"]);

  const partners = await notifiablePartners(user.id, true);
  const hasPartner = partners.length > 0;
  const now = Date.now();
  // No waiting periods: partner approval is the safeguard.
  const coolingHours = 0;
  const effectiveAt = new Date(now + coolingHours * HOUR);
  const expiresAt = new Date(effectiveAt.getTime() + 48 * HOUR);
  const summary = weak.join(" · ").slice(0, 600);

  let code: string | undefined;
  let codeHash: string | null = null;
  const id = crypto.randomUUID();
  if (hasPartner) {
    code = await codeFor(user.id);
    codeHash = await hmacHex(requireEnv("UNLOCK_CODE_PEPPER"), `protect:${id}:${code}`);
  }

  const { error } = await db.from("protection_change_requests").insert({
    id, user_id: user.id, change, summary,
    requires_code: hasPartner, code_hash: codeHash,
    effective_at: effectiveAt.toISOString(), expires_at: expiresAt.toISOString(),
  });
  if (error) throw error;
  await logEvent(user.id, "requested", summary);

  if (hasPartner) {
    const delivered = await notifyPartners(user.id, "{name} wants to weaken their content protection", weak, {
      code: formatCode(code!),
      expiresText: "in 48 hours",
      tone: "warning",
    });
    if (delivered === 0) throw new HttpError(502, "email_failed", "Couldn't reach your partner. Try again.");
  }

  return json({
    status: "pending",
    request_id: id,
    requires_code: hasPartner,
    effective_at: effectiveAt.toISOString(),
    summary,
  });
});

function publicView(r: Awaited<ReturnType<typeof loadSettings>>) {
  const { pin_hash: _h, ...rest } = r;
  return rest;
}
