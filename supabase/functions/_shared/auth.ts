import { createClient, type SupabaseClient, type User } from "npm:@supabase/supabase-js@2";
import { HttpError, requireEnv } from "./http.ts";
import { sha256Hex } from "./crypto.ts";

let _admin: SupabaseClient | null = null;

/** Service-role client. Never expose to clients. */
export function admin(): SupabaseClient {
  if (!_admin) {
    _admin = createClient(requireEnv("SUPABASE_URL"), requireEnv("SUPABASE_SERVICE_ROLE_KEY"), {
      auth: { persistSession: false, autoRefreshToken: false },
    });
  }
  return _admin;
}

/** Authenticates a request carrying a Supabase user JWT. */
export async function requireUser(req: Request): Promise<User> {
  const header = req.headers.get("Authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  if (!token) throw new HttpError(401, "unauthorized", "Missing access token.");
  const { data, error } = await admin().auth.getUser(token);
  if (error || !data.user) throw new HttpError(401, "unauthorized", "Invalid or expired session.");
  return data.user;
}

export interface DeviceIdentity {
  userId: string;
  deviceId: string;
  keyId: string;
}

/**
 * Authenticates a Screen Time extension or the app via its long-lived device key.
 * Device keys are revocable and stored only as SHA-256 hashes.
 */
export async function requireDevice(req: Request): Promise<DeviceIdentity> {
  const key = req.headers.get("x-locked-device-key") ?? "";
  if (key.length < 32) throw new HttpError(401, "unauthorized", "Missing device key.");
  const hash = await sha256Hex(key);
  const { data, error } = await admin()
    .from("device_keys")
    .select("id, user_id, device_id, revoked_at")
    .eq("key_hash", hash)
    .maybeSingle();
  if (error) throw error;
  if (!data || data.revoked_at) throw new HttpError(401, "device_revoked", "This device is signed out.");
  // Fire-and-forget usage stamp.
  admin().from("device_keys").update({ last_used_at: new Date().toISOString() }).eq("id", data.id).then(() => {});
  return { userId: data.user_id, deviceId: data.device_id, keyId: data.id };
}

export async function isPremium(userId: string): Promise<boolean> {
  const { data, error } = await admin().rpc("has_premium", { uid: userId });
  if (error) throw error;
  return data === true;
}

export async function displayNameFor(userId: string): Promise<string> {
  const { data } = await admin().from("profiles").select("display_name").eq("id", userId).maybeSingle();
  return (data?.display_name as string | null) ?? "Your friend";
}
