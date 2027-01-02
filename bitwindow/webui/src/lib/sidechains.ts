import {
  type BinaryStatusMsg,
  BinaryType,
  type ChainSync,
  MainchainSyncPhase,
  SidechainType,
} from '@/gen/orchestrator/v1/orchestrator_pb';
import { groupThousands } from '@/lib/format';
import type { Tone } from '@/lib/l1';
import { sha256Hex } from '@/lib/sha256';

/** The fee a sidechain takes from a deposit, in sats. */
export const sidechainDepositFeeSats = 1000n;

const dustSats = 546n;

/** The characters and length a deposit address can have. */
/** The bare sidechain address of a deposit destination, which can have the s<slot>_<address>_<checksum> form. */
export function depositDestinationAddress(destination: string): string {
  const parts = destination.split('_');
  return parts.length === 3 ? parts[1] : destination;
}

/** False only for a deposit to a sidechain address that own does not hold. Null or an unknown destination counts as own. */
export function paysOwnAddress(own: ReadonlySet<string> | null, destination: string): boolean {
  return own === null || destination === '' || own.has(depositDestinationAddress(destination));
}

export const depositAddressPattern = /^[A-Za-z0-9_]{1,80}$/;

/** "s9_<address>_<checksum>": the slot, the address and the first 6 hex of the SHA-256 of the rest. */
export function formatDepositAddress(address: string, slot: number): string {
  const head = `s${slot}_${address}_`;
  return head + sha256Hex(head).slice(0, 6);
}

/** Splits "s<slot>_<address>_<checksum>" or "s<slot>_<address>". A bare address has no slot. Null when malformed. */
export function parseDepositAddress(text: string): { slot: number | null; address: string } | null {
  const parts = text.split('_');
  if (parts.length === 1) {
    return text === '' ? null : { slot: null, address: text };
  }
  if (parts.length > 3 || !parts[0].startsWith('s')) {
    return null;
  }
  const slotText = parts[0].slice(1);
  const slot = /^\d+$/.test(slotText) ? Number(slotText) : Number.NaN;
  const address = parts[1];
  if (!Number.isInteger(slot) || slot > 255 || `${slot}` !== slotText || address === '') {
    return null;
  }
  if (parts.length === 3 && formatDepositAddress(address, slot) !== text) {
    return null;
  }
  return { slot, address };
}

const invalidDepositAddress = 'Invalid sidechain deposit address';

/** A deposit address in a Send field: the slot to peg to, or the error. Null for an address with no slot. */
export type SendDeposit = { slot: number } | { error: string } | null;

/** Reads text as a deposit address for one of slots. */
export function sendDeposit(text: string, slots: ReadonlySet<number>): SendDeposit {
  if (!text.includes('_')) {
    return null;
  }
  const parsed = parseDepositAddress(text);
  if (!depositAddressPattern.test(text) || parsed === null || parsed.slot === null || !slots.has(parsed.slot)) {
    return { error: invalidDepositAddress };
  }
  return { slot: parsed.slot };
}

/** The error of a deposit address for the slot of a chain, or null when it is fine. */
export function depositAddressError({ address, slot, name }: { address: string; slot: number; name: string }): string | null {
  if (address === '') {
    return 'Enter a deposit address';
  }
  if (!depositAddressPattern.test(address)) {
    return 'Invalid deposit address, use only letters, digits and _ (80 characters max)';
  }
  const parsed = parseDepositAddress(address);
  if (!parsed) {
    return invalidDepositAddress;
  }
  if (parsed.slot !== null && parsed.slot !== slot) {
    return `This address is for sidechain ${parsed.slot}, not ${name} (slot ${slot})`;
  }
  return null;
}

/** The error of a deposit amount, or null when the sidechain fee leaves more than dust. */
export function depositSatsError(amountSats: bigint | null, symbol: string): string | null {
  if (amountSats === null || amountSats - sidechainDepositFeeSats < dustSats) {
    return `Deposit must be more than 0.00001 ${symbol}, and not dust after that sidechain fee`;
  }
  return null;
}

/** The error of a deposit amount and fee, or null when they are fine. */
export function depositAmountError({
  amountSats,
  feeSats,
  symbol,
}: {
  amountSats: bigint | null;
  feeSats: bigint | null;
  symbol: string;
}): string | null {
  const amount = depositSatsError(amountSats, symbol);
  if (amount !== null) {
    return amount;
  }
  if (feeSats === null || feeSats <= 0n) {
    return 'Fee must be greater than 0';
  }
  return null;
}

export type PendingBundle = { totalSats: bigint; count: number; txids: Set<string> };

type Outpoint = { Regular?: { txid?: string } };
type Payout = { value?: number; value_sats?: number };
type Output = { content?: { Withdrawal?: Payout; BitcoinWithdrawal?: Payout } };

/** Reads the withdrawals in the bundle JSON of GetPendingWithdrawalBundle. Empty JSON is no bundle. */
export function parsePendingBundle(json: string): PendingBundle {
  const out: PendingBundle = { totalSats: 0n, count: 0, txids: new Set() };
  if (!json.trim()) {
    return out;
  }
  const bundle = JSON.parse(json) as { spend_utxos?: [Outpoint, Output][] } | null;
  for (const [outpoint, output] of bundle?.spend_utxos ?? []) {
    const withdrawal = output?.content?.Withdrawal ?? output?.content?.BitcoinWithdrawal;
    const value = withdrawal?.value_sats ?? withdrawal?.value;
    if (value === undefined) {
      continue;
    }
    out.totalSats += BigInt(value);
    out.count += 1;
    if (outpoint?.Regular?.txid) {
      out.txids.add(outpoint.Regular.txid);
    }
  }
  return out;
}

/** Default sidechain fee of a withdrawal, in sats. */
export const sideFeeSats = 1000n;

/** The confirmations of a sidechain wallet transaction at tipHeight: 0 in the mempool, unset when the block or the tip is not known. */
export function sidechainConfirmations(
  tx: { confirmed: boolean; blockHeight: number },
  tipHeight: number,
): number | undefined {
  if (!tx.confirmed) {
    return 0;
  }
  return tipHeight > 0 && tx.blockHeight > 0 && tipHeight >= tx.blockHeight ? tipHeight - tx.blockHeight + 1 : undefined;
}

/** The binary type of a binary name, such as THUNDER for "thunder". */
export function binaryTypeOf(name: string): BinaryType | null {
  const type = BinaryType[name.toUpperCase() as keyof typeof BinaryType];
  return typeof type === 'number' && type !== BinaryType.UNSPECIFIED ? type : null;
}

/** The binary name of a sidechain type, such as "thunder" for THUNDER. */
export function sidechainName(type: SidechainType): string {
  return (SidechainType[type] ?? '').toLowerCase();
}

/** The sidechains that BitWindow hosts, in the order of its chain lists, each with the name it shows. */
export const hostedChains: readonly { type: BinaryType; title: string }[] = [
  { type: BinaryType.THUNDER, title: 'Thunder' },
  { type: BinaryType.BITNAMES, title: 'BitNames' },
  { type: BinaryType.BITASSETS, title: 'BitAssets' },
  { type: BinaryType.TRUTHCOIN, title: 'Truthcoin' },
  { type: BinaryType.ZSIDE, title: 'ZSide' },
  { type: BinaryType.PHOTON, title: 'Photon' },
  { type: BinaryType.COINSHIFT, title: 'CoinShift' },
  { type: BinaryType.SIDEPOT, title: 'Sidepot' },
];

/** The sidechain binaries that BitWindow manages, in the order of its binary lists. */
export const managedSidechains: readonly BinaryType[] = [
  BinaryType.THUNDER,
  BinaryType.TRUTHCOIN,
  BinaryType.PHOTON,
  BinaryType.BITNAMES,
  BinaryType.BITASSETS,
  BinaryType.COINSHIFT,
  BinaryType.ZSIDE,
  BinaryType.BBC,
  BinaryType.SIDEPOT,
];

/** The binaries of the given types, in the order of the types. */
function binariesInOrder(binaries: BinaryStatusMsg[], types: readonly BinaryType[]): BinaryStatusMsg[] {
  return types.flatMap((type) => binaries.filter((b) => b.chainLayer === 2 && binaryTypeOf(b.name) === type));
}

/** The layer 2 binaries that BitWindow manages, in the order of its binary lists. */
export function managedSidechainBinaries(binaries: BinaryStatusMsg[]): BinaryStatusMsg[] {
  return binariesInOrder(binaries, managedSidechains);
}

/** The sidechain binaries, by slot. */
export function sidechainBinaries(binaries: BinaryStatusMsg[]): BinaryStatusMsg[] {
  return binaries.filter((b) => b.chainLayer === 2 && b.slot > 0).sort((a, b) => a.slot - b.slot);
}

/** True when bitcoind and the enforcer are connected. */
export function l1Connected(binaries: BinaryStatusMsg[] | null): boolean {
  const up = (name: string) => binaries?.find((b) => b.name === name)?.connected ?? false;
  return up('bitcoind') && up('enforcer');
}

/**
 * The hosted sidechains in the rail: the ones that are downloaded, run or start, and the open one. The others are the
 * rest whose slot is active, or all of the rest when active is null. Both in the order of hostedChains.
 */
export function railChains(
  binaries: BinaryStatusMsg[] | null,
  open: string,
  active: ReadonlySet<number> | null,
): { yours: BinaryStatusMsg[]; others: BinaryStatusMsg[] } {
  const all = binariesInOrder(binaries ?? [], hostedChains.map((c) => c.type));
  const yours = all.filter((b) => b.downloaded || b.connected || b.initializing || b.running || b.name === open);
  return { yours, others: all.filter((b) => !yours.includes(b) && (active?.has(b.slot) ?? true)) };
}

/** The active slots that the rail filters by: null on regtest, which shows every sidechain, and while they load. */
export function railFilter(networkId: string, slots: ReadonlyMap<number, unknown> | undefined): ReadonlySet<number> | null {
  return slots && networkId !== 'regtest' ? new Set(slots.keys()) : null;
}

/** The path of the page of a sidechain binary. */
export function chainPath(name: string): string {
  return `/chain?name=${encodeURIComponent(name)}`;
}

/** The name a sidechain binary shows: its hosted name, else the name of the binary. */
export function chainTitle(binary: BinaryStatusMsg): string {
  const type = binaryTypeOf(binary.name);
  return hostedChains.find((c) => c.type === type)?.title ?? (binary.displayName || binary.name);
}

/** True when the network runs BIP300 sidechains. */
export function sidechainsOnNetwork(id: string): boolean {
  return id !== '' && id !== 'mainnet' && id !== 'bitcoin' && id !== 'testnet';
}

export type NodeStatus = { label: string; detail?: string; tone: Tone };

/** Whole percent done, never 100% before the goal; a dash when the goal is unknown. */
export function progressPercent(current: number, goal: number): string {
  if (goal <= 0) {
    return '—';
  }
  const percent = Math.min(Math.floor((current * 100) / goal), 100);
  return current < goal ? `${Math.min(percent, 99)}%` : `${percent}%`;
}

function mainchainSyncLabel(phase: MainchainSyncPhase): string {
  switch (phase) {
    case MainchainSyncPhase.HEADERS:
      return 'Fetching mainchain headers';
    case MainchainSyncPhase.WRITING:
      return 'Writing mainchain headers';
    case MainchainSyncPhase.STATE:
      return 'Syncing mainchain state';
    default:
      return 'Syncing mainchain';
  }
}

/** The state of a sidechain node: download, stop, start, sync or run. */
export function nodeStatus(binary: BinaryStatusMsg, sync?: ChainSync, download?: DownloadProgress): NodeStatus {
  if (download) {
    return {
      label: binary.downloaded ? 'Updating' : 'Downloading',
      detail: progressPercent(download.mbDownloaded, download.mbTotal > 0 ? download.mbTotal : 0),
      tone: 'warning',
    };
  }
  if (binary.stopping) {
    return { label: 'Stopping', tone: 'warning' };
  }
  if (binary.connected) {
    if (sync && sync.mainchainSyncPhase !== MainchainSyncPhase.UNSPECIFIED) {
      const fraction = sync.headers > 0 ? Math.min(Math.max(sync.blocks / sync.headers, 0), 1) : 0;
      const percent = sync.blocks < sync.headers ? Math.min(fraction * 100, 99.9) : fraction * 100;
      return { label: mainchainSyncLabel(sync.mainchainSyncPhase), detail: `${percent.toFixed(1)}%`, tone: 'warning' };
    }
    if (sync && sync.headers > 0 && sync.blocks < sync.headers) {
      return { label: 'Syncing', detail: progressPercent(sync.blocks, sync.headers), tone: 'warning' };
    }
    return {
      label: 'Running',
      detail: sync && sync.blocks > 0 ? `block ${groupThousands(sync.blocks)}` : undefined,
      tone: 'success',
    };
  }
  if (binary.initializing) {
    return { label: 'Starting', tone: 'warning' };
  }
  if (binary.unavailable) {
    return { label: 'Not available', detail: binary.unavailable, tone: 'neutral' };
  }
  const error = binary.connectionError || binary.startupError;
  if (error) {
    return { label: 'Not running', detail: error, tone: 'error' };
  }
  if (!binary.downloaded) {
    return { label: 'Not downloaded', tone: 'neutral' };
  }
  return { label: 'Not running', detail: 'Downloaded', tone: 'neutral' };
}

const chainsBySlot: Record<number, string> = {
  1: 'bbc',
  2: 'bitnames',
  4: 'bitassets',
  9: 'thunder',
  13: 'truthcoin',
  15: 'coinshift',
  88: 'sidepot',
  98: 'zside',
  99: 'photon',
};

/** The binary name of the sidechain in a slot, or "" for a slot that BitWindow does not know. */
export function chainOfSlot(slot: number): string {
  return chainsBySlot[slot] ?? '';
}

const chainHexes: Record<string, string> = {
  thunder: '#5c25ab',
  bitnames: '#ba9131',
  bitassets: '#a52201',
  truthcoin: '#6d7d8c',
  zside: '#3dbcaf',
  photon: '#64c6f1',
  coinshift: '#e11d48',
  sidepot: '#16a34a',
};

/** The colour of a sidechain as a hex string, or undefined for a chain with no colour. */
export function chainHex(name: string): string | undefined {
  return chainHexes[name];
}

const chainColors: Record<string, { icon: string; badge: string }> = {
  thunder: { icon: 'text-tint-thunder', badge: 'bg-[#5c25ab]/12 text-[#5c25ab]' },
  bitnames: { icon: 'text-[#ba9131]', badge: 'bg-[#ba9131]/12 text-[#ba9131]' },
  bitassets: { icon: 'text-tint-bitassets', badge: 'bg-[#a52201]/12 text-[#a52201]' },
  truthcoin: { icon: 'text-[#6d7d8c]', badge: 'bg-[#6d7d8c]/12 text-[#6d7d8c]' },
  zside: { icon: 'text-[#3dbcaf]', badge: 'bg-[#3dbcaf]/12 text-[#3dbcaf]' },
  photon: { icon: 'text-[#64c6f1]', badge: 'bg-[#64c6f1]/12 text-[#64c6f1]' },
  coinshift: { icon: 'text-[#e11d48]', badge: 'bg-[#e11d48]/12 text-[#e11d48]' },
  sidepot: { icon: 'text-[#16a34a]', badge: 'bg-[#16a34a]/12 text-[#16a34a]' },
};

/** The colour classes of a sidechain icon and of its badge. A chain with no colour uses the ink colours. */
export function chainColor(name: string): { icon: string; badge: string } {
  return chainColors[name] ?? { icon: '', badge: 'bg-sunken text-ink-2' };
}

// The binary catalog has no publisher field, so this copies the list in the Flutter app.
const thirdPartyChains = new Set(['bbc', 'sidepot']);

/** True when Layer Two Labs made the chain of a binary. */
export function madeByLayerTwoLabs(name: string): boolean {
  return !thirdPartyChains.has(name);
}

/** The progress of a binary download, in megabytes. A total of 0 or less is unknown. */
export type DownloadProgress = { mbDownloaded: number; mbTotal: number };

/** "512 KB", "7.5 MB", "120 MB" or "1.20 GB". */
export function formatDataSizeFromMB(mb: number): string {
  if (mb < 0) {
    return '';
  }
  if (mb < 1) {
    return `${(mb * 1024).toFixed(0)} KB`;
  }
  if (mb < 1024) {
    return `${mb < 10 ? mb.toFixed(1) : mb.toFixed(0)} MB`;
  }
  return `${(mb / 1024).toFixed(2)} GB`;
}

/** The tooltip of a download progress bar. */
export function downloadProgressText(progress: DownloadProgress): string {
  return progress.mbTotal > 0
    ? `${formatDataSizeFromMB(progress.mbDownloaded)} of ${formatDataSizeFromMB(progress.mbTotal)}`
    : `${formatDataSizeFromMB(progress.mbDownloaded)} so far (size unknown)`;
}

/** The part of a download that is done, from 0 to 1. */
export function downloadFraction(progress: DownloadProgress): number {
  return progress.mbTotal > 0 ? Math.min(Math.max(progress.mbDownloaded / progress.mbTotal, 0), 1) : 0;
}

/** "Utility", "Layer 1" or "Layer 2". */
export function chainLayerText(layer: number): string {
  if (layer === 0) {
    return 'Utility';
  }
  return layer === 1 ? 'Layer 1' : 'Layer 2';
}

/** The wallets that can fund a deposit alone: not watch-only and not multisig. */
export function fundingWallets<T extends { watchOnly: boolean; multisig?: unknown }>(wallets: T[]): T[] {
  return wallets.filter((w) => !w.watchOnly && !w.multisig);
}

/** The wallet that funds a deposit: the picked one while it can spend, else the active one, else any. */
export function fundingWalletId(funding: { id: string }[], picked: string | null, activeId: string): string {
  if (picked !== null && funding.some((w) => w.id === picked)) {
    return picked;
  }
  return (funding.find((w) => w.id === activeId) ?? funding[0])?.id ?? '';
}
