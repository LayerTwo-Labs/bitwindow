import { hmacSha256, hmacSha512, ripemd160, sha512 } from '@/lib/hashes';
import { sha256 } from '@/lib/sha256';
import { toHex } from '@/lib/wallet/bytes';



/** One result row. A null value means there is no input yet. */
export type HashRow = { label: string; value: string | null; binary?: string };

/** "Invalid length", "Invalid hex", or an empty string for good or empty hex. */
export function hexError(text: string): string {
  if (text === '') {
    return '';
  }
  if (text.length % 2 !== 0) {
    return 'Invalid length';
  }
  return /^[0-9a-fA-F]*$/.test(text) ? '' : 'Invalid hex';
}

function hexBytes(hex: string): Uint8Array {
  const bytes = new Uint8Array(hex.length / 2);
  for (let i = 0; i < bytes.length; i++) {
    bytes[i] = Number.parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return bytes;
}

/** Each hex digit as 4 bits. */
export function hexToBin(hex: string): string {
  return Array.from(hex, (c) => Number.parseInt(c, 16).toString(2).padStart(4, '0')).join('');
}

/** The bytes of the hex in the opposite order, or null for bad hex. */
export function flipBytes(hex: string): string | null {
  if (hexError(hex) !== '') {
    return null;
  }
  return toHex(hexBytes(hex).reverse());
}

/** The error line under the fields. Only hex mode checks the fields. */
export function inputError(input: string, key: string, hex: boolean, useHmac: boolean): string {
  if (!hex || input === '') {
    return '';
  }
  const inputProblem = hexError(input);
  if (inputProblem) {
    return `Input: ${inputProblem}`;
  }
  const keyProblem = useHmac ? hexError(key) : '';
  return keyProblem ? `Key: ${keyProblem}` : '';
}

const withBinary = (label: string, value: string | null): HashRow =>
  value ? { label, value, binary: hexToBin(value) } : { label, value };

/** The hash rows for the input. Text mode hashes the UTF-8 bytes. */
export function hashRows(input: string, key: string, hex: boolean, useHmac: boolean): HashRow[] {
  const ready = input !== '' && inputError(input, key, hex, useHmac) === '';
  const bytes = !ready ? new Uint8Array() : hex ? hexBytes(input) : new TextEncoder().encode(input);
  const of = (hash: () => Uint8Array) => (ready ? toHex(hash()) : null);
  const hexText = hex ? input : toHex(bytes);
  return [
    withBinary('SHA256D', of(() => sha256(sha256(bytes)))),
    withBinary('Hash160 - RIPEMD160(SHA256)', of(() => ripemd160(sha256(bytes)))),
    withBinary('RIPEMD160', of(() => ripemd160(bytes))),
    withBinary('SHA256', of(() => sha256(bytes))),
    withBinary('SHA512', of(() => sha512(bytes))),
    { label: 'Decode', value: !ready ? null : hex ? Array.from(bytes, (b) => String.fromCharCode(b)).join('') : input },
    { label: 'Hex', value: ready ? hexText : null },
    { label: 'Bin', value: ready ? hexToBin(hexText) : null },
  ];
}

/** The HMAC rows. Both fields must hold text. Bad hex gives empty values. */
export function hmacRows(input: string, key: string, hex: boolean): HashRow[] {
  const ready = input !== '' && key !== '';
  const good = ready && (!hex || (hexError(input) === '' && hexError(key) === ''));
  const encode = (text: string) => (hex ? hexBytes(text) : new TextEncoder().encode(text));
  const of = (hash: (key: Uint8Array, data: Uint8Array) => Uint8Array) =>
    !ready ? null : good ? toHex(hash(encode(key), encode(input))) : '';
  return [withBinary('HMAC-SHA256', of(hmacSha256)), withBinary('HMAC-SHA512', of(hmacSha512))];
}
