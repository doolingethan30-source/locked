// Called right after Sign in with Apple with the one-time authorization code.
// Stores Apple's refresh token so it can be revoked if the account is deleted.

import { HttpError, json, readJson, serve } from "../_shared/http.ts";
import { admin, requireUser } from "../_shared/auth.ts";
import { exchangeAuthorizationCode, siwaConfigured } from "../_shared/siwa.ts";

interface Body {
  authorization_code?: string;
}

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const user = await requireUser(req);
  const { authorization_code } = await readJson<Body>(req);
  if (!authorization_code || authorization_code.length > 2000) throw new HttpError(400, "invalid_code");
  if (!siwaConfigured()) return json({ stored: false });
  const token = await exchangeAuthorizationCode(authorization_code);
  if (!token) return json({ stored: false });
  const { error } = await admin().from("apple_tokens").upsert({ user_id: user.id, refresh_token: token });
  if (error) throw error;
  return json({ stored: true });
});
