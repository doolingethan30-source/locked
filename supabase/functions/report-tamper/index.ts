// Alerts partners when Screen Time authorisation is revoked for LOCKED.

import { HttpError, json, readJson, serve } from "../_shared/http.ts";
import { admin, displayNameFor, isPremium, requireDevice } from "../_shared/auth.ts";
import { sendEmail, tamperEmail } from "../_shared/email.ts";
import { notifiablePartners } from "../_shared/partners.ts";

interface Body {
  kind: "authorization_revoked" | "monitoring_stopped" | "dns_disabled" | "filter_disabled";
}

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const device = await requireDevice(req);
  const { kind } = await readJson<Body>(req);
  if (!["authorization_revoked", "monitoring_stopped", "dns_disabled", "filter_disabled"].includes(kind)) throw new HttpError(400, "invalid_kind");

  const db = admin();
  const since = new Date(Date.now() - 12 * 3600_000).toISOString();
  const { count } = await db.from("tamper_events").select("id", { count: "exact", head: true })
    .eq("user_id", device.userId).eq("kind", kind).gte("created_at", since);
  await db.from("tamper_events").insert({ user_id: device.userId, kind });
  if (kind !== "monitoring_stopped") {
    await db.from("protection_events").insert({ user_id: device.userId, kind });
  }
  if ((count ?? 0) > 0) return json({ notified: 0, throttled: true });

  const partners = await notifiablePartners(device.userId, await isPremium(device.userId));
  const userName = await displayNameFor(device.userId);
  const results = await Promise.allSettled(partners.map((p) =>
    sendEmail({ to: p.email, ...tamperEmail({ partnerName: p.name, userName, kind }) })
  ));
  return json({ notified: results.filter((r) => r.status === "fulfilled").length });
});
