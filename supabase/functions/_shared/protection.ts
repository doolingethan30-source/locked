// Adult Content Protection: change validation, weakening classification,
// application and partner notifications.

import { admin, displayNameFor, isPremium } from "./auth.ts";
import { HttpError } from "./http.ts";
import { protectionNoticeEmail, sendEmail } from "./email.ts";
import { notifiablePartners } from "./partners.ts";

export interface ProtectionRow {
  user_id: string;
  enabled: boolean;
  strict: boolean;
  safe_search: boolean;
  app_rating_max: number;
  block_app_installs: boolean;
  extra_blocked_domains: string[];
  allowed_domains: string[];
  allowlist_only: boolean;
  high_risk_count: number;
  pin_hash: string | null;
  pin_holder: "user" | "partner" | null;
}

/** Fields a client may ask to change. */
export interface ProtectionChange {
  enabled?: boolean;
  strict?: boolean;
  safe_search?: boolean;
  app_rating_max?: number;
  block_app_installs?: boolean;
  extra_blocked_domains?: string[];
  allowed_domains?: string[];
  /** Approved-websites-only mode. */
  allowlist_only?: boolean;
  high_risk_count?: number;
  /** Number of previously shielded high-risk apps the change removes (device-local tokens). */
  high_risk_removed?: number;
  /** Clears the settings PIN (only via an approved request). */
  pin_reset?: boolean;
}

const RATINGS = new Set([100, 200, 300, 600, 1000]);
const DOMAIN_RE = /^(?=.{4,253}$)([a-z0-9-]+\.)+[a-z]{2,}$/;

function cleanDomains(list: unknown, max: number, field: string): string[] {
  if (!Array.isArray(list)) throw new HttpError(400, "invalid_change", `${field} must be a list.`);
  const out = [...new Set(list.map((d) => String(d).trim().toLowerCase()
    .replace(/^https?:\/\//, "").replace(/^www\./, "").split("/")[0]))];
  if (out.some((d) => !DOMAIN_RE.test(d))) throw new HttpError(400, "invalid_domain", `Invalid domain in ${field}.`);
  if (out.length > max) throw new HttpError(400, "too_many_domains", `${field} allows at most ${max} domains.`);
  return out;
}

export function validateChange(raw: unknown): ProtectionChange {
  if (!raw || typeof raw !== "object") throw new HttpError(400, "invalid_change");
  const c = raw as Record<string, unknown>;
  const out: ProtectionChange = {};
  for (const k of ["enabled", "strict", "safe_search", "block_app_installs", "allowlist_only", "pin_reset"] as const) {
    if (k in c) {
      if (typeof c[k] !== "boolean") throw new HttpError(400, "invalid_change", `${k} must be true/false.`);
      out[k] = c[k] as boolean;
    }
  }
  if ("app_rating_max" in c) {
    const v = Number(c.app_rating_max);
    if (!RATINGS.has(v)) throw new HttpError(400, "invalid_change", "Invalid app age limit.");
    out.app_rating_max = v;
  }
  if ("extra_blocked_domains" in c) out.extra_blocked_domains = cleanDomains(c.extra_blocked_domains, 300, "Blocked sites");
  if ("allowed_domains" in c) out.allowed_domains = cleanDomains(c.allowed_domains, 50, "Allowed sites");
  for (const k of ["high_risk_count", "high_risk_removed"] as const) {
    if (k in c) {
      const v = Math.floor(Number(c[k]));
      if (!Number.isFinite(v) || v < 0 || v > 200) throw new HttpError(400, "invalid_change", `Invalid ${k}.`);
      out[k] = v;
    }
  }
  if (Object.keys(out).length === 0) throw new HttpError(400, "empty_change", "Nothing to change.");
  return out;
}

/** Human-readable list of what weakens protection (empty → strengthening only). */
export function weakenings(cur: ProtectionRow, c: ProtectionChange): string[] {
  const w: string[] = [];
  if (c.enabled === false && cur.enabled) w.push("Turn off Adult Content Protection");
  if (c.strict === false && cur.strict) w.push("Turn off Strict Protection Mode");
  if (c.safe_search === false && cur.safe_search) w.push("Turn off SafeSearch & DNS filtering");
  if (c.app_rating_max !== undefined && c.app_rating_max > cur.app_rating_max) w.push(`Allow apps rated ${ratingLabel(c.app_rating_max)}`);
  if (c.block_app_installs === false && cur.block_app_installs) w.push("Allow installing new apps");
  if (c.allowlist_only === false && cur.allowlist_only) w.push("Turn off approved-websites-only mode");
  if (c.extra_blocked_domains) {
    const removed = cur.extra_blocked_domains.filter((d) => !c.extra_blocked_domains!.includes(d));
    if (removed.length) w.push(`Unblock ${removed.slice(0, 5).join(", ")}${removed.length > 5 ? ` +${removed.length - 5} more` : ""}`);
  }
  if (c.allowed_domains) {
    const added = c.allowed_domains.filter((d) => !cur.allowed_domains.includes(d));
    if (added.length) w.push(`Always allow ${added.slice(0, 5).join(", ")}${added.length > 5 ? ` +${added.length - 5} more` : ""}`);
  }
  if ((c.high_risk_removed ?? 0) > 0) w.push(`Stop blocking ${c.high_risk_removed} high-risk app${c.high_risk_removed === 1 ? "" : "s"}`);
  if (c.pin_reset && cur.pin_hash) w.push("Reset the protection settings PIN");
  return w;
}

export function describeChange(cur: ProtectionRow, c: ProtectionChange): string[] {
  const d = weakenings(cur, c);
  if (c.enabled === true && !cur.enabled) d.push("Turn on Adult Content Protection");
  if (c.strict === true && !cur.strict) d.push("Turn on Strict Protection Mode");
  if (c.safe_search === true && !cur.safe_search) d.push("Turn on SafeSearch & DNS filtering");
  if (c.app_rating_max !== undefined && c.app_rating_max < cur.app_rating_max) d.push(`Limit apps to ${ratingLabel(c.app_rating_max)}`);
  if (c.block_app_installs === true && !cur.block_app_installs) d.push("Block installing new apps");
  if (c.allowlist_only === true && !cur.allowlist_only) d.push("Turn on approved-websites-only mode");
  if (c.extra_blocked_domains) {
    const added = c.extra_blocked_domains.filter((x) => !cur.extra_blocked_domains.includes(x));
    if (added.length) d.push(`Block ${added.length} more site${added.length === 1 ? "" : "s"}`);
  }
  if (c.allowed_domains) {
    const removed = cur.allowed_domains.filter((x) => !c.allowed_domains!.includes(x));
    if (removed.length) d.push(`Remove ${removed.length} allowed site${removed.length === 1 ? "" : "s"}`);
  }
  if (c.high_risk_count !== undefined && c.high_risk_count > cur.high_risk_count && !(c.high_risk_removed ?? 0)) {
    d.push("Block more high-risk apps");
  }
  return d.length ? d : ["Update protection settings"];
}

export function ratingLabel(v: number): string {
  return ({ 100: "4+", 200: "9+", 300: "12+", 600: "17+", 1000: "any age" } as Record<number, string>)[v] ?? `${v}`;
}

export async function loadSettings(userId: string): Promise<ProtectionRow> {
  const db = admin();
  const { data, error } = await db.from("protection_settings").select("*").eq("user_id", userId).maybeSingle();
  if (error) throw error;
  if (data) return data as ProtectionRow;
  const { data: created, error: insErr } = await db.from("protection_settings").insert({ user_id: userId }).select("*").single();
  if (insErr) throw insErr;
  return created as ProtectionRow;
}

export async function requirePremium(userId: string): Promise<void> {
  if (!(await isPremium(userId))) {
    throw new HttpError(402, "premium_required", "Adult Content Protection is part of LOCKED Premium.");
  }
}

/** Applies a validated change and records it. Returns the new row. */
export async function applyChange(userId: string, c: ProtectionChange): Promise<ProtectionRow> {
  const update: Record<string, unknown> = {};
  for (const k of ["enabled", "strict", "safe_search", "app_rating_max", "block_app_installs",
    "extra_blocked_domains", "allowed_domains", "allowlist_only", "high_risk_count"] as const) {
    if (c[k] !== undefined) update[k] = c[k];
  }
  if (c.pin_reset) {
    update.pin_hash = null;
    update.pin_holder = null;
    update.pin_attempts = 0;
    update.pin_locked_until = null;
  }
  // Strict and approved-websites-only imply protection on.
  if (update.strict === true || update.allowlist_only === true) update.enabled = true;
  const { data, error } = await admin().from("protection_settings").update(update).eq("user_id", userId).select("*").single();
  if (error) throw error;
  return data as ProtectionRow;
}

export async function logEvent(userId: string, kind: string, detail?: string): Promise<void> {
  await admin().from("protection_events").insert({ user_id: userId, kind, detail: detail?.slice(0, 500) ?? null });
}

/** Emails all notifiable partners about a protection event. */
export async function notifyPartners(
  userId: string,
  headline: string,
  lines: string[],
  opts: { code?: string; expiresText?: string; tone?: "info" | "warning" } = {},
): Promise<number> {
  const partners = await notifiablePartners(userId, true); // protection is Premium → all partners
  const userName = await displayNameFor(userId);
  const results = await Promise.allSettled(partners.map((p) =>
    sendEmail({
      to: p.email,
      ...protectionNoticeEmail({
        partnerName: p.name, userName, headline: headline.replace("{name}", userName),
        lines, code: opts.code, expiresText: opts.expiresText, tone: opts.tone ?? "info",
      }),
    })
  ));
  results.forEach((r) => { if (r.status === "rejected") console.error("Protection email failed", r.reason); });
  return results.filter((r) => r.status === "fulfilled").length;
}
