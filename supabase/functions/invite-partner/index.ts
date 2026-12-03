// Sends (or re-sends) the accountability-partner invitation email.

import { HttpError, json, readJson, serve, UUID_RE } from "../_shared/http.ts";
import { admin, displayNameFor, requireUser } from "../_shared/auth.ts";
import { partnerInviteEmail, sendEmail } from "../_shared/email.ts";
import { inviteTokenFor, partnerLinks } from "../_shared/partners.ts";

interface Body {
  partner_id: string;
}

serve(async (req) => {
  if (req.method !== "POST") throw new HttpError(405, "method_not_allowed");
  const user = await requireUser(req);
  const { partner_id } = await readJson<Body>(req);
  if (!UUID_RE.test(partner_id ?? "")) throw new HttpError(400, "invalid_partner_id");

  const db = admin();
  const { data: partner, error } = await db.from("partners")
    .select("id, user_id, name, email, status, invited_at")
    .eq("id", partner_id).maybeSingle();
  if (error) throw error;
  if (!partner || partner.user_id !== user.id) throw new HttpError(404, "partner_not_found");
  if (partner.status === "declined") throw new HttpError(409, "partner_declined", `${partner.name} declined the invitation.`);
  if (partner.invited_at && Date.now() - new Date(partner.invited_at).getTime() < 10 * 60_000) {
    throw new HttpError(429, "invite_too_soon", "Invitation already sent. Try again in a few minutes.");
  }

  const token = await inviteTokenFor(partner.id);
  const links = partnerLinks(token);
  const mail = partnerInviteEmail({
    partnerName: partner.name,
    userName: await displayNameFor(user.id),
    acceptUrl: links.accept,
    declineUrl: links.decline,
  });
  await sendEmail({ to: partner.email, ...mail });
  await db.from("partners").update({ invited_at: new Date().toISOString() }).eq("id", partner.id);

  return json({ sent: true });
});
