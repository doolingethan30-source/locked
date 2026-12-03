// App Review support. When REVIEW_ACCOUNT_EMAIL and REVIEW_CODE are set, every
// unlock/approval code for that one account is REVIEW_CODE, so Apple's reviewer
// can test the partner flow without access to the partner's inbox. All other
// accounts get random codes as usual. Remove the secrets after approval.

import { admin } from "./auth.ts";
import { generateNumericCode } from "./crypto.ts";

function reviewSettings(): { email: string; code: string } | null {
  const email = Deno.env.get("REVIEW_ACCOUNT_EMAIL")?.trim().toLowerCase();
  const code = Deno.env.get("REVIEW_CODE")?.trim();
  return email && code && /^\d{6}$/.test(code) ? { email, code } : null;
}

/** True only for the App Review demo account. */
export async function isReviewAccount(userId: string): Promise<boolean> {
  const r = reviewSettings();
  if (!r) return false;
  try {
    const { data } = await admin().auth.admin.getUserById(userId);
    return data.user?.email?.toLowerCase() === r.email;
  } catch (e) {
    console.error("Review account lookup failed", e);
    return false;
  }
}

export async function codeFor(userId: string): Promise<string> {
  const r = reviewSettings();
  if (r && await isReviewAccount(userId)) return r.code;
  return generateNumericCode(6);
}
