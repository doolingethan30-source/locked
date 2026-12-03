// Approves (partner code) and/or finalises (cooling-off elapsed) the pending
// protection change request, then applies it and notifies partners.
// Call without a code to finalise a request whose code was already accepted
// or that needs no code.

import { HttpError, json, readJson, requireEnv, serve, UUID_RE } from "../_shared/http.ts";
import { admin, requireUser } from "../_shared/auth.ts";
import { hmacHex, timingSafeEqual } from "../_shared/crypto.ts";
import { applyChange, logEvent, notifyPartners, type ProtectionChange } from "../_shared/protection.ts";

interface Body {
  request_id: string;
  code?: string;
}

const MAX_ATTEMPTS = 5;

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const user = await requireUser(req);
  const { request_id, code } = await readJson<Body>(req);
  if (!UUID_RE.test(request_id ?? "")) throw new HttpError(400, "invalid_request_id");

  const db = admin();
  const { data: r, error } = await db.from("protection_change_requests").select("*")
    .eq("id", request_id).maybeSingle();
  if (error) throw error;
  if (!r || r.user_id !== user.id) throw new HttpError(404, "request_not_found");
  if (r.status === "applied") return json({ status: "applied" });
  if (r.status !== "pending" && r.status !== "approved") throw new HttpError(409, "request_closed", "This request is no longer active.");
  if (new Date(r.expires_at).getTime() < Date.now()) {
    await db.from("protection_change_requests").update({ status: "expired" }).eq("id", r.id);
    throw new HttpError(410, "request_expired", "This request expired. Make a new one.");
  }

  let approved = r.status === "approved" || !r.requires_code;
  if (!approved) {
    const digits = String(code ?? "").replace(/\D/g, "");
    if (digits.length !== 6) throw new HttpError(400, "code_required", "Enter the approval code from your partner.");
    if (r.attempts >= MAX_ATTEMPTS) throw new HttpError(429, "too_many_attempts", "Too many attempts. Make a new request.");
    const expected = await hmacHex(requireEnv("UNLOCK_CODE_PEPPER"), `protect:${r.id}:${digits}`);
    if (!timingSafeEqual(expected, r.code_hash ?? "")) {
      const attempts = r.attempts + 1;
      await db.from("protection_change_requests").update({ attempts }).eq("id", r.id);
      throw new HttpError(401, "incorrect_code", `Incorrect code. ${Math.max(0, MAX_ATTEMPTS - attempts)} attempts left.`);
    }
    approved = true;
    await db.from("protection_change_requests").update({ status: "approved", approved_at: new Date().toISOString() }).eq("id", r.id);
    await logEvent(user.id, "approved", r.summary);
  }

  if (new Date(r.effective_at).getTime() > Date.now()) {
    return json({ status: "approved_waiting", effective_at: r.effective_at });
  }

  // Claim + apply exactly once.
  const { data: claimed } = await db.from("protection_change_requests")
    .update({ status: "applied", applied_at: new Date().toISOString() })
    .eq("id", r.id).in("status", ["pending", "approved"]).select("id");
  if (!claimed?.length) return json({ status: "applied" });

  const updated = await applyChange(user.id, r.change as ProtectionChange);
  await logEvent(user.id, "applied", r.summary);
  await notifyPartners(user.id, "{name}'s content protection was changed", String(r.summary).split(" · "), { tone: "warning" });

  const { pin_hash: _h, ...settings } = updated;
  return json({ status: "applied", settings });
});
