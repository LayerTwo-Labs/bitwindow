import { lamportsPerSat } from '@/lib/solana';

const alphabet = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';

/** The bytes of base58 text. */
export function fromBase58(text: string): Uint8Array {
  let value = 0n;
  for (const char of text) {
    const digit = alphabet.indexOf(char);
    if (digit < 0) {
      throw new Error('not base58 text');
    }
    value = value * 58n + BigInt(digit);
  }
  const bytes: number[] = [];
  for (; value > 0n; value >>= 8n) {
    bytes.unshift(Number(value & 0xffn));
  }
  const zeros = text.length - text.replace(/^1+/, '').length;
  return Uint8Array.from([...new Array<number>(zeros).fill(0), ...bytes]);
}

/** The base58 text of bytes. */
export function toBase58(bytes: Uint8Array): string {
  let value = 0n;
  for (const b of bytes) {
    value = (value << 8n) | BigInt(b);
  }
  let text = '';
  for (; value > 0n; value /= 58n) {
    text = alphabet[Number(value % 58n)] + text;
  }
  const zeros = bytes.findIndex((b) => b !== 0);
  return '1'.repeat(zeros < 0 ? bytes.length : zeros) + text;
}

/** A Solana wire transaction, legacy or v0. */
export interface SolanaTransaction {
  bytes: Uint8Array;
  /** The offset of each 64-byte signature slot. */
  signatureOffsets: number[];
  /** The message that each signer signs. */
  message: Uint8Array;
  /** The static account keys of the message. The first ones sign, in the order of the signature slots. */
  accountKeys: Uint8Array[];
}

function shortVec(bytes: Uint8Array, start: number): [value: number, next: number] {
  let value = 0;
  for (let i = 0; i < 3; i++) {
    const b = bytes[start + i];
    if (b === undefined) {
      throw new Error('the transaction ends too soon');
    }
    value |= (b & 0x7f) << (7 * i);
    if ((b & 0x80) === 0) {
      return [value, start + i + 1];
    }
  }
  throw new Error('the transaction has a bad length');
}

/** The parts of a wire transaction. */
export function parseTransaction(bytes: Uint8Array): SolanaTransaction {
  const [count, afterCount] = shortVec(bytes, 0);
  const signatureOffsets = Array.from({ length: count }, (_, i) => afterCount + 64 * i);
  const messageStart = afterCount + 64 * count;
  const message = bytes.subarray(messageStart);
  const headerStart = (message[0] ?? 0) & 0x80 ? 1 : 0;
  const required = message[headerStart];
  if (required === undefined || message.length < headerStart + 3) {
    throw new Error('the transaction ends too soon');
  }
  if (required !== count) {
    throw new Error('the transaction has a signature slot count that the message does not name');
  }
  const [keyCount, keysStart] = shortVec(message, headerStart + 3);
  if (keyCount < required || keysStart + 32 * keyCount > message.length) {
    throw new Error('the transaction ends too soon');
  }
  const accountKeys = Array.from({ length: keyCount }, (_, i) => message.subarray(keysStart + 32 * i, keysStart + 32 * (i + 1)));
  return { bytes, signatureOffsets, message, accountKeys };
}

function sameBytes(a: Uint8Array, b: Uint8Array): boolean {
  return a.length === b.length && a.every((v, i) => v === b[i]);
}

/** The signature slot of key, or undefined when key does not sign the transaction. */
export function signerIndex(tx: SolanaTransaction, key: Uint8Array): number | undefined {
  const index = tx.accountKeys.slice(0, tx.signatureOffsets.length).findIndex((k) => sameBytes(k, key));
  return index < 0 ? undefined : index;
}

/** A copy of the transaction with signature in slot index. */
export function withSignature(tx: SolanaTransaction, index: number, signature: Uint8Array): Uint8Array {
  const offset = tx.signatureOffsets[index];
  if (offset === undefined || signature.length !== 64) {
    throw new Error('the transaction has no such signature slot');
  }
  const out = Uint8Array.from(tx.bytes);
  out.set(signature, offset);
  return out;
}

/** What a transaction does to the wallet, from a simulation. */
export interface SolanaEffect {
  /** The change of the wallet balance in satoshis, the fee included. */
  changeSats: bigint;
  feeSats: bigint;
}

function lamports(value: unknown): bigint {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
    throw new Error('the simulation holds no balance');
  }
  return BigInt(value);
}

/** Floor division, so that a part of a satoshi that leaves the wallet shows as a whole one. */
function floorSats(value: bigint): bigint {
  const sats = value / lamportsPerSat;
  return value % lamportsPerSat < 0n ? sats - 1n : sats;
}

/**
 * The effect on the wallet at signature slot index of a simulateTransaction result with the wallet in `accounts`.
 * Undefined when the simulation failed.
 */
export function simulationEffect(result: unknown, index: number): SolanaEffect | undefined {
  const value = (result as { value?: Record<string, unknown> } | null)?.value;
  if (value === undefined || value.err !== null) {
    return undefined;
  }
  const account = (value.accounts as { lamports?: unknown }[] | undefined)?.[0];
  const before = (value.preBalances as unknown[] | undefined)?.[index];
  const fee = lamports(value.fee);
  const change = lamports(account?.lamports) - lamports(before);
  return { changeSats: floorSats(change), feeSats: -floorSats(-fee) };
}
