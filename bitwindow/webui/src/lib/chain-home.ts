import type { ModernIconName } from '@/components/modern/icon';
import { type ReceiptStep, receiptTime } from '@/components/modern/receipt';
import { Kind, type Transaction } from '@/gen/explorer/v1/explorer_pb';
import type { SidechainDeposit } from '@/gen/walletmanager/v1/walletmanager_pb';
import { activityGroup, blocksText } from '@/lib/activity';
import type { ChainWalletTx } from '@/lib/chain-api';
import { activityTime } from '@/lib/drivechain-events';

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
};

/** The rows of a chain wallet, newest first. With no history the rows are the deposits of the wallet. */
export function chainEntries({
  txs,
  lookups,
  deposits,
  bundleTxids,
  tipHeight,
  blockTimes,
  hasHistory,
}: {
  txs: ChainWalletTx[];
  /** The explorer transaction of each of txs, in the same order. Null while it is not read. */
  lookups: (Transaction | null)[];
  deposits: SidechainDeposit[];
  bundleTxids: Set<string>;
  tipHeight: number;
  blockTimes: Map<number, Date>;
  hasHistory: boolean;
}): ChainEntry[] {
  const byTxid = new Map(deposits.map((d) => [d.txid, d]));
  const rows: ChainEntry[] = hasHistory
    ? txs.map((tx, i) => {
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
          confirmations: tx.confirmed && height > 0 && tipHeight >= height ? tipHeight - height + 1 : null,
          confirmed: tx.confirmed,
          address,
          dropped: false,
        };
      })
    : deposits.map((d) => ({
        txid: d.txid,
        kind: 'deposit',
        sats: d.amountSats,
        feeSats: d.feeSats,
        time: d.createdAt ? new Date(d.createdAt) : null,
        confirmations: d.confirmations,
        confirmed: d.confirmations > 0,
        address: d.destination,
        dropped: d.droppedAt !== '',
      }));
  return rows.sort((a, b) => (b.time?.getTime() ?? Infinity) - (a.time?.getTime() ?? Infinity));
}

/** What the row did. l1 is the name of the mainchain. */
export function chainEntryTitle(e: ChainEntry, l1: string): string {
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

/** The history of e: seen or sent, then the block. */
export function chainReceiptSteps(e: ChainEntry, now: Date): ReceiptStep[] {
  const at = e.time === null ? '' : receiptTime(e.time, now);
  const first: ReceiptStep = { title: e.sats >= 0n ? 'Seen by Your Node' : 'Sent', detail: at, state: 'done' };
  if (e.dropped) {
    return [first, { title: 'No Longer in This Wallet', detail: 'No block took it', state: 'failed' }];
  }
  return [
    first,
    e.confirmed
      ? { title: 'Confirmed', detail: e.confirmations === null ? '' : blocksText(e.confirmations), state: 'done' }
      : { title: 'Confirmed', detail: 'Waits for the next block', state: 'current' },
  ];
}
