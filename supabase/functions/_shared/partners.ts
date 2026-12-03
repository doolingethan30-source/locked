import { admin } from "./auth.ts";

export interface PartnerRow {
  id: string;
  name: string;
  email: string;
  status: "pending" | "active" | "declined";
  created_at: string;
}

/** Partners eligible to receive emails. Free accounts notify their first partner only. */
export async function notifiablePartners(userId: string, premium: boolean): Promise<PartnerRow[]> {
  const { data, error } = await admin()
    .from("partners")
    .select("id, name, email, status, created_at")
    .eq("user_id", userId)
    .in("status", ["pending", "active"])
    .order("created_at", { ascending: true });
  if (error) throw error;
  const rows = (data ?? []) as PartnerRow[];
  return premium ? rows : rows.slice(0, 1);
}

/** Returns (creating if needed) the opaque invite token for a partner. */
export async function inviteTokenFor(partnerId: string): Promise<string> {
  const db = admin();
  const { data: existing } = await db.from("partner_invites").select("token").eq("partner_id", partnerId).maybeSingle();
  if (existing?.token) return existing.token as string;
  const { data, error } = await db.from("partner_invites").insert({ partner_id: partnerId }).select("token").single();
  if (error) throw error;
  return data.token as string;
}

/**
 * Accept/decline links. Links point to a static confirmation page (web/partner.html)
 * so that email security scanners pre-fetching links can't change anything — the
 * page only calls the API after a human taps the button.
 */
export function partnerLinks(token: string): { accept: string; decline: string } {
  const page = Deno.env.get("PARTNER_PAGE_URL");
  const fn = `${Deno.env.get("SUPABASE_URL")}/functions/v1/partner-respond`;
  const base = page ?? fn;
  const sep = base.includes("?") ? "&" : "?";
  return {
    accept: `${base}${sep}token=${token}&action=accept`,
    decline: `${base}${sep}token=${token}&action=decline`,
  };
}

export function formatClock(iso: string, timeZone: string): string {
  const d = new Date(iso);
  let tz = timeZone;
  try {
    new Intl.DateTimeFormat("en-GB", { timeZone: tz });
  } catch {
    tz = "UTC";
  }
  const time = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", timeZone: tz }).format(d);
  const offset = new Intl.DateTimeFormat("en-GB", { timeZone: tz, timeZoneName: "shortOffset" })
    .formatToParts(d).find((p) => p.type === "timeZoneName")?.value ?? "UTC";
  return `${time} (${offset})`;
}
