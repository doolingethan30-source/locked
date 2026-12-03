// Protection settings PIN.
//  set_self    {pin}           — first-time PIN the user knows
//  set_partner {current_pin?}  — server generates a PIN and emails it to partners only
//                                (strengthening: the user no longer knows it)
//  verify      {pin}           — 5 attempts, then a 15-minute lock; failures are logged
// Resetting a PIN is a weakening change → protection-update with {pin_reset: true}.

import { HttpError, json, readJson, requireEnv, serve } from "../_shared/http.ts";
import { admin, requireUser } from "../_shared/auth.ts";
import { formatCode, generateNumericCode, hmacHex, timingSafeEqual } from "../_shared/crypto.ts";
import { notifiablePartners } from "../_shared/partners.ts";
import { loadSettings, logEvent, notifyPartners } from "../_shared/protection.ts";
import { ensurePremium } from "../_shared/premium.ts";

interface Body {
  action: "set_self" | "set_partner" | "verify";
  pin?: string;
  current_pin?: string;
  signed_transaction?: string;
}

const MAX_ATTEMPTS = 5;
const LOCK_MINUTES = 15;

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const user = await requireUser(req);
  const body = await readJson<Body>(req);
  await ensurePremium(user.id, body.signed_transaction, "Adult Content Protection");
  const db = admin();
  const s = await loadSettings(user.id);
  const pepper = requireEnv("UNLOCK_CODE_PEPPER");
  const hash = (pin: string) => hmacHex(pepper, `pin:${user.id}:${pin}`);
  const digits = (v?: string) => String(v ?? "").replace(/\D/g, "");

  const checkPin = async (pin: string) => {
    const row = await db.from("protection_settings").select("pin_attempts, pin_locked_until").eq("user_id", user.id).single();
    const lockedUntil = row.data?.pin_locked_until ? new Date(row.data.pin_locked_until).getTime() : 0;
    if (lockedUntil > Date.now()) {
      throw new HttpError(429, "pin_locked", `Too many attempts. Try again in ${Math.ceil((lockedUntil - Date.now()) / 60000)} min.`);
    }
    if (!s.pin_hash || !timingSafeEqual(await hash(pin), s.pin_hash)) {
      const attempts = (row.data?.pin_attempts ?? 0) + 1;
      const lock = attempts >= MAX_ATTEMPTS;
      await db.from("protection_settings").update({
        pin_attempts: lock ? 0 : attempts,
        pin_locked_until: lock ? new Date(Date.now() + LOCK_MINUTES * 60000).toISOString() : null,
      }).eq("user_id", user.id);
      await logEvent(user.id, "pin_failed", lock ? "Locked for 15 minutes" : `${attempts} failed attempt(s)`);
      if (lock) await notifyPartners(user.id, "Repeated wrong PIN attempts on {name}'s protection settings",
        ["5 incorrect PIN attempts — settings are locked for 15 minutes."], { tone: "warning" });
      throw new HttpError(401, "incorrect_pin", lock ? "Too many attempts. Locked for 15 minutes." : `Incorrect PIN. ${MAX_ATTEMPTS - attempts} attempts left.`);
    }
    await db.from("protection_settings").update({ pin_attempts: 0, pin_locked_until: null }).eq("user_id", user.id);
  };

  switch (body.action) {
    case "verify": {
      if (!s.pin_hash) return json({ ok: true, pin_set: false });
      await checkPin(digits(body.pin));
      return json({ ok: true });
    }
    case "set_self": {
      if (s.pin_hash) throw new HttpError(409, "pin_exists", "A PIN is already set. Resetting it needs partner approval.");
      const pin = digits(body.pin);
      if (pin.length !== 6) throw new HttpError(400, "invalid_pin", "PIN must be 6 digits.");
      await db.from("protection_settings").update({ pin_hash: await hash(pin), pin_holder: "user" }).eq("user_id", user.id);
      await logEvent(user.id, "pin_set", "PIN set by you");
      await notifyPartners(user.id, "{name} added a PIN to their protection settings", ["Settings now require a 6-digit PIN."]);
      return json({ ok: true, pin_holder: "user" });
    }
    case "set_partner": {
      if (s.pin_hash) await checkPin(digits(body.current_pin));
      const partners = await notifiablePartners(user.id, true);
      if (!partners.length) throw new HttpError(409, "no_partner", "Add an accountability partner first.");
      const pin = generateNumericCode(6);
      await db.from("protection_settings").update({ pin_hash: await hash(pin), pin_holder: "partner", pin_attempts: 0 }).eq("user_id", user.id);
      await logEvent(user.id, "pin_set", "PIN held by partner");
      const delivered = await notifyPartners(user.id, "You now hold {name}'s protection PIN", [
        `PIN: ${formatCode(pin)}`,
        "Keep it private. They'll need you to open their protection settings.",
      ]);
      if (delivered === 0) throw new HttpError(502, "email_failed", "Couldn't reach your partner.");
      return json({ ok: true, pin_holder: "partner" });
    }
    default:
      throw new HttpError(400, "invalid_action");
  }
});
