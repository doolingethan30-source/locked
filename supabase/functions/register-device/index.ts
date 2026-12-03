// Issues a long-lived device key after sign-in. The plaintext key is returned
// once and stored in the shared iOS keychain; the server keeps a SHA-256 hash.

import { HttpError, json, readJson, serve } from "../_shared/http.ts";
import { admin, isPremium, requireUser } from "../_shared/auth.ts";
import { loadSettings, logEvent, notifyPartners } from "../_shared/protection.ts";
import { generateSecret, sha256Hex } from "../_shared/crypto.ts";

interface Body {
  device_id: string;
  device_name?: string;
}

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const user = await requireUser(req);
  const body = await readJson<Body>(req);
  const deviceId = String(body.device_id ?? "");
  if (deviceId.length < 8 || deviceId.length > 128) throw new HttpError(400, "invalid_device_id");

  const db = admin();
  const { count: otherDevices } = await db.from("device_keys").select("id", { count: "exact", head: true })
    .eq("user_id", user.id).neq("device_id", deviceId).is("revoked_at", null);
  const { count: sameDevice } = await db.from("device_keys").select("id", { count: "exact", head: true })
    .eq("user_id", user.id).eq("device_id", deviceId);

  // Revoke previous keys for this device.
  await db.from("device_keys").update({ revoked_at: new Date().toISOString() })
    .eq("user_id", user.id).eq("device_id", deviceId).is("revoked_at", null);

  const key = generateSecret();
  const { error } = await db.from("device_keys").insert({
    user_id: user.id,
    device_id: deviceId,
    device_name: (body.device_name ?? "").slice(0, 80) || null,
    key_hash: await sha256Hex(key),
  });
  if (error) throw error;

  // Reinstalling or signing in elsewhere is a classic bypass — tell partners.
  if ((otherDevices ?? 0) + (sameDevice ?? 0) > 0 && await isPremium(user.id)) {
    const protection = await loadSettings(user.id);
    if (protection.enabled) {
      const name = (body.device_name ?? "a device").slice(0, 60);
      await logEvent(user.id, "new_device", name);
      await notifyPartners(user.id, "{name} signed in to LOCKED on a device again", [
        `Device: ${name}`,
        "This happens after reinstalling LOCKED or setting up a new phone. Protection is restored automatically once Screen Time access is granted.",
      ]);
    }
  }

  return json({ device_key: key });
});
