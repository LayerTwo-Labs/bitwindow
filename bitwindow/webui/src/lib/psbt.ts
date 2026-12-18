import { Code, ConnectError } from '@connectrpc/connect';
import type { DecodeTransactionResponse } from '@/gen/walletmanager/v1/walletmanager_pb';
import { formatCoin } from '@/lib/format';
import type { Ticker } from '@/lib/ticker';

const psbtMagic = [0x70, 0x73, 0x62, 0x74, 0xff];

export function base64ToBytes(text: string): Uint8Array {
  const raw = atob(text);
  return Uint8Array.from(raw, (c) => c.charCodeAt(0));
}

export function bytesToBase64(bytes: Uint8Array): string {
  let raw = '';
  for (const b of bytes) {
    raw += String.fromCharCode(b);
  }
  return btoa(raw);
}

function startsWithMagic(bytes: Uint8Array): boolean {
  return bytes.length >= psbtMagic.length && psbtMagic.every((b, i) => bytes[i] === b);
}

/** True when the text is base64 that starts with the PSBT magic bytes. */
export function isBase64Psbt(text: string): boolean {
  if (!/^[A-Za-z0-9+/]*={0,2}$/.test(text)) {
    return false;
  }
  try {
    return startsWithMagic(base64ToBytes(text));
  } catch {
    return false;
  }
}

/** The text without white space. */
export function compactPsbt(text: string): string {
  return text.replace(/\s/g, '');
}

/** The base64 text of a PSBT file: a binary .psbt, or a text export. */
export function psbtFileText(bytes: Uint8Array): string {
  return startsWithMagic(bytes) ? bytesToBase64(bytes) : new TextDecoder('utf-8', { fatal: true }).decode(bytes).trim();
}

export type ReviewRow = { label: string; value: string };

function isCoinbase(decoded: DecodeTransactionResponse): boolean {
  return decoded.inputs.some((input) => input.isCoinbase);
}

/** The fee rate, or "Unknown" when the fee or the size is unknown. */
export function feeRateText(decoded: DecodeTransactionResponse, ticker: Ticker): string {
  if (isCoinbase(decoded)) {
    return '-';
  }
  if (!decoded.hasFee || decoded.vsizeVbytes <= 0) {
    return 'Unknown';
  }
  return `${decoded.feeRateSatVb.toFixed(2)} ${ticker.subunitSingular}/vB`;
}

/** What a PSBT pays, where its change goes, and what it costs. */
export function reviewRows(decoded: DecodeTransactionResponse, ticker: Ticker): ReviewRow[] {
  const output = (sats: bigint, address: string) =>
    `${formatCoin(sats, ticker.symbol)} to ${address === '' ? 'an unknown script' : address}`;
  return [
    ...decoded.outputs
      .filter((o) => !o.isChange)
      .map((o) => ({ label: 'Pays', value: output(o.valueSats, o.address) })),
    ...decoded.outputs
      .filter((o) => o.isChange)
      .map((o) => ({ label: 'Change', value: output(o.valueSats, o.address) })),
    { label: 'Fee', value: decoded.hasFee ? formatCoin(decoded.feeSats, ticker.symbol) : 'Unknown' },
    { label: 'Fee rate', value: feeRateText(decoded, ticker) },
    { label: 'Signed inputs', value: `${decoded.signedInputs} of ${decoded.inputs.length}` },
  ];
}

/** Runs one PSBT step. An invalid argument becomes the refused text. */
export async function psbtStep<T>(step: () => Promise<T>, refused: string): Promise<T> {
  try {
    return await step();
  } catch (err) {
    if (err instanceof ConnectError && err.code === Code.InvalidArgument) {
      throw new SignedPsbtError(refused);
    }
    throw err;
  }
}

/** A signed PSBT that the wallet cannot broadcast as it is. */
export class SignedPsbtError extends Error {}

export type PsbtWallet = {
  combinePsbt: (req: { psbtBase64: string[] }, options: object) => Promise<{ psbtBase64: string }>;
  finalizePsbt: (req: { psbtBase64: string }, options: object) => Promise<{ rawTxHex: string }>;
  broadcastTransaction: (req: { walletId: string; txHex: string }, options: object) => Promise<{ txid: string }>;
};

/** Combines the signed PSBT with the unsigned one, finalizes it and broadcasts it. Returns the txid. */
export async function broadcastSignedPsbt(
  wallet: PsbtWallet,
  input: { walletId: string; unsigned: string; signed: string },
  options: object,
): Promise<string> {
  const combined = await psbtStep(
    () => wallet.combinePsbt({ psbtBase64: [input.unsigned, input.signed] }, options),
    'This PSBT is for another transaction',
  );
  const final = await psbtStep(
    () => wallet.finalizePsbt({ psbtBase64: combined.psbtBase64 }, options),
    'The signer did not sign every input',
  );
  const res = await wallet.broadcastTransaction({ walletId: input.walletId, txHex: final.rawTxHex }, options);
  return res.txid;
}
