// Partner oversight for core LOCKED settings.
//  • action "notify":  tightening changes. Partners are emailed what changed.
//  • action "request": loosening changes. Partners get a one-time approval code;
//                      the app applies the change only after the code is entered.
//                      Returns status "no_partner" when there's nobody to ask.
//  • action "approve": verifies the code (5 attempts) and closes the request.
//  • action "cancel":  withdraws the open request.
// The settings themselves live on the device (Screen Time tokens can't leave it),
// so the server's job is the approval code and the partner emails.

import { HttpError, json, readJson, requireEnv, serve, UUID_RE } from "../_shared/http.ts";
import { admin, displayNameFor, isPremium, requireUser } from "../_shared/auth.ts";
import { formatCode, hmacHex, timingSafeEqual } from "../_shared/crypto.ts";
import { notifiablePartners } from "../_shared/partners.ts";
import { sendEmail, settingsNoticeEmail } from "../_shared/email.ts";
import { codeFor } from "../_shared/review.ts";

interface Body {
  action: "notify" | "request" | "approve" | "cancel";
  kind?: string;
  lines?: unknown;
  request_id?: string;
  code?: string;
}

const KINDS = new Set(["limit", "apps", "essentials", "relock", "schedule", "focus", "partner", "strict", "domains", "other"]);
const MAX_ATTEMPTS = 5;
const EXPIRY_HOURS = 48;

function cleanLines(raw: unknown): string[] {
  if (!Array.isArray(raw)) throw new HttpError(400, "invalid_lines");
  const out = raw.map((l) => String(l).trim().slice(0, 160)).filter(Boolean).slice(0, 8);
  if (!out.length) throw new HttpError(400, "invalid_lines");
  return out;
}

async function emailPartners(userId: string, headline: string, lines: string[], code?: string): Promise<number> {
  const partners = await notifiablePartners(userId, await isPremium(userId));
  if (!partners.length) return 0;
  const userName = await displayNameFor(userId);
  const results = await Promise.allSettled(partners.map((p) =>
    sendEmail({
      to: p.email,
      ...settingsNoticeEmail({
        partnerName: p.name, userName, headline: headline.replace("{name}", userName), lines,
        code: code ? formatCode(code) : undefined, expiresText: code ? `in ${EXPIRY_HOURS} hours` : undefined,
      }),
    })
  ));
  results.forEach((r) => { if (r.status === "rejected") console.error("Settings email failed", r.reason); });
  return results.filter((r) => r.status === "fulfilled").length;
}

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const user = await requireUser(req);
  const body = await readJson<Body>(req);
  const db = admin();

  switch (body.action) {
    case "notify": {
      const lines = cleanLines(body.lines);
      const sent = await emailPartners(user.id, "{name} changed their LOCKED settings", lines);
      return json({ status: "notified", sent });
    }

    case "request": {
      const kind = KINDS.has(String(body.kind)) ? String(body.kind) : "other";
      const lines = cleanLines(body.lines);
      const partners = await notifiablePartners(user.id, await isPremium(user.id));
      if (!partners.length) return json({ status: "no_partner" });

      await db.from("guard_requests").update({ status: "superseded" }).eq("user_id", user.id).eq("status", "pending");
      const id = crypto.randomUUID();
      const code = await codeFor(user.id);
      const codeHash = await hmacHex(requireEnv("UNLOCK_CODE_PEPPER"), `guard:${id}:${code}`);
      const { error } = await db.from("guard_requests").insert({
        id, user_id: user.id, kind, summary: lines.join(" · ").slice(0, 600), code_hash: codeHash,
        expires_at: new Date(Date.now() + EXPIRY_HOURS * 3600_000).toISOString(),
      });
      if (error) throw error;
      const delivered = await emailPartners(user.id, "{name} wants to loosen their LOCKED settings", lines, code);
      if (delivered === 0) {
        await db.from("guard_requests").update({ status: "cancelled" }).eq("id", id);
        throw new HttpError(502, "email_failed", "Couldn't reach your partner. Try again.");
      }
      return json({ status: "pending", request_id: id });
    }

    case "approve": {
      if (!UUID_RE.test(body.request_id ?? "")) throw new HttpError(400, "invalid_request_id");
      const { data: r, error } = await db.from("guard_requests").select("*").eq("id", body.request_id!).maybeSingle();
      if (error) throw error;
      if (!r || r.user_id !== user.id) throw new HttpError(404, "request_not_found");
      if (r.status === "applied") return json({ status: "approved" });
      if (r.status !== "pending") throw new HttpError(409, "request_closed", "This request is no longer active.");
      if (new Date(r.expires_at).getTime() < Date.now()) {
        await db.from("guard_requests").update({ status: "expired" }).eq("id", r.id);
        throw new HttpError(410, "request_expired", "This request expired. Make the change again to send a new one.");
      }
      if (r.attempts >= MAX_ATTEMPTS) throw new HttpError(429, "too_many_attempts", "Too many attempts. Make the change again to send a new request.");
      const digits = String(body.code ?? "").replace(/\D/g, "");
      if (digits.length !== 6) throw new HttpError(400, "code_required", "Enter the 6-digit code from your partner.");
      const expected = await hmacHex(requireEnv("UNLOCK_CODE_PEPPER"), `guard:${r.id}:${digits}`);
      if (!timingSafeEqual(expected, r.code_hash)) {
        const attempts = r.attempts + 1;
        await db.from("guard_requests").update({ attempts }).eq("id", r.id);
        throw new HttpError(401, "incorrect_code", `Incorrect code. ${Math.max(0, MAX_ATTEMPTS - attempts)} attempts left.`);
      }
      const { data: claimed } = await db.from("guard_requests")
        .update({ status: "applied", applied_at: new Date().toISOString() })
        .eq("id", r.id).eq("status", "pending").select("id");
      if (claimed?.length) {
        await emailPartners(user.id, "{name} used your approval code", String(r.summary).split(" · "));
      }
      return json({ status: "approved" });
    }

    case "cancel": {
      await db.from("guard_requests").update({ status: "cancelled" }).eq("user_id", user.id).eq("status", "pending");
      return json({ status: "cancelled" });
    }

    default:
      throw new HttpError(400, "invalid_action");
  }
});
