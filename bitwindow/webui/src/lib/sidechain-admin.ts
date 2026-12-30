import type { WithdrawalBundle } from '@/gen/drivechain/v1/drivechain_pb';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import type { WalletMetadata } from '@/gen/walletmanager/v1/walletmanager_pb';
import { chainTitle, managedSidechainBinaries } from '@/lib/sidechains';

/** The error of the slot of a new proposal, or null when it is fine. */
export function proposalSlotError(value: string, proposals: { slot: number }[]): string | null {
  if (value === '') {
    return 'Slot number is required';
  }
  const slot = /^\d+$/.test(value) ? Number(value) : Number.NaN;
  if (!Number.isInteger(slot) || slot < 0 || slot > 255) {
    return 'Slot must be between 0 and 255';
  }
  if (proposals.some((p) => p.slot === slot)) {
    return `Slot ${slot} already has a pending proposal`;
  }
  return null;
}

export function proposalTitleError(value: string): string | null {
  return value === '' ? 'Title is required' : null;
}

export function proposalVersionError(value: string): string | null {
  if (value === '') {
    return null;
  }
  return /^\d+$/.test(value) && Number(value) <= 0xffffffff ? null : 'Version must be a positive integer';
}

export function proposalHashError(value: string, bits: number): string | null {
  if (value === '') {
    return null;
  }
  if (value.length !== bits / 4) {
    return `Hash must be ${bits} bits long`;
  }
  return /^[a-fA-F0-9]+$/.test(value) ? null : 'Hash must contain only hexadecimal characters';
}

export type Sort<K extends string> = { column: K; ascending: boolean };

/** A click on [column] flips the order of the sorted column, or sorts by [column] ascending. */
export function nextSort<K extends string>(sort: Sort<K>, column: K): Sort<K> {
  return column === sort.column ? { column, ascending: !sort.ascending } : { column, ascending: true };
}

/** [rows] sorted by the value [of] gives for the sorted column. */
export function sortRows<T, K extends string>(rows: T[], sort: Sort<K>, of: (row: T, column: K) => string | number): T[] {
  return [...rows].sort((a, b) => {
    const x = of(a, sort.column);
    const y = of(b, sort.column);
    const order = x < y ? -1 : x > y ? 1 : 0;
    return sort.ascending ? order : -order;
  });
}

/** Reverses an M6ID from the consensus byte order of the enforcer to the txid order of a sidechain node. */
export function txidOrder(consensusHex: string): string {
  const clean = consensusHex.trim();
  if (!/^[0-9a-fA-F]{64}$/.test(clean)) {
    throw new Error(`an M6ID has 64 hex characters: ${consensusHex}`);
  }
  const out: string[] = [];
  for (let i = clean.length - 2; i >= 0; i -= 2) {
    out.push(clean.slice(i, i + 2));
  }
  return out.join('').toLowerCase();
}

/** True when [a] and [b] name the same bundle, in either byte order. */
export function sameWithdrawalHash(a: string, b: string): boolean {
  const x = a.toLowerCase();
  const y = b.toLowerCase();
  return x === y || (x.length === 64 && /^[0-9a-f]+$/.test(x) && txidOrder(x) === y);
}

/** What the chain's own node says of a bundle the mainchain votes on. */
export type BundleVerdict = 'real' | 'abandoned' | 'attack';

const standing = new Set(['Pending', 'Submitted', 'Confirmed']);

/** Reads the JSON answer of get_withdrawal_bundle. Null when the node has no record of the bundle. */
export function bundleVerdict(resultJson: string): BundleVerdict | null {
  const record: unknown = JSON.parse(resultJson);
  if (record === null) {
    return null;
  }
  if (typeof record !== 'object' || Array.isArray(record)) {
    throw new Error('a bundle record is not an object');
  }
  const { info, status } = record as { info?: unknown; status?: unknown };
  const known = typeof info === 'object' && info !== null ? (info as { Known?: unknown }).Known : undefined;
  if (typeof known !== 'object' || known === null) {
    return 'attack';
  }
  return typeof status === 'string' && standing.has(status) ? 'real' : 'abandoned';
}

/** The bundles with verdict, in txid order, the most votes first. verdicts and votes are by M6ID in the enforcer's order. */
export function judgedBundles(
  verdicts: Map<string, BundleVerdict>,
  votes: Map<string, number>,
  verdict: BundleVerdict,
): string[] {
  return [...verdicts]
    .filter(([, v]) => v === verdict)
    .map(([id]) => id)
    .sort((a, b) => (votes.get(b) ?? 0) - (votes.get(a) ?? 0))
    .map(txidOrder);
}

export const attackWarning =
  "This chain's own node did not build this bundle. It is an attack on the sidechain's coins. Do not ACK it.";

export const abandonedWarning =
  'This chain built this bundle, then dropped it and gave the coins back. A payout pays them twice. Do not ACK it.';

export function attackTitle(count: number): string {
  return count === 1
    ? 'Attack: A Withdrawal Bundle This Chain Did Not Build'
    : `Attack: ${count} Withdrawal Bundles This Chain Did Not Build`;
}

export function abandonedTitle(count: number): string {
  return count === 1
    ? 'Dropped: A Withdrawal Bundle This Chain Gave Up'
    : `Dropped: ${count} Withdrawal Bundles This Chain Gave Up`;
}

/** Pending bundles first, then the newest. */
export function sortWithdrawals(bundles: WithdrawalBundle[]): WithdrawalBundle[] {
  const pending = (b: WithdrawalBundle) => (b.status === 'pending' ? 0 : 1);
  return [...bundles].sort((a, b) => pending(a) - pending(b) || b.blockHeight - a.blockHeight);
}

export type BundlePayout = { count: number; totalSats: bigint };

/** The payouts of an M6 transaction: each output after the treasury output at index 0, except OP_RETURN outputs. */
export function bundlePayout(transactionHex: string): BundlePayout {
  const clean = transactionHex.trim();
  if (clean === '' || clean.length % 2 !== 0 || !/^[0-9a-fA-F]+$/.test(clean)) {
    throw new Error('transaction hex has an odd or zero length');
  }
  const bytes = Uint8Array.from(clean.match(/../g) ?? [], (h) => Number.parseInt(h, 16));
  let at = 0;
  const need = (n: number) => {
    if (at + n > bytes.length) {
      throw new Error('transaction hex ends too early');
    }
  };
  const skip = (n: number) => {
    need(n);
    at += n;
  };
  const littleEndian = (n: number): bigint => {
    need(n);
    let value = 0n;
    for (let i = n - 1; i >= 0; i--) {
      value = (value << 8n) | BigInt(bytes[at + i]);
    }
    at += n;
    return value;
  };
  const varInt = (): number => {
    const first = Number(littleEndian(1));
    if (first === 0xfd) {
      return Number(littleEndian(2));
    }
    if (first === 0xfe) {
      return Number(littleEndian(4));
    }
    if (first === 0xff) {
      return Number(littleEndian(8));
    }
    return first;
  };
  skip(4);
  need(1);
  if (bytes[at] === 0) {
    skip(2);
  }
  const inputs = varInt();
  for (let i = 0; i < inputs; i++) {
    skip(36);
    skip(varInt());
    skip(4);
  }
  const outputs = varInt();
  let count = 0;
  let totalSats = 0n;
  for (let i = 0; i < outputs; i++) {
    const value = littleEndian(8);
    const scriptLength = varInt();
    let firstByte: number | null = null;
    if (scriptLength > 0) {
      need(1);
      firstByte = bytes[at];
    }
    skip(scriptLength);
    if (i === 0 || firstByte === 0x6a) {
      continue;
    }
    count++;
    totalSats += value;
  }
  return { count, totalSats };
}

/** The cells of one bundle in See Withdrawals. */
export type WithdrawalRow = {
  bundle: WithdrawalBundle;
  status: string;
  age: string;
  maxAge: string;
  acks: string;
  approved: string;
  paidOut: string;
};

/** The row of [bundle] with [votes] of [threshold] ACKs; null [votes] is unknown. */
export function withdrawalRow(
  bundle: WithdrawalBundle,
  votes: number | null,
  threshold: number,
  formatSats: (sats: bigint) => string,
): WithdrawalRow {
  const pending = bundle.status === 'pending';
  const known = votes !== null && threshold > 0;
  let payout: BundlePayout | null = null;
  if (bundle.transactionHex !== '') {
    try {
      payout = bundlePayout(bundle.transactionHex);
    } catch {
      payout = null;
    }
  }
  let approved = 'Yes';
  if (bundle.status === 'pending') {
    approved = known ? (votes >= threshold ? 'Yes' : 'No') : '-';
  } else if (bundle.status === 'failed') {
    approved = 'No';
  }
  return {
    bundle,
    status: bundle.status === 'pending' ? 'Pending' : bundle.status === 'failed' ? 'Failed' : 'Paid out',
    age: pending ? `${bundle.age}` : '-',
    maxAge: pending ? `${bundle.maxAge}` : '-',
    acks: pending && known ? `${votes} / ${threshold}` : '-',
    approved,
    paidOut: payout === null ? '-' : `${payout.count} × ${formatSats(payout.totalSats)}`,
  };
}

/** One row of the Starters table. A null mnemonic is a starter that does not exist. */
export type Starter = {
  name: string;
  mnemonic: string | null;
  layer: number | null;
  slot: number | null;
  hasPassphrase: boolean;
};

/** The starters of the starter wallet: Master, the L1 starter, and one per managed sidechain binary. */
export function startersOf(wallet: WalletMetadata | undefined, binaries: BinaryStatusMsg[], l2: boolean): Starter[] {
  const words = (text: string | undefined) => (text ? text : null);
  const passphrase = wallet?.seedHasPassphrase === true;
  const out: Starter[] = [
    { name: 'Master', mnemonic: words(wallet?.masterMnemonic), layer: null, slot: null, hasPassphrase: passphrase },
    { name: 'Bitcoin Core', mnemonic: words(wallet?.l1Mnemonic), layer: 1, slot: null, hasPassphrase: passphrase },
  ];
  if (!l2) {
    return out;
  }
  for (const binary of managedSidechainBinaries(binaries)) {
    const starter = wallet?.sidechains.find((s) => s.slot === binary.slot);
    out.push({
      name: chainTitle(binary),
      mnemonic: words(starter?.mnemonic),
      layer: 2,
      slot: binary.slot,
      hasPassphrase: false,
    });
  }
  return out;
}

/** The mnemonic as the table shows it: hidden dots, the words, or a note that none exists. */
export function starterMnemonicText(starter: Starter, revealed: boolean): string {
  if (starter.mnemonic === null) {
    return 'No starter generated';
  }
  const words = revealed ? starter.mnemonic : '••••••••••••';
  return starter.hasPassphrase ? `${words} + passphrase` : words;
}
