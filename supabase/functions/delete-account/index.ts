// In-app account deletion (App Store Guideline 5.1.1(v)). Always allowed.
// Partners are told straight away (accountability), any Sign in with Apple
// token is revoked, then the user and all their data are deleted (cascade).

import { HttpError, json, serve } from "../_shared/http.ts";
import { admin, displayNameFor, isPremium, requireUser } from "../_shared/auth.ts";
import { notifiablePartners } from "../_shared/partners.ts";
import { sendEmail, settingsNoticeEmail } from "../_shared/email.ts";
import { revokeRefreshToken } from "../_shared/siwa.ts";

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const user = await requireUser(req);
  const db = admin();

  // 1. Tell partners (best effort; never blocks deletion).
  try {
    const partners = await notifiablePartners(user.id, await isPremium(user.id));
    const userName = await displayNameFor(user.id);
    await Promise.allSettled(partners.map((p) =>
      sendEmail({
        to: p.email,
        ...settingsNoticeEmail({
          partnerName: p.name, userName,
          headline: `${userName} deleted their LOCKED account`,
          lines: [
            "Their LOCKED account and history were deleted, so limits and Content Protection are no longer enforced.",
            "You won't receive further emails about them from LOCKED.",
          ],
        }),
      })
    ));
  } catch (e) {
    console.error("Partner deletion notice failed", e);
  }

  // 2. Revoke Sign in with Apple (best effort).
  try {
    const { data } = await db.from("apple_tokens").select("refresh_token").eq("user_id", user.id).maybeSingle();
    if (data?.refresh_token) await revokeRefreshToken(data.refresh_token as string);
  } catch (e) {
    console.error("Apple revoke failed", e);
  }

  // 3. Delete the user; everything else cascades.
  const { error } = await db.auth.admin.deleteUser(user.id);
  if (error) throw error;
  return json({ deleted: true });
});
