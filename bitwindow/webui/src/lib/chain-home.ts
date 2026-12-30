import type { ModernIconName } from '@/components/modern/icon';
import { type ReceiptStep, receiptTime } from '@/components/modern/receipt';
import { Kind, type Transaction } from '@/gen/explorer/v1/explorer_pb';
import type { SidechainDeposit } from '@/gen/walletmanager/v1/walletmanager_pb';
import { activityGroup, activityTime, blocksText, csvTime } from '@/lib/activity';
import type { ChainWalletTx } from '@/lib/chain-api';
import { maturityStep } from '@/lib/deposit-maturity';
import { inPeriod, type Period } from '@/lib/l1';
import { paysOwnAddress } from '@/lib/sidechains';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import type { ActivityEntryType, ActivitySort } from '@/lib/wallet-activity';
import { slotLabel } from '@/lib/withdrawal-admin';

export type ChainEntryKind = 'deposit' | 'withdrawal' | 'in' | 'out';

/** One row of the Activity of a sidechain wallet. */
export type ChainEntry = {
  txid: string;
  kind: ChainEntryKind;
  /** Received minus sent. */
  sats: bigint;
  feeSats: bigint;
  time: Date | null;
  /** Null while the block of the row is not known. */
  confirmations: number | null;
  confirmed: boolean;
  /** The address the row pays, or the L1 address of a withdrawal. */
  address: string;
  /** A deposit that left the mempool before a block took it. */
  dropped: boolean;
  /** A deposit of the wallet that the sidechain did not credit yet, with the slot and the name of the sidechain. */
  arriving: { slot: number; name: string } | null;
};

/** The txid hex in the other byte order. */
const flipped = (txid: string) => toHex(fromHex(txid).reverse());

/** The deposits to the wallet that no row of txs credits yet, as rows. A deposit to another address never arrives here. */
function arrivingDeposits(deposits: SidechainDeposit[], txs: ChainWalletTx[], own: ReadonlySet<string> | null): ChainEntry[] {
  const credited = new Set(txs.map((tx) => tx.txid));
  return deposits
    .filter((d) => paysOwnAddress(own, d.destination))
    .filter((d) => d.droppedAt === '' && !credited.has(d.txid) && !credited.has(flipped(d.txid)))
    .map((d) => ({
      txid: d.txid,
      kind: 'deposit',
      sats: d.amountSats,
      feeSats: d.feeSats,
      time: d.createdAt ? new Date(d.createdAt) : null,
      confirmations: d.confirmations,
      confirmed: false,
      address: d.destination,
      dropped: false,
      arriving: { slot: d.slot, name: slotLabel(d.slot, undefined) },
    }));
}

/** The rows of a chain wallet, newest first. With no history the rows are the deposits of the wallet. */
export function chainEntries({
  txs,
  lookups,
  deposits,
  bundleTxids,
  blockTimes,
  hasHistory,
  ownAddresses,
}: {
  txs: ChainWalletTx[];
  /** The explorer transaction of each of txs, in the same order. Null while it is not read. */
  lookups: (Transaction | null)[];
  deposits: SidechainDeposit[];
  bundleTxids: Set<string>;
  blockTimes: Map<number, Date>;
  hasHistory: boolean;
  /** The sidechain addresses of the wallet, or null when they are not known. */
  ownAddresses: ReadonlySet<string> | null;
}): ChainEntry[] {
  const byTxid = new Map(deposits.flatMap((d) => [[d.txid, d] as const, [flipped(d.txid), d] as const]));
  const rows: ChainEntry[] = hasHistory
    ? [...arrivingDeposits(deposits, txs, ownAddresses), ...txs.map((tx, i): ChainEntry => {
        const info = lookups[i] ?? null;
        const deposit = byTxid.get(tx.txid);
        const withdrawal = info?.kind === Kind.WITHDRAWAL || bundleTxids.has(tx.txid);
        const kind: ChainEntryKind = deposit ? 'deposit' : withdrawal ? 'withdrawal' : tx.valueSats > 0n ? 'in' : 'out';
        const height = tx.blockHeight || info?.blockHeight || 0;
        const seconds = tx.blockTime > 0n ? tx.blockTime : (info?.blockTime ?? 0n);
        const time =
          seconds > 0n
            ? new Date(Number(seconds) * 1000)
            : (blockTimes.get(height) ?? (deposit?.createdAt ? new Date(deposit.createdAt) : null));
        const outputs = info?.outputs ?? [];
        const address = deposit
          ? deposit.destination
          : ((withdrawal ? outputs.find((o) => o.mainAddress)?.mainAddress : undefined) ?? outputs[0]?.address ?? '');
        return {
          txid: tx.txid,
          kind,
          sats: tx.valueSats,
          feeSats: tx.feeSats || info?.feeSats || 0n,
          time,
          confirmations: tx.confirmed ? tx.confirmations : null,
          confirmed: tx.confirmed,
          address,
          dropped: false,
          arriving: null,
        };
      })]
    : deposits.map((d): ChainEntry => ({
        txid: d.txid,
        kind: 'deposit',
        sats: d.amountSats,
        feeSats: d.feeSats,
        time: d.createdAt ? new Date(d.createdAt) : null,
        confirmations: d.confirmations,
        confirmed: d.confirmations > 0,
        address: d.destination,
        dropped: d.droppedAt !== '',
        arriving: null,
      }));
  return rows.sort((a, b) => (b.time?.getTime() ?? Infinity) - (a.time?.getTime() ?? Infinity));
}

/** What the row did. l1 is the name of the mainchain. */
export function chainEntryTitle(e: ChainEntry, l1: string): string {
  if (e.arriving) {
    return `Deposited to ${e.arriving.name}`;
  }
  switch (e.kind) {
    case 'deposit':
      return `Deposit from ${l1}`;
    case 'withdrawal':
      return `Withdrawal to ${l1}`;
    default:
      return e.sats < 0n ? 'Sent' : 'Received';
  }
}

/** The icon of the row: a move between chains, or the way the coins went. */
export function chainEntryIcon(e: ChainEntry): ModernIconName {
  if (e.kind === 'deposit' || e.kind === 'withdrawal') {
    return 'arrowRightLeft';
  }
  return e.sats > 0n ? 'arrowDown' : 'arrowUp';
}

/** True while the row waits for a block. */
export function chainEntryPending(e: ChainEntry): boolean {
  return !e.confirmed && !e.dropped;
}

/** The second line of the row: its state, else the time. */
export function chainEntryDetail(e: ChainEntry, now: Date): string {
  if (e.dropped) {
    return 'Dropped';
  }
  if (e.arriving && (e.confirmations ?? 0) > 0) {
    return `Waits for ${e.arriving.name}`;
  }
  if (!e.confirmed) {
    return 'Unconfirmed';
  }
  if (e.time === null) {
    return e.confirmations === null ? '' : blocksText(e.confirmations);
  }
  return activityTime(e.time, now);
}

/** The rows under group headings: the pending rows first, then by day and month, newest first. */
export function groupChainEntries(entries: ChainEntry[], now: Date): [string, ChainEntry[]][] {
  const out: [string, ChainEntry[]][] = [];
  const pending = entries.filter(chainEntryPending);
  if (pending.length > 0) {
    out.push(['Pending', pending]);
  }
  for (const e of entries.filter((x) => !chainEntryPending(x))) {
    const heading = e.time === null ? 'No Date' : activityGroup(e.time, now);
    const last = out[out.length - 1];
    if (last && last[0] === heading) {
      last[1].push(e);
    } else {
      out.push([heading, [e]]);
    }
  }
  return out;
}

/** The first max rows of groups, with the headings of the groups they come from. */
export function firstChainEntries(groups: [string, ChainEntry[]][], max: number): [string, ChainEntry[]][] {
  const out: [string, ChainEntry[]][] = [];
  let left = max;
  for (const [heading, rows] of groups) {
    if (left === 0) {
      break;
    }
    const taken = rows.slice(0, left);
    out.push([heading, taken]);
    left -= taken.length;
  }
  return out;
}

/** The fee that the wallet paid for e. A received row paid none. */
export function ownFeeSats(e: ChainEntry): bigint {
  return e.sats < 0n ? e.feeSats : 0n;
}

/** The amount that e paid or got, with no fee. */
export function paidSats(e: ChainEntry): bigint {
  const abs = e.sats < 0n ? -e.sats : e.sats;
  const fee = ownFeeSats(e);
  return e.sats < 0n && abs > fee ? abs - fee : abs;
}

/** The large title of the receipt of e. amount is the paid amount with its unit. */
export function chainReceiptTitle(e: ChainEntry, amount: string): string {
  const incoming = e.sats >= 0n;
  if (!incoming && -e.sats <= ownFeeSats(e)) {
    return `Paid ${amount} in fees`;
  }
  if (e.kind === 'withdrawal') {
    return `Withdrawal of ${amount}`;
  }
  if (e.address === '') {
    return `${incoming ? 'Received' : 'Sent'} ${amount}`;
  }
  return incoming ? `Received ${amount} on` : `Sent ${amount} to`;
}

/** The history of e: seen or sent, then the block, then the maturity of a deposit with maturityBlocks L1 blocks left. */
export function chainReceiptSteps(e: ChainEntry, now: Date, maturityBlocks: number | null = null): ReceiptStep[] {
  const at = e.time === null ? '' : receiptTime(e.time, now);
  const first: ReceiptStep = { title: e.sats >= 0n ? 'Seen by Your Node' : 'Sent', detail: at, state: 'done' };
  if (e.dropped) {
    return [first, { title: 'No Longer in This Wallet', detail: 'No block took it', state: 'failed' }];
  }
  if (!e.confirmed) {
    return [first, { title: 'Confirmed', detail: 'Waits for the next block', state: 'current' }];
  }
  const confirmed: ReceiptStep = { title: 'Confirmed', detail: e.confirmations === null ? '' : blocksText(e.confirmations), state: 'done' };
  return maturityBlocks === null ? [first, confirmed] : [first, confirmed, maturityStep(maturityBlocks)];
}

/** The filter type of e. */
export function chainEntryType(e: ChainEntry): ActivityEntryType {
  switch (e.kind) {
    case 'deposit':
      return 'deposit';
    case 'withdrawal':
      return 'withdrawal';
    default:
      return e.sats < 0n ? 'sent' : 'received';
  }
}

/** True when query finds e by its title, txid, address or amount. A query that starts with + or - finds only that way. */
export function chainEntryMatches(e: ChainEntry, query: string, l1: string): boolean {
  const q = query.trim().toLowerCase();
  if (!q) {
    return true;
  }
  const amount = q.replace(/[\s,]/g, '').replace(/^[-−+]/, '');
  const sats = e.sats < 0n ? -e.sats : e.sats;
  const holdsAmount =
    /^\d*\.?\d+$/.test(amount) && (sats.toString().includes(amount) || (Number(sats) / 1e8).toFixed(8).includes(amount));
  if (/^[-−+][\d\s.,]*\d/.test(q)) {
    return q.startsWith('+') === e.sats > 0n && holdsAmount;
  }
  return [chainEntryTitle(e, l1), e.txid, e.address].some((f) => f.toLowerCase().includes(q)) || holdsAmount;
}

/** The rows that pass the type, period and search filters. */
export function filterChainEntries(
  entries: ChainEntry[],
  { query, type, period, now, l1 }: { query: string; type: ActivityEntryType | null; period: Period; now: Date; l1: string },
): ChainEntry[] {
  return entries.filter(
    (e) =>
      (type === null || chainEntryType(e) === type) &&
      (period === 'all' || (e.time !== null && inPeriod(e.time, period, now))) &&
      chainEntryMatches(e, query, l1),
  );
}

/** A row with no time counts as the newest, as it waits for a block. */
function byTime(a: ChainEntry, b: ChainEntry): number {
  return (a.time?.getTime() ?? Infinity) - (b.time?.getTime() ?? Infinity);
}

const compareBig = (a: bigint, b: bigint) => (a < b ? -1 : a > b ? 1 : 0);
const absSats = (n: bigint) => (n < 0n ? -n : n);

/** entries in the order of sort. Equal rows stand newest first. */
export function sortChainEntries(entries: ChainEntry[], sort: ActivitySort, ascending: boolean, l1: string): ChainEntry[] {
  const order = (a: ChainEntry, b: ChainEntry): number => {
    switch (sort) {
      case 'date':
        return byTime(a, b);
      case 'title':
        return chainEntryTitle(a, l1).toLowerCase().localeCompare(chainEntryTitle(b, l1).toLowerCase());
      case 'status':
        return (a.confirmations ?? 0) - (b.confirmations ?? 0);
      case 'txid':
        return a.txid.localeCompare(b.txid);
      case 'address':
        return a.address.localeCompare(b.address);
      case 'amount':
        return compareBig(absSats(a.sats), absSats(b.sats));
    }
  };
  return [...entries].sort((a, b) => {
    const compared = ascending ? order(a, b) : order(b, a);
    return compared === 0 ? byTime(b, a) : compared;
  });
}

/** The rows as CSV rows, with a header. */
export function chainEntriesCsvRows(entries: ChainEntry[], l1: string, now: Date): string[][] {
  return [
    ['Date', 'Activity', 'Status', 'TXID', 'Address', 'Amount (sats)', 'Fee (sats)', 'Mainchain fee (sats)', 'Note'],
    ...entries.map((e) => [
      e.time ? csvTime(e.time) : '',
      chainEntryTitle(e, l1),
      e.confirmed ? 'Confirmed' : chainEntryDetail(e, now),
      e.txid,
      e.address,
      e.sats.toString(),
      ownFeeSats(e) > 0n ? ownFeeSats(e).toString() : '',
      '',
      '',
    ]),
  ];
}
