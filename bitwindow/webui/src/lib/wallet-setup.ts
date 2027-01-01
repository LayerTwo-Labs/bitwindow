import { Code, ConnectError, type Client, createContextKey, createContextValues } from '@connectrpc/connect';
import { NodeMode, type WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { wrongPasswordMessage } from '@/lib/transport';

export const bip39WordCounts = [12, 15, 18, 21, 24];

/** A seed the user saw and typed back, with an optional BIP39 passphrase. */
export type SeedBackup = { mnemonic: string; passphrase: string };

/** True on a call that makes a wallet from a seed the user had before. It does not go to a server. */
export const importedSeed = createContextKey(false, { description: 'imported seed' });

/** The first free name of wallet1, wallet2 and so on. Names compare trimmed and case-folded. */
export function nextWalletName(taken: string[]): string {
  const names = new Set(taken.map((n) => n.trim().toLowerCase()));
  for (let i = 1; ; i++) {
    if (!names.has(`wallet${i}`)) {
      return `wallet${i}`;
    }
  }
}

export function splitWords(value: string): string[] {
  return value.trim().toLowerCase().split(/\s+/).filter(Boolean);
}

export function wordCountList(): string {
  const counts = bip39WordCounts.map(String);
  return `${counts.slice(0, -1).join(', ')} or ${counts[counts.length - 1]}`;
}

export function filledWords(fields: string[]): string[] {
  return fields.map((f) => f.trim().toLowerCase()).filter(Boolean);
}

/** Resizes the input boxes to count and keeps the words typed in them. */
export function resizeFields(fields: string[], count: number): string[] {
  return Array.from({ length: count }, (_, i) => fields[i] ?? '');
}

/**
 * Spreads a paste of more than one word over the import boxes. A paste of a
 * BIP39 word count fills from the first box and resizes the grid. A shorter
 * paste fills forward from index. A paste that does not fit goes into no box.
 */
export function spreadImport(
  fields: string[],
  index: number,
  value: string,
): { fields: string[]; error: string | null } {
  const next = fields.slice();
  next[index] = value;
  const words = splitWords(value);
  if (words.length < 2) {
    return { fields: next, error: null };
  }
  const wholePhrase = bip39WordCounts.includes(words.length);
  if (!wholePhrase && index + words.length > fields.length) {
    next[index] = '';
    return {
      fields: next,
      error: `You pasted ${words.length} words. A seed phrase has ${wordCountList()} words.`,
    };
  }
  const grid = wholePhrase ? resizeFields(next, words.length) : next;
  const start = wholePhrase ? 0 : index;
  words.forEach((w, i) => {
    grid[start + i] = w;
  });
  return { fields: grid, error: null };
}

/** Spreads a paste over the re-enter boxes. A paste of the whole phrase fills from the first box. */
export function spreadReentered(fields: string[], index: number, value: string): string[] {
  const next = fields.slice();
  next[index] = value;
  const words = splitWords(value);
  if (words.length < 2) {
    return next;
  }
  const start = words.length === fields.length ? 0 : index;
  for (let i = 0; i < words.length && start + i < next.length; i++) {
    next[start + i] = words[i];
  }
  return next;
}

export function enteredCount(fields: string[]): number {
  return fields.filter((f) => f.trim() !== '').length;
}

export function reenterMatches(fields: string[], words: string[]): boolean {
  return fields.length === words.length && words.every((w, i) => fields[i].trim().toLowerCase() === w.toLowerCase());
}

/** The 1-based number of the first wrong word once every box holds a word, else null. */
export function firstWrongWord(fields: string[], words: string[]): number | null {
  if (fields.length !== words.length || enteredCount(fields) !== words.length) {
    return null;
  }
  const i = words.findIndex((w, i) => fields[i].trim().toLowerCase() !== w.toLowerCase());
  return i < 0 ? null : i + 1;
}

/** True when the wallet refused the password in the request. */
export function isWrongPassword(err: unknown): boolean {
  const e = ConnectError.from(err);
  return e.code === Code.Unauthenticated && e.rawMessage === wrongPasswordMessage;
}

/**
 * Creates a single-sig native segwit wallet from seed. A light node holds it in
 * Electrum, other modes in Bitcoin Core.
 */
export async function createWalletFromSeed(
  wallet: Client<typeof WalletManagerService>,
  seed: SeedBackup,
  opts: { mode: NodeMode; taken: string[]; imported?: boolean },
): Promise<void> {
  const name = nextWalletName(opts.taken);
  const req = { name, customMnemonic: seed.mnemonic, passphrase: seed.passphrase, scriptType: 'native-segwit' };
  const call = { contextValues: createContextValues().set(importedSeed, opts.imported ?? false) };
  if (opts.mode === NodeMode.LIGHT) {
    await wallet.createElectrumWallet(req, call);
    return;
  }
  await wallet.generateWallet(req, call);
}
