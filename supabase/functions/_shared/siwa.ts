// Sign in with Apple REST API: exchange an authorization code for a refresh
// token, and revoke it on account deletion. Needs APPLE_TEAM_ID,
// APPLE_SIWA_KEY_ID and APPLE_SIWA_PRIVATE_KEY (the .p8 contents). Without them
// these helpers do nothing, so the rest of the app keeps working.

import { importPKCS8, SignJWT } from "npm:jose@5";

function config() {
  const teamId = Deno.env.get("APPLE_TEAM_ID");
  const keyId = Deno.env.get("APPLE_SIWA_KEY_ID");
  const privateKey = Deno.env.get("APPLE_SIWA_PRIVATE_KEY");
  const clientId = Deno.env.get("APPLE_BUNDLE_ID");
  if (!teamId || !keyId || !privateKey || !clientId) return null;
  return { teamId, keyId, privateKey: privateKey.replace(/\\n/g, "\n"), clientId };
}

export function siwaConfigured(): boolean {
  return config() !== null;
}

async function clientSecret(c: NonNullable<ReturnType<typeof config>>): Promise<string> {
  const key = await importPKCS8(c.privateKey, "ES256");
  return await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: c.keyId })
    .setIssuer(c.teamId)
    .setSubject(c.clientId)
    .setAudience("https://appleid.apple.com")
    .setIssuedAt()
    .setExpirationTime("10m")
    .sign(key);
}

/** Returns Apple's refresh token for a fresh authorization code, or null. */
export async function exchangeAuthorizationCode(code: string): Promise<string | null> {
  const c = config();
  if (!c) return null;
  const res = await fetch("https://appleid.apple.com/auth/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: c.clientId, client_secret: await clientSecret(c), code, grant_type: "authorization_code",
    }),
  });
  if (!res.ok) {
    console.error("Apple token exchange failed", res.status, await res.text());
    return null;
  }
  const body = await res.json() as { refresh_token?: string };
  return body.refresh_token ?? null;
}

/** Revokes a Sign in with Apple refresh token. Returns true on success. */
export async function revokeRefreshToken(token: string): Promise<boolean> {
  const c = config();
  if (!c) return false;
  const res = await fetch("https://appleid.apple.com/auth/revoke", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: c.clientId, client_secret: await clientSecret(c), token, token_type_hint: "refresh_token",
    }),
  });
  if (!res.ok) console.error("Apple token revoke failed", res.status, await res.text());
  return res.ok;
}
