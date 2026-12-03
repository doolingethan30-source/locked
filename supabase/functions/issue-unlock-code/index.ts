// Called by the DeviceActivityMonitor extension (or the app as a fallback) the
// moment a lockout starts. Records the lockout, generates a one-time code,
// stores only its HMAC, and emails it to the user's accountability partner(s).
//
// Idempotent on lockout_id: retries return the existing state without
// sending duplicate emails unless `resend` is true.

import { HttpError, json, readJson, requireEnv, serve, UUID_RE } from "../_shared/http.ts";
import { admin, displayNameFor, isPremium, requireDevice } from "../_shared/auth.ts";
import { formatCode, hmacHex } from "../_shared/crypto.ts";
import { sendEmail, unlockCodeEmail } from "../_shared/email.ts";
import { formatClock, inviteTokenFor, notifiablePartners, partnerLinks } from "../_shared/partners.ts";
import { codeFor } from "../_shared/review.ts";

interface Body {
  lockout_id: string;
  started_at: string;
  auto_unlock_at: string;
  stage?: number;
  resend?: boolean;
}

const MAX_CODES_PER_DAY = 16;
const MAX_LOCKOUT_MS = 61 * 60 * 1000;

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const device = await requireDevice(req);
  const body = await readJson<Body>(req);

  if (!UUID_RE.test(body.lockout_id ?? "")) throw new HttpError(400, "invalid_lockout_id");
  const startedAt = new Date(body.started_at);
  const autoUnlockAt = new Date(body.auto_unlock_at);
  const now = Date.now();
  if (isNaN(startedAt.getTime()) || isNaN(autoUnlockAt.getTime())) throw new HttpError(400, "invalid_dates");
  if (autoUnlockAt <= startedAt || autoUnlockAt.getTime() - startedAt.getTime() > MAX_LOCKOUT_MS) {
    throw new HttpError(400, "invalid_window", "Lockouts last at most 60 minutes.");
  }
  if (startedAt.getTime() > now + 5 * 60_000) throw new HttpError(400, "invalid_dates", "Start is in the future.");
  const stage = Math.max(0, Math.min(64, Math.floor(body.stage ?? 0)));

  const db = admin();

  // Upsert the lockout (ignore if it already exists).
  const { error: insertErr } = await db.from("lockouts").upsert({
    id: body.lockout_id,
    user_id: device.userId,
    device_id: device.deviceId,
    stage,
    started_at: startedAt.toISOString(),
    auto_unlock_at: autoUnlockAt.toISOString(),
  }, { onConflict: "id", ignoreDuplicates: true });
  if (insertErr) throw insertErr;

  const { data: lockout, error: lockErr } = await db
    .from("lockouts")
    .select("id, user_id, ended_at, end_reason, auto_unlock_at, code_sent_at, partners_notified")
    .eq("id", body.lockout_id)
    .single();
  if (lockErr) throw lockErr;
  if (lockout.user_id !== device.userId) throw new HttpError(409, "lockout_conflict");

  if (lockout.ended_at) {
    return json({ lockout_id: lockout.id, status: "ended", end_reason: lockout.end_reason });
  }
  if (new Date(lockout.auto_unlock_at).getTime() <= now) {
    return json({ lockout_id: lockout.id, status: "expired" });
  }
  if (lockout.code_sent_at && !body.resend) {
    return json({
      lockout_id: lockout.id, status: "code_sent",
      code_sent_at: lockout.code_sent_at, partners_notified: lockout.partners_notified,
    });
  }

  // Throttle (protects partners' inboxes and Resend quota).
  const dayAgo = new Date(now - 24 * 3600_000).toISOString();
  const { count } = await db.from("unlock_codes").select("id", { count: "exact", head: true })
    .eq("user_id", device.userId).gte("created_at", dayAgo);
  if ((count ?? 0) >= MAX_CODES_PER_DAY) throw new HttpError(429, "rate_limited", "Too many codes today.");
  if (body.resend && lockout.code_sent_at && now - new Date(lockout.code_sent_at).getTime() < 2 * 60_000) {
    throw new HttpError(429, "resend_too_soon", "Please wait two minutes before resending.");
  }

  const premium = await isPremium(device.userId);
  const partners = await notifiablePartners(device.userId, premium);
  if (partners.length === 0) {
    return json({ lockout_id: lockout.id, status: "no_partner" });
  }

  // Invalidate any outstanding code for this lockout, then mint a new one.
  await db.from("unlock_codes").update({ expires_at: new Date().toISOString() })
    .eq("lockout_id", lockout.id).is("used_at", null);

  const code = await codeFor(device.userId);
  const codeHash = await hmacHex(requireEnv("UNLOCK_CODE_PEPPER"), `${lockout.id}:${code}`);
  const { error: codeErr } = await db.from("unlock_codes").insert({
    lockout_id: lockout.id,
    user_id: device.userId,
    code_hash: codeHash,
    expires_at: lockout.auto_unlock_at,
  });
  if (codeErr) throw codeErr;

  const [{ data: profile }, userName] = await Promise.all([
    db.from("profiles").select("timezone").eq("id", device.userId).single(),
    displayNameFor(device.userId),
  ]);
  const clock = formatClock(lockout.auto_unlock_at, (profile?.timezone as string) ?? "UTC");

  const results = await Promise.allSettled(partners.map(async (p) => {
    const token = await inviteTokenFor(p.id);
    const mail = unlockCodeEmail({
      partnerName: p.name,
      userName,
      code: formatCode(code),
      autoUnlockTime: clock,
      manageUrl: partnerLinks(token).decline,
    });
    await sendEmail({ to: p.email, ...mail });
  }));
  const delivered = results.filter((r) => r.status === "fulfilled").length;
  results.forEach((r) => { if (r.status === "rejected") console.error("Email failed", r.reason); });

  if (delivered === 0) throw new HttpError(502, "email_failed", "Couldn't reach your partner. Try again.");

  const sentAt = new Date().toISOString();
  await db.from("lockouts").update({ code_sent_at: sentAt, partners_notified: delivered }).eq("id", lockout.id);

  return json({ lockout_id: lockout.id, status: "code_sent", code_sent_at: sentAt, partners_notified: delivered });
});
