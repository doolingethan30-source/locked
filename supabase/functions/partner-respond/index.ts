// Public endpoint (verify_jwt = false). A partner accepts or declines.
// POST {token, action} from web/partner.html (preferred), or GET as a fallback
// when no PARTNER_PAGE_URL is configured.

import { HttpError, json, serve, text, UUID_RE } from "../_shared/http.ts";
import { admin } from "../_shared/auth.ts";

async function respond(token: string, action: string): Promise<{ status: string; name: string }> {
  if (!UUID_RE.test(token)) throw new HttpError(400, "invalid_token");
  if (action !== "accept" && action !== "decline") throw new HttpError(400, "invalid_action");

  const db = admin();
  const { data: invite } = await db.from("partner_invites").select("partner_id").eq("token", token).maybeSingle();
  if (!invite) throw new HttpError(404, "invite_not_found", "This link is no longer valid.");

  const status = action === "accept" ? "active" : "declined";
  const { data: partner, error } = await db.from("partners")
    .update({ status, responded_at: new Date().toISOString() })
    .eq("id", invite.partner_id)
    .select("user_id")
    .single();
  if (error) throw error;

  const { data: profile } = await db.from("profiles").select("display_name").eq("id", partner.user_id).maybeSingle();
  return { status, name: (profile?.display_name as string | null) ?? "your friend" };
}

serve(async (req) => {
  if (req.method === "POST") {
    const body = await req.json().catch(() => ({})) as { token?: string; action?: string };
    const r = await respond(String(body.token ?? ""), String(body.action ?? ""));
    return json(r);
  }
  if (req.method === "GET") {
    const url = new URL(req.url);
    const action = url.searchParams.get("action") ?? "";
    // Without a confirmation page, only "accept" is honoured via GET so that
    // link-scanning bots can't silently decline on the partner's behalf.
    if (action !== "accept") {
      return text("Please open this link from the LOCKED confirmation page to decline.", 400);
    }
    const r = await respond(url.searchParams.get("token") ?? "", action);
    return text(`You're now ${r.name}'s accountability partner on LOCKED. You can close this page.`);
  }
  throw new HttpError(405, "method_not_allowed");
});
