import { secp256k1 } from '@noble/curves/secp256k1.js';
import { sha256 } from '@noble/hashes/sha2.js';

const messagePrefix = 'Bitcoin Signed Message:\n';
const headerNativeSegwit = 39;

function varString(text: string): Uint8Array {
  const bytes = new TextEncoder().encode(text);
  const n = bytes.length;
  const head =
    n < 0xfd
      ? [n]
      : n <= 0xffff
        ? [0xfd, n & 0xff, n >> 8]
        : [0xfe, n & 0xff, (n >> 8) & 0xff, (n >> 16) & 0xff, (n >>> 24) & 0xff];
  return Uint8Array.from([...head, ...bytes]);
}

/** The BIP137 digest: double SHA-256 of the prefixed message. */
export function messageHash(message: string): Uint8Array {
  const prefix = varString(messagePrefix);
  const body = varString(message);
  const data = new Uint8Array(prefix.length + body.length);
  data.set(prefix);
  data.set(body, prefix.length);
  return sha256(sha256(data));
}

function toBase64(bytes: Uint8Array): string {
  let text = '';
  for (const b of bytes) {
    text += String.fromCharCode(b);
  }
  return btoa(text);
}

/** The base64 BIP137 signature of a message for a P2WPKH address, as the desktop wallet signs it. */
export function signP2wpkhMessage(privateKey: Uint8Array, message: string): string {
  const recovered = secp256k1.sign(messageHash(message), privateKey, { prehash: false, format: 'recovered' });
  const out = new Uint8Array(65);
  out[0] = headerNativeSegwit + recovered[0];
  out.set(recovered.subarray(1), 1);
  return toBase64(out);
}
