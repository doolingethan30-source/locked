// Transactional email via Resend (https://resend.com). All templates are
// table-based with inline styles for broad client support, and include a
// plain-text alternative.

import { requireEnv } from "./http.ts";

export interface EmailMessage {
  to: string;
  subject: string;
  html: string;
  text: string;
  idempotencyKey?: string;
}

export async function sendEmail(msg: EmailMessage): Promise<void> {
  const headers: Record<string, string> = {
    Authorization: `Bearer ${requireEnv("RESEND_API_KEY")}`,
    "Content-Type": "application/json",
  };
  if (msg.idempotencyKey) headers["Idempotency-Key"] = msg.idempotencyKey;

  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers,
    body: JSON.stringify({
      from: requireEnv("EMAIL_FROM"), // e.g. "LOCKED <unlock@yourdomain.com>"
      to: [msg.to],
      subject: msg.subject,
      html: msg.html,
      text: msg.text,
      headers: { "X-Entity-Ref-ID": crypto.randomUUID() }, // prevents Gmail threading of codes
    }),
  });
  if (!res.ok) {
    const body = await res.text();
    throw new Error(`Resend error ${res.status}: ${body}`);
  }
}

// ---------------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------------

const C = {
  carbon: "#0B0B0C",
  panel: "#151517",
  stroke: "#2A2A2E",
  titanium: "#C9CCD1",
  muted: "#8A8E96",
  modena: "#FFC400",
};

function esc(s: string): string {
  return s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));
}

function layout(preheader: string, inner: string, footer: string): string {
  return `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="dark light">
<title>LOCKED</title></head>
<body style="margin:0;padding:0;background:${C.carbon};-webkit-font-smoothing:antialiased;">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;">${esc(preheader)}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:${C.carbon};">
<tr><td align="center" style="padding:40px 16px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;">
  <tr><td style="padding:0 4px 24px 4px;font-family:-apple-system,'SF Pro Display','Helvetica Neue',Arial,sans-serif;">
    <span style="font-size:20px;font-weight:900;letter-spacing:6px;color:${C.titanium};">LOCKED</span>
    <span style="display:inline-block;width:28px;height:3px;background:${C.modena};margin-left:10px;vertical-align:middle;"></span>
  </td></tr>
  <tr><td style="background:${C.panel};border:1px solid ${C.stroke};border-radius:20px;padding:36px 32px;
      font-family:-apple-system,'SF Pro Text','Helvetica Neue',Arial,sans-serif;color:${C.titanium};">
    ${inner}
  </td></tr>
  <tr><td style="padding:24px 8px 0 8px;font-family:-apple-system,'Helvetica Neue',Arial,sans-serif;
      font-size:12px;line-height:18px;color:${C.muted};">${footer}</td></tr>
</table></td></tr></table></body></html>`;
}

function eyebrow(s: string): string {
  return `<div style="font-size:11px;font-weight:700;letter-spacing:2.5px;text-transform:uppercase;color:${C.modena};margin-bottom:14px;">${esc(s)}</div>`;
}

function heading(s: string): string {
  return `<div style="font-size:24px;line-height:30px;font-weight:800;color:#FFFFFF;margin-bottom:12px;">${s}</div>`;
}

function para(s: string): string {
  return `<p style="font-size:15px;line-height:23px;color:${C.titanium};margin:0 0 16px 0;">${s}</p>`;
}

function button(label: string, href: string): string {
  return `<a href="${esc(href)}" style="display:inline-block;background:${C.modena};color:${C.carbon};font-size:13px;font-weight:800;letter-spacing:1.5px;text-transform:uppercase;text-decoration:none;padding:14px 26px;border-radius:12px;">${esc(label)}</a>`;
}

// ---------------------------------------------------------------------------
// Templates
// ---------------------------------------------------------------------------

export function unlockCodeEmail(p: {
  partnerName: string;
  userName: string;
  code: string; // formatted, e.g. "482 913"
  autoUnlockTime: string; // e.g. "14:32 (UTC+02:00)"
  manageUrl?: string;
}): { subject: string; html: string; text: string } {
  const subject = `${p.userName}'s LOCKED unlock code`;
  const u = esc(p.userName);
  const inner = `
    ${eyebrow("Unlock request")}
    ${heading(`${u} hit their daily limit.`)}
    ${para(`Hi ${esc(p.partnerName)}, ${u} chose you as their accountability partner. Their social media is now locked.`)}
    ${para(`If you think they've earned it, share this one-time code with them. If not, their apps unlock automatically at <strong style="color:#fff;">${esc(p.autoUnlockTime)}</strong>.`)}
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:26px 0;">
      <tr><td align="center" style="background:${C.carbon};border:1px solid ${C.stroke};border-radius:16px;padding:26px 12px;">
        <div style="font-size:11px;font-weight:700;letter-spacing:2.5px;color:${C.muted};text-transform:uppercase;margin-bottom:10px;">One-time code</div>
        <div style="font-family:'SF Mono',Menlo,Consolas,monospace;font-size:40px;font-weight:700;letter-spacing:8px;color:${C.modena};">${esc(p.code)}</div>
        <div style="font-size:12px;color:${C.muted};margin-top:10px;">Works once · expires at auto-unlock</div>
      </td></tr>
    </table>
    ${para(`<span style="color:${C.muted};font-size:13px;">Tip: a quick check-in ("What do you need it for?") is often more powerful than the code itself.</span>`)}`;
  const footer = `You're receiving this because ${u} added you as an accountability partner in LOCKED.` +
    (p.manageUrl ? ` <a href="${esc(p.manageUrl)}" style="color:${C.titanium};">Stop being a partner</a>.` : "");
  const text = `${p.userName} hit their daily social media limit on LOCKED.

One-time unlock code: ${p.code}

Share it only if you think they should get access early. Otherwise their apps unlock automatically at ${p.autoUnlockTime}.
${p.manageUrl ? `\nStop being a partner: ${p.manageUrl}\n` : ""}`;
  return { subject, html: layout(`Unlock code for ${p.userName}: ${p.code}`, inner, footer), text };
}

export function partnerInviteEmail(p: {
  partnerName: string;
  userName: string;
  acceptUrl: string;
  declineUrl: string;
}): { subject: string; html: string; text: string } {
  const u = esc(p.userName);
  const subject = `${p.userName} wants you as their accountability partner`;
  const inner = `
    ${eyebrow("Accountability partner")}
    ${heading(`${u} is taking back control of their time.`)}
    ${para(`Hi ${esc(p.partnerName)}, ${u} is using LOCKED to limit social media — and picked you to keep them honest.`)}
    ${para(`<strong style="color:#fff;">How it works:</strong> when ${u} reaches their daily limit, their apps lock and you get a one-time unlock code by email. Share it if they've earned it. If you don't, everything unlocks on its own after 60 minutes. No app or account needed.`)}
    <div style="margin:26px 0 8px 0;">${button("I'm in", p.acceptUrl)}</div>
    ${para(`<span style="font-size:13px;color:${C.muted};">Not for you? <a href="${esc(p.declineUrl)}" style="color:${C.titanium};">Decline</a> and you won't receive any codes.</span>`)}`;
  const text = `${p.userName} picked you as their LOCKED accountability partner.

When they hit their daily social media limit, you'll get a one-time unlock code by email. Share it if they've earned it — otherwise their apps unlock after 60 minutes.

Accept: ${p.acceptUrl}
Decline: ${p.declineUrl}
`;
  return { subject, html: layout(`${p.userName} picked you as their accountability partner.`, inner, ""), text };
}

export function tamperEmail(p: { partnerName: string; userName: string; kind?: string }): { subject: string; html: string; text: string } {
  const u = esc(p.userName);
  const dns = p.kind === "dns_disabled";
  const filter = p.kind === "filter_disabled";
  const subject = filter ? `Heads up: ${p.userName}'s LOCKED web filter was turned off`
    : dns ? `Heads up: ${p.userName}'s SafeSearch filter was turned off`
    : `Heads up: ${p.userName} turned off LOCKED`;
  const body = filter
    ? `LOCKED's web filter (which blocks adult and bypass sites in every app) was switched off or removed in ${u}'s iPhone Settings. LOCKED switches it back on where it can, and Apple's built-in adult website filter is still active.`
    : dns
    ? `LOCKED's filtered DNS (which enforces SafeSearch and blocks adult domains) was switched off in ${u}'s iPhone Settings. Apple's built-in adult website filter is still active.`
    : `Screen Time access for LOCKED was removed on ${u}'s iPhone, so their limits and content protection are no longer enforced.`;
  const inner = `
    ${eyebrow("Protection disabled")}
    ${heading(dns ? `${u}'s SafeSearch filter is off.` : `${u}'s limits were switched off.`)}
    ${para(`Hi ${esc(p.partnerName)}, ${body}`)}
    ${para(`It might be intentional, or a settings change. Either way, a quick message to check in goes a long way.`)}`;
  const text = `Hi ${p.partnerName}, ${body.replace(/<[^>]+>/g, "")} A quick check-in goes a long way.`;
  return { subject, html: layout(`${p.userName}'s limits were switched off.`, inner, ""), text };
}

/** Adult Content Protection notices: approval requests (with code), changes, alerts. */
export function protectionNoticeEmail(p: {
  partnerName: string;
  userName: string;
  headline: string;
  lines: string[];
  code?: string;
  expiresText?: string;
  tone: "info" | "warning";
}): { subject: string; html: string; text: string } {
  const isRequest = !!p.code;
  const subject = isRequest
    ? `${p.userName} is asking to change their content protection`
    : p.tone === "warning" ? `Alert: ${p.headline}` : `${p.userName}'s content protection was updated`;
  const items = p.lines.map((l) =>
    `<tr><td style="padding:8px 0;border-bottom:1px solid ${C.stroke};font-size:14px;color:#fff;">${esc(l)}</td></tr>`
  ).join("");
  const codeBlock = isRequest ? `
    ${para(`If you agree with this change, share the approval code below with ${esc(p.userName)}. <strong style="color:#fff;">If you don't, do nothing</strong> — the request expires${p.expiresText ? ` ${esc(p.expiresText)}` : ""}.`)}
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:22px 0;">
      <tr><td align="center" style="background:${C.carbon};border:1px solid ${C.stroke};border-radius:16px;padding:24px 12px;">
        <div style="font-size:11px;font-weight:700;letter-spacing:2.5px;color:${C.muted};text-transform:uppercase;margin-bottom:10px;">Approval code</div>
        <div style="font-family:'SF Mono',Menlo,Consolas,monospace;font-size:38px;font-weight:700;letter-spacing:8px;color:${C.modena};">${esc(p.code!)}</div>
      </td></tr>
    </table>` : "";
  const inner = `
    ${eyebrow(isRequest ? "Approval needed" : p.tone === "warning" ? "Protection alert" : "Protection updated")}
    ${heading(esc(p.headline))}
    ${para(`Hi ${esc(p.partnerName)}, this is about ${esc(p.userName)}'s Adult Content Protection in LOCKED.`)}
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:6px 0 20px 0;">${items}</table>
    ${codeBlock}
    ${para(`<span style="font-size:13px;color:${C.muted};">A short, kind check-in often matters more than the settings themselves.</span>`)}`;
  const text = `${p.headline}\n\n${p.lines.map((l) => `• ${l}`).join("\n")}\n` +
    (isRequest ? `\nApproval code: ${p.code}\nShare it only if you agree. Otherwise do nothing — the request expires${p.expiresText ? ` ${p.expiresText}` : ""}.\n` : "");
  return { subject, html: layout(p.headline, inner, `You're ${esc(p.userName)}'s accountability partner in LOCKED.`), text };
}

/** Notice or approval request for core LOCKED settings (limits, apps, schedules, partners). */
export function settingsNoticeEmail(p: {
  partnerName: string;
  userName: string;
  headline: string;
  lines: string[];
  code?: string;
  expiresText?: string;
}): { subject: string; html: string; text: string } {
  const isRequest = !!p.code;
  const subject = isRequest ? `${p.userName} is asking to loosen their LOCKED settings` : `${p.userName} changed their LOCKED settings`;
  const items = p.lines.map((l) =>
    `<tr><td style="padding:8px 0;border-bottom:1px solid ${C.stroke};font-size:14px;color:#fff;">${esc(l)}</td></tr>`
  ).join("");
  const codeBlock = isRequest ? `
    ${para(`If you agree, share the approval code below with ${esc(p.userName)}. <strong style="color:#fff;">If you don't, do nothing</strong> and nothing changes${p.expiresText ? `. The request expires ${esc(p.expiresText)}` : ""}.`)}
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:22px 0;">
      <tr><td align="center" style="background:${C.carbon};border:1px solid ${C.stroke};border-radius:16px;padding:24px 12px;">
        <div style="font-size:11px;font-weight:700;letter-spacing:2.5px;color:${C.muted};text-transform:uppercase;margin-bottom:10px;">Approval code</div>
        <div style="font-family:'SF Mono',Menlo,Consolas,monospace;font-size:38px;font-weight:700;letter-spacing:8px;color:${C.modena};">${esc(p.code!)}</div>
      </td></tr>
    </table>` : "";
  const inner = `
    ${eyebrow(isRequest ? "Approval needed" : "Settings changed")}
    ${heading(esc(p.headline))}
    ${para(`Hi ${esc(p.partnerName)}, this is about ${esc(p.userName)}'s LOCKED settings.`)}
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:6px 0 20px 0;">${items}</table>
    ${codeBlock}`;
  const text = `${p.headline}\n\n${p.lines.map((l) => `• ${l}`).join("\n")}\n` +
    (isRequest ? `\nApproval code: ${p.code}\nShare it only if you agree. Otherwise do nothing.\n` : "");
  return { subject, html: layout(p.headline, inner, `You're ${esc(p.userName)}'s accountability partner in LOCKED.`), text };
}
