// Verifies a partner-issued one-time code and ends the lockout server-side.
// Five attempts per code; codes expire at the lockout's auto-unlock time.

import { HttpError, json, readJson, requireEnv, serve, UUID_RE } from "../_shared/http.ts";
import { admin, requireDevice } from "../_shared/auth.ts";
import { hmacHex, timingSafeEqual } from "../_shared/crypto.ts";

interface Body {
  lockout_id: string;
  code: string;
}

const MAX_ATTEMPTS = 5;

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const device = await requireDevice(req);
  const body = await readJson<Body>(req);

  if (!UUID_RE.test(body.lockout_id ?? "")) throw new HttpError(400, "invalid_lockout_id");
  const code = String(body.code ?? "").replace(/\D/g, "");
  if (code.length !== 6) throw new HttpError(400, "invalid_code", "Codes are 6 digits.");

  const db = admin();
  const { data: lockout, error } = await db.from("lockouts")
    .select("id, user_id, ended_at, end_reason")
    .eq("id", body.lockout_id).maybeSingle();
  if (error) throw error;
  if (!lockout || lockout.user_id !== device.userId) throw new HttpError(404, "lockout_not_found");
  if (lockout.ended_at) return json({ unlocked: true, end_reason: lockout.end_reason });

  const { data: row, error: codeErr } = await db.from("unlock_codes")
    .select("id, code_hash, attempts, expires_at, used_at")
    .eq("lockout_id", lockout.id)
    .is("used_at", null)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (codeErr) throw codeErr;
  if (!row) throw new HttpError(404, "no_active_code", "No unlock code has been issued for this lockout.");
  if (new Date(row.expires_at).getTime() <= Date.now()) throw new HttpError(410, "code_expired", "This code has expired.");
  if (row.attempts >= MAX_ATTEMPTS) {
    throw new HttpError(429, "too_many_attempts", "Too many attempts. Ask your partner to resend a code.");
  }

  const expected = await hmacHex(requireEnv("UNLOCK_CODE_PEPPER"), `${lockout.id}:${code}`);
  if (!timingSafeEqual(expected, row.code_hash)) {
    const attempts = row.attempts + 1;
    await db.from("unlock_codes").update({ attempts }).eq("id", row.id);
    throw new HttpError(401, "incorrect_code", `Incorrect code. ${Math.max(0, MAX_ATTEMPTS - attempts)} attempts left.`);
  }

  // Single use: only succeeds if still unused (guards against races).
  const { data: claimed, error: claimErr } = await db.from("unlock_codes")
    .update({ used_at: new Date().toISOString() })
    .eq("id", row.id).is("used_at", null)
    .select("id");
  if (claimErr) throw claimErr;
  if (!claimed || claimed.length === 0) throw new HttpError(409, "code_already_used");

  const { error: endErr } = await db.from("lockouts")
    .update({ ended_at: new Date().toISOString(), end_reason: "code" })
    .eq("id", lockout.id).is("ended_at", null);
  if (endErr) throw endErr;

  return json({ unlocked: true, end_reason: "code" });
});
