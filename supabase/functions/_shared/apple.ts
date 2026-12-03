// App Store signed-data verification (JWS x5c chain validated against Apple's
// root CAs) using Apple's official server library.

import { Buffer } from "node:buffer";
import {
  Environment,
  type JWSTransactionDecodedPayload,
  type ResponseBodyV2DecodedPayload,
  SignedDataVerifier,
} from "npm:@apple/app-store-server-library@1";
import { admin } from "./auth.ts";
import { requireEnv } from "./http.ts";
import { loadSettings, logEvent, notifyPartners } from "./protection.ts";
import { verifyAppleJws } from "./jws.ts";

const ROOT_CERT_URLS = [
  "https://www.apple.com/certificateauthority/AppleRootCA-G3.cer",
  "https://www.apple.com/appleca/AppleIncRootCertificate.cer",
];

let rootCerts: Buffer[] | null = null;
const verifiers = new Map<Environment, SignedDataVerifier>();

async function loadRoots(): Promise<Buffer[]> {
  if (rootCerts) return rootCerts;
  rootCerts = await Promise.all(ROOT_CERT_URLS.map(async (u) => {
    const r = await fetch(u);
    if (!r.ok) throw new Error(`Failed to load Apple root certificate ${u}`);
    return Buffer.from(await r.arrayBuffer());
  }));
  return rootCerts;
}

async function verifier(env: Environment): Promise<SignedDataVerifier> {
  const cached = verifiers.get(env);
  if (cached) return cached;
  const appAppleId = Deno.env.get("APPLE_APP_ID") ? Number(Deno.env.get("APPLE_APP_ID")) : undefined;
  // Online (OCSP) revocation checks are off: they make outbound calls that can fail
  // from edge functions. The certificate chain is still verified against Apple's roots.
  const v = new SignedDataVerifier(await loadRoots(), false, env, requireEnv("APPLE_BUNDLE_ID"), appAppleId);
  verifiers.set(env, v);
  return v;
}

/** Tries Production first, then Sandbox (TestFlight / Xcode StoreKit sandbox). */
async function withEnvironments<T>(fn: (v: SignedDataVerifier) => Promise<T>): Promise<{ value: T; env: Environment }> {
  const envs = Deno.env.get("APPLE_APP_ID") ? [Environment.PRODUCTION, Environment.SANDBOX] : [Environment.SANDBOX];
  let lastErr: unknown;
  for (const env of envs) {
    try {
      return { value: await fn(await verifier(env)), env };
    } catch (e) {
      lastErr = e;
    }
  }
  throw lastErr;
}

function toEnvironment(value: unknown): Environment {
  if (value === Environment.PRODUCTION) return Environment.PRODUCTION;
  if (value === Environment.SANDBOX) return Environment.SANDBOX;
  throw new Error(`jws: unsupported environment ${String(value)}`);
}

function signedDate(p: { signedDate?: number }): Date {
  return p.signedDate ? new Date(p.signedDate) : new Date();
}

/** Library first; if it fails, the WebCrypto verifier performs the same checks. */
export async function verifyTransaction(jws: string): Promise<{ value: JWSTransactionDecodedPayload; env: Environment }> {
  try {
    return await withEnvironments<JWSTransactionDecodedPayload>((v) => v.verifyAndDecodeTransaction(jws));
  } catch (libraryError) {
    console.warn("Apple library verification failed, using fallback verifier", libraryError);
    const tx = await verifyAppleJws<JWSTransactionDecodedPayload>(jws, await loadRoots(), signedDate);
    if (tx.bundleId !== requireEnv("APPLE_BUNDLE_ID")) throw new Error(`jws: bundle id ${tx.bundleId}`);
    return { value: tx, env: toEnvironment(tx.environment) };
  }
}

export async function verifyNotification(signedPayload: string): Promise<{ value: ResponseBodyV2DecodedPayload; env: Environment }> {
  try {
    return await withEnvironments<ResponseBodyV2DecodedPayload>((v) => v.verifyAndDecodeNotification(signedPayload));
  } catch (libraryError) {
    console.warn("Apple library notification verification failed, using fallback verifier", libraryError);
    const note = await verifyAppleJws<ResponseBodyV2DecodedPayload>(signedPayload, await loadRoots(), signedDate);
    const data = note.data;
    if (data?.bundleId && data.bundleId !== requireEnv("APPLE_BUNDLE_ID")) throw new Error(`jws: bundle id ${data.bundleId}`);
    return { value: note, env: toEnvironment(data?.environment ?? note.summary?.environment) };
  }
}

const PREMIUM_PRODUCTS = new Set(
  (Deno.env.get("PREMIUM_PRODUCT_IDS") ?? "locked.premium.monthly,locked.premium.yearly").split(","),
);

/**
 * Applies a verified transaction to the matching profile. If `userId` is given
 * (client sync), the transaction must belong to that user's appAccountToken.
 */
export async function applyTransaction(
  tx: JWSTransactionDecodedPayload,
  env: Environment,
  userId?: string,
): Promise<{ userId: string; premium: boolean; expiresAt: string | null }> {
  if (!tx.productId || !PREMIUM_PRODUCTS.has(tx.productId)) throw new Error("Unknown product");
  const db = admin();

  let targetId = userId;
  if (tx.appAccountToken) {
    const { data } = await db.from("profiles").select("id").eq("app_account_token", tx.appAccountToken).maybeSingle();
    if (data && userId && data.id !== userId) throw new Error("Subscription belongs to another LOCKED account");
    targetId = data?.id ?? userId;
  }
  if (!targetId) throw new Error("No profile for transaction");

  const { data: before } = await db.from("profiles").select("is_premium").eq("id", targetId).maybeSingle();
  const expiresAt = tx.expiresDate ? new Date(tx.expiresDate).toISOString() : null;
  const active = !tx.revocationDate && (!tx.expiresDate || tx.expiresDate > Date.now());

  const update: Record<string, unknown> = {
    is_premium: active,
    premium_product_id: tx.productId,
    premium_expires_at: expiresAt,
    premium_environment: env,
  };
  if (!active) {
    // Premium-only protections are switched off gracefully on expiry.
    update.strict_mode = false;
    update.blocked_domains = [];
  }
  const { error } = await db.from("profiles").update(update).eq("id", targetId);
  if (error) throw error;

  if (before?.is_premium && !active) {
    const protection = await loadSettings(targetId);
    if (protection.enabled) {
      await logEvent(targetId, "premium_lapsed", "Subscription ended");
      await notifyPartners(targetId, "{name}'s Adult Content Protection has ended", [
        "Their LOCKED Premium subscription ended, so Adult Content Protection is no longer active.",
      ], { tone: "warning" });
    }
  }
  return { userId: targetId, premium: active, expiresAt };
}
