// Ed25519 signing, and the session cookie.
//
// Produces byte-for-byte the same keys as tools/licence/bin/issue.dart and
// tools/licence/issue.html: same algorithm, same message, same encoding. All
// three can issue, and each can verify the others' output.

/** A bare 32-byte Ed25519 seed wrapped in the fixed DER header WebCrypto wants. */
const PKCS8_HEADER = new Uint8Array([
  0x30, 0x2e, 0x02, 0x01, 0x00, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x04,
  0x22, 0x04, 0x20,
]);

// Workers exposed Ed25519 under a non-standard name before it was standardised.
// The current name is tried first; the old one is here so an older compatibility
// date still works rather than failing with a confusing NotSupportedError.
const ALGORITHMS = [
  { name: 'Ed25519' },
  { name: 'NODE-ED25519', namedCurve: 'NODE-ED25519' },
];

export function bytesFromBase64(text) {
  const clean = String(text).replace(/\s+/g, '').replace(/-/g, '+').replace(/_/g, '/');
  const binary = atob(clean);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) out[i] = binary.charCodeAt(i);
  return out;
}

export function base64FromBytes(bytes) {
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
}

/** Padded base64url, matching Dart's base64Url.encode exactly. */
export const base64UrlFromBytes = (bytes) =>
  base64FromBytes(bytes).replace(/\+/g, '-').replace(/\//g, '_');

const utf8 = (text) => new TextEncoder().encode(text);

/** Strips whitespace the way the app does before verifying. */
export const normalise = (text) => String(text ?? '').replace(/\s+/g, '');

async function importSigningKey(seedBase64) {
  const seed = bytesFromBase64(seedBase64);
  if (seed.length !== 32) {
    throw new Error(
      `LICENCE_PRIVATE_KEY is ${seed.length} bytes, not 32 — that is not the ` +
        'contents of daftar_licence_private.key',
    );
  }

  const pkcs8 = new Uint8Array(PKCS8_HEADER.length + 32);
  pkcs8.set(PKCS8_HEADER);
  pkcs8.set(seed, PKCS8_HEADER.length);

  let last;
  for (const algorithm of ALGORITHMS) {
    try {
      const key = await crypto.subtle.importKey('pkcs8', pkcs8, algorithm, true, ['sign']);
      return { key, algorithm };
    } catch (error) {
      last = error;
    }
  }
  throw last ?? new Error('This runtime does not support Ed25519');
}

/** The activation key for one subscription number. */
export async function signLicence(seedBase64, licenceId) {
  const { key, algorithm } = await importSigningKey(seedBase64);
  const signature = await crypto.subtle.sign(algorithm, key, utf8(normalise(licenceId)));
  return base64UrlFromBytes(new Uint8Array(signature));
}

/**
 * The public half, base64 — the value that must appear in Licence.publicKey.
 *
 * Derived from the stored secret rather than configured separately, so the panel
 * cannot claim a public key the app would not accept.
 */
export async function publicKeyOf(seedBase64) {
  const { key } = await importSigningKey(seedBase64);
  const jwk = await crypto.subtle.exportKey('jwk', key);
  return base64FromBytes(bytesFromBase64(jwk.x));
}

/** Whether a key would be accepted by an app holding this public key. */
export async function verifyLicence(seedBase64, licenceId, licenceKey) {
  const publicKey = await publicKeyOf(seedBase64);
  let last;
  for (const algorithm of ALGORITHMS) {
    try {
      const key = await crypto.subtle.importKey(
        'raw', bytesFromBase64(publicKey), algorithm, false, ['verify'],
      );
      return await crypto.subtle.verify(
        algorithm, key, bytesFromBase64(normalise(licenceKey)), utf8(normalise(licenceId)),
      );
    } catch (error) {
      last = error;
    }
  }
  throw last ?? new Error('This runtime does not support Ed25519');
}

// ------------------------------------------------------------------ sessions

/** Compares without leaking how much of the value matched. */
export function constantTimeEquals(a, b) {
  const left = utf8(String(a));
  const right = utf8(String(b));
  let diff = left.length ^ right.length;
  for (let i = 0; i < Math.max(left.length, right.length); i++) {
    diff |= (left[i] ?? 0) ^ (right[i] ?? 0);
  }
  return diff === 0;
}

async function hmac(secret, message) {
  const key = await crypto.subtle.importKey(
    'raw', utf8(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  );
  const mac = await crypto.subtle.sign('HMAC', key, utf8(message));
  return base64UrlFromBytes(new Uint8Array(mac));
}

/**
 * A signed cookie value carrying only an expiry.
 *
 * No server-side session table: there is one administrator, nothing to look up,
 * and a signed expiry cannot be edited into a longer one without the secret.
 */
export async function issueSession(secret, days = 14) {
  const expires = Date.now() + days * 24 * 60 * 60 * 1000;
  return `${expires}.${await hmac(secret, String(expires))}`;
}

export async function sessionIsValid(secret, value) {
  if (!value || !value.includes('.')) return false;
  const [expires, signature] = value.split('.');
  if (!/^\d+$/.test(expires) || Number(expires) < Date.now()) return false;
  return constantTimeEquals(signature, await hmac(secret, expires));
}
