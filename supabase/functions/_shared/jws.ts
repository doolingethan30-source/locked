// Fallback App Store JWS verifier built on WebCrypto (via @peculiar/x509 and jose).
// Apple's Node library relies on node:crypto X509 features that can fail inside the
// Supabase edge runtime, so this re-implements the same checks:
//   1. x5c chain of 3: leaf -> Apple WWDR intermediate -> Apple root
//   2. the intermediate is signed by one of Apple's trusted root certificates
//   3. the leaf is signed by the intermediate, and the intermediate is a CA
//   4. Apple's marker extensions are present on the leaf and intermediate
//   5. every certificate is valid on the date the payload was signed
//   6. the JWS signature verifies with the leaf's ES256 key

import * as x509 from "npm:@peculiar/x509@1.12.3";
import { compactVerify, importX509 } from "npm:jose@5";

x509.cryptoProvider.set(crypto);

const LEAF_OID = "1.2.840.113635.100.6.11.1";
const INTERMEDIATE_OID = "1.2.840.113635.100.6.2.1";
const SKEW_MS = 60_000;

function b64urlDecode(s: string): Uint8Array {
  const pad = s.length % 4 === 0 ? "" : "=".repeat(4 - (s.length % 4));
  const bin = atob(s.replace(/-/g, "+").replace(/_/g, "/") + pad);
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

function b64Decode(s: string): ArrayBuffer {
  return Uint8Array.from(atob(s), (c) => c.charCodeAt(0)).buffer;
}

function toArrayBuffer(d: Uint8Array): ArrayBuffer {
  const copy = new Uint8Array(d.byteLength);
  copy.set(d);
  return copy.buffer;
}

function validOn(cert: x509.X509Certificate, date: Date): boolean {
  return cert.notBefore.getTime() - SKEW_MS <= date.getTime() && date.getTime() <= cert.notAfter.getTime() + SKEW_MS;
}

function isCA(cert: x509.X509Certificate): boolean {
  const bc = cert.getExtension(x509.BasicConstraintsExtension);
  return !!bc?.ca;
}

/**
 * Verifies an App Store signed payload against the given trusted root certificates (DER).
 * Returns the decoded payload. Throws an Error naming the failed check.
 */
export async function verifyAppleJws<T = Record<string, unknown>>(
  jws: string,
  rootDers: Uint8Array[],
  signedDateOf: (payload: T) => Date,
): Promise<T> {
  const parts = jws.split(".");
  if (parts.length !== 3) throw new Error("jws: malformed token");

  const header = JSON.parse(new TextDecoder().decode(b64urlDecode(parts[0])));
  const chain: string[] = Array.isArray(header.x5c) ? header.x5c : [];
  if (header.alg !== "ES256") throw new Error(`jws: unexpected alg ${header.alg}`);
  if (chain.length !== 3) throw new Error(`jws: chain length ${chain.length}`);

  const leaf = new x509.X509Certificate(b64Decode(chain[0]));
  const intermediate = new x509.X509Certificate(b64Decode(chain[1]));
  const roots = rootDers.map((d) => new x509.X509Certificate(toArrayBuffer(d)));

  let root: x509.X509Certificate | undefined;
  for (const r of roots) {
    if (intermediate.issuer !== r.subject) continue;
    if (await intermediate.verify({ publicKey: r.publicKey, signatureOnly: true })) {
      root = r;
      break;
    }
  }
  if (!root) throw new Error("jws: intermediate not signed by a trusted Apple root");
  if (leaf.issuer !== intermediate.subject) throw new Error("jws: leaf issuer mismatch");
  if (!(await leaf.verify({ publicKey: intermediate.publicKey, signatureOnly: true }))) {
    throw new Error("jws: leaf not signed by intermediate");
  }
  if (!isCA(intermediate)) throw new Error("jws: intermediate is not a CA");
  if (!leaf.getExtension(LEAF_OID)) throw new Error("jws: leaf missing Apple marker");
  if (!intermediate.getExtension(INTERMEDIATE_OID)) throw new Error("jws: intermediate missing Apple marker");

  const key = await importX509(leaf.toString("pem"), "ES256");
  const { payload } = await compactVerify(jws, key);
  const decoded = JSON.parse(new TextDecoder().decode(payload)) as T;

  const signedAt = signedDateOf(decoded);
  for (const c of [leaf, intermediate, root]) {
    if (!validOn(c, signedAt)) throw new Error("jws: certificate not valid on signed date");
  }
  return decoded;
}
