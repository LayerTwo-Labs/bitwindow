import type { ReceiptStep } from '@/components/modern/receipt';
import { receiptTime } from '@/components/modern/receipt';
import { type ActivityItem, activityGroup, blocksText, csvTime, leavesWallet } from '@/lib/activity';
import { confirmationsText, formatClock, groupThousands, shortId, timeAgo } from '@/lib/format';
import { inPeriod, isImmature, type L1Tx, type Period, txStatus } from '@/lib/l1';
import type { WalletTx } from '@/lib/wallet';

/** What one row of the Activity page did to the wallet. */
export type ActivityEntryType = 'sent' | 'received' | 'deposit' | 'withdrawal';

export const entryTypes: { type: ActivityEntryType; label: string }[] = [
  { type: 'sent', label: 'Sent' },
  { type: 'received', label: 'Received' },
  { type: 'deposit', label: 'Deposits' },
  { type: 'withdrawal', label: 'Withdrawals' },
];

/** One row of the Activity of the L1 wallet. */
export type ActivityEntry = {
  id: string;
  type: ActivityEntryType;
  title: string;
  /** The state of a pending row. Null shows the time. */
  state: string | null;
  /** The change of the balance, in sats. */
  sats: bigint;
  time: Date | null;
  pending: boolean;
  /** True for a transaction the chain dropped. */
  muted: boolean;
  /** The coins go to or come from another chain. */
  crossChain: boolean;
  /** The transaction timestamps a file. */
  timestamp: boolean;
  /** The node history row of the transaction, with its note and label. Null for a withdrawal on its way in. */
  tx: L1Tx | null;
  /** The deposit or the withdrawal, or null. */
  move: ActivityItem | null;
};

/** The withdrawals of moves that are on their way to the L1 wallet. */
export function withdrawalsOnTheWayIn(moves: ActivityItem[]): ActivityItem[] {
  return moves.filter((m) => m.kind === 'withdrawal' && m.pending && !leavesWallet(m));
}

/** The state of a deposit or a withdrawal that is on its way, such as "1 506 of 6 048 votes". */
export function moveState(move: ActivityItem): string {
  const w = move.withdrawal;
  if (!w) {
    return move.status;
  }
  if (w.bundleStatus === 'failed') {
    return 'Waits for a new bundle';
  }
  return w.bundleId === null || w.votes === null || w.voteThreshold <= 0
    ? move.status
    : `${groupThousands(w.votes)} of ${groupThousands(w.voteThreshold)} votes`;
}

/** The withdrawal moves that each incoming L1 transaction paid out, by txid. */
function payouts(txs: WalletTx[], history: Map<string, L1Tx>, moves: ActivityItem[]): Map<string, ActivityItem[]> {
  const bundles = new Map<string, ActivityItem[]>();
  for (const m of moves) {
    if (m.withdrawal && !leavesWallet(m) && m.withdrawal.bundleStatus === 'paidOut') {
      const key = m.withdrawal.bundleId ?? m.id;
      bundles.set(key, [...(bundles.get(key) ?? []), m]);
    }
  }
  const out = new Map<string, ActivityItem[]>();
  for (const bundle of bundles.values()) {
    const sats = bundle.reduce((sum, m) => sum + m.amountSats, 0n);
    const tx = txs.find((t) => {
      const node = history.get(t.txid);
      return (
        !out.has(t.txid) &&
        t.blockHeight !== undefined &&
        t.amountSats === sats &&
        node !== undefined &&
        !node.abandoned &&
        bundle.some((m) => m.address === node.address)
      );
    });
    if (tx) {
      out.set(tx.txid, bundle);
    }
  }
  return out;
}

/** The state of an L1 row that shows in place of its time, or null. */
function txState(tx: L1Tx): string | null {
  if (tx.abandoned || tx.notInMempool || isImmature(tx)) {
    return txStatus(tx).label;
  }
  if (tx.confirmations > 0) {
    return null;
  }
  return tx.bmmSlot !== null ? `BMM bid · Slot ${tx.bmmSlot}` : confirmationsText(0);
}

/**
 * The Activity of the L1 wallet: the transactions of the wallet, with the notes and labels of history, and the
 * withdrawals that are on their way in. moves names the sidechain of a deposit and of a paid withdrawal.
 */
export function l1Entries(
  txs: WalletTx[],
  history: Map<string, L1Tx>,
  moves: ActivityItem[],
  timestamps: Set<string>,
): ActivityEntry[] {
  const deposits = new Map(moves.filter((m) => m.kind === 'deposit').map((m) => [m.txid, m]));
  const paid = payouts(txs, history, moves);
  const out: ActivityEntry[] = withdrawalsOnTheWayIn(moves).map((m) => ({
    id: m.id,
    type: 'withdrawal',
    title: m.note || `Withdrawal from ${m.accountName}`,
    state: moveState(m),
    sats: m.amountSats,
    time: m.time,
    pending: true,
    muted: false,
    crossChain: true,
    timestamp: false,
    tx: null,
    move: m,
  }));
  for (const wtx of txs) {
    const tx = history.get(wtx.txid);
    if (!tx) {
      continue;
    }
    const deposit = deposits.get(wtx.txid) ?? null;
    const payout = paid.get(wtx.txid);
    const stamp = timestamps.has(wtx.txid);
    const net = wtx.amountSats;
    out.push({
      id: `tx:${wtx.txid}`,
      type: deposit || tx.depositSlot !== null ? 'deposit' : payout ? 'withdrawal' : net > 0n ? 'received' : 'sent',
      title: tx.note
        ? tx.note
        : deposit
          ? `Deposit to ${deposit.toAccountName}`
          : tx.depositSlot !== null
            ? `Deposit to Slot ${tx.depositSlot}`
            : payout
              ? `Withdrawal from ${payout[0].accountName}`
              : tx.bmmSlot !== null
                ? 'BMM Bid'
                : stamp
                  ? 'Timestamped a File'
                  : net > 0n
                    ? 'Received'
                    : 'Sent',
      state: deposit?.pending ? deposit.status : txState(tx),
      sats: net,
      time: wtx.time !== undefined && wtx.blockHeight !== undefined ? new Date(wtx.time * 1000) : null,
      pending: !tx.abandoned && (tx.confirmations === 0 || (deposit?.pending ?? false)),
      muted: tx.abandoned,
      crossChain: deposit !== null || payout !== undefined || tx.depositSlot !== null,
      timestamp: stamp,
      tx,
      move: deposit,
    });
  }
  return out;
}

/** The second line of a row: the state, else the clock of today and yesterday, else the day. */
export function entryDetail(entry: ActivityEntry, now: Date): string {
  if (entry.state !== null) {
    return entry.state;
  }
  return entry.time ? activityTime(entry.time, now) : '';
}

const monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/** "14:02" today and yesterday, else "21 October". */
export function activityTime(time: Date, now: Date): string {
  const group = activityGroup(time, now);
  if (group === 'Today' || group === 'Yesterday') {
    return formatClock(time);
  }
  const year = time.getFullYear() === now.getFullYear() ? '' : ` ${time.getFullYear()}`;
  return `${time.getDate()} ${monthNames[time.getMonth()]}${year}`;
}

export function entryTxid(entry: ActivityEntry): string {
  return entry.tx?.txid ?? entry.move?.txid ?? '';
}

export function entryAddress(entry: ActivityEntry): string {
  return entry.tx?.address || entry.move?.address || '';
}

function entryConfirmations(entry: ActivityEntry): number {
  return entry.tx?.confirmations ?? entry.move?.confirmations ?? 0;
}

/** True when query finds entry by its title, txid, address, note, label or amount. */
export function entryMatches(entry: ActivityEntry, query: string): boolean {
  const q = query.trim().toLowerCase();
  if (!q) {
    return true;
  }
  const amount = q.replace(/[\s,]/g, '').replace(/^[-−+]/, '');
  const amounts = [entry.sats < 0n ? -entry.sats : entry.sats, entry.move?.amountSats ?? 0n];
  const holdsAmount =
    /^\d*\.?\d+$/.test(amount) &&
    amounts.some((sats) => sats.toString().includes(amount) || (Number(sats) / 1e8).toFixed(8).includes(amount));
  if (/^[-−+][\d\s.,]*\d/.test(q)) {
    return q.startsWith('+') === entry.sats > 0n && holdsAmount;
  }
  return (
    [entry.title, entryTxid(entry), entryAddress(entry), entry.tx?.label ?? '', entry.tx?.note ?? '', entry.move?.accountName ?? '']
      .some((f) => f.toLowerCase().includes(q)) || holdsAmount
  );
}

/** The entries that pass the type, period and search filters. */
export function filterEntries(
  entries: ActivityEntry[],
  { query, type, period, now }: { query: string; type: ActivityEntryType | null; period: Period; now: Date },
): ActivityEntry[] {
  return entries.filter(
    (e) =>
      (type === null || e.type === type) &&
      (period === 'all' || (e.time !== null && inPeriod(e.time, period, now))) &&
      entryMatches(e, query),
  );
}

export type ActivitySort = 'date' | 'title' | 'status' | 'txid' | 'address' | 'amount';

export const activitySorts: { sort: ActivitySort; label: string }[] = [
  { sort: 'date', label: 'Date' },
  { sort: 'title', label: 'Title' },
  { sort: 'status', label: 'Status' },
  { sort: 'txid', label: 'TXID' },
  { sort: 'address', label: 'Address' },
  { sort: 'amount', label: 'Amount' },
];

/** A row with no time counts as the oldest. */
function byTime(a: ActivityEntry, b: ActivityEntry): number {
  if (a.time && b.time) {
    return a.time.getTime() - b.time.getTime();
  }
  return a.time ? 1 : b.time ? -1 : 0;
}

const compareBig = (a: bigint, b: bigint) => (a < b ? -1 : a > b ? 1 : 0);
const abs = (n: bigint) => (n < 0n ? -n : n);

/** entries in the order of sort. Equal rows stand newest first. */
export function sortEntries(entries: ActivityEntry[], sort: ActivitySort, ascending: boolean): ActivityEntry[] {
  const order = (a: ActivityEntry, b: ActivityEntry): number => {
    switch (sort) {
      case 'date':
        return byTime(a, b);
      case 'title':
        return a.title.toLowerCase().localeCompare(b.title.toLowerCase());
      case 'status':
        return entryConfirmations(a) - entryConfirmations(b);
      case 'txid':
        return entryTxid(a).localeCompare(entryTxid(b));
      case 'address':
        return entryAddress(a).localeCompare(entryAddress(b));
      case 'amount':
        return compareBig(abs(a.sats), abs(b.sats));
    }
  };
  return [...entries].sort((a, b) => {
    const compared = ascending ? order(a, b) : order(b, a);
    return compared === 0 ? byTime(b, a) : compared;
  });
}

/** entries under headings: the pending rows, then the rest by day and month, newest first. */
export function groupEntries(entries: ActivityEntry[], now: Date): [string, ActivityEntry[]][] {
  const newest = (a: ActivityEntry, b: ActivityEntry) => byTime(b, a);
  const pending = entries.filter((e) => e.pending).sort(newest);
  const done = entries.filter((e) => !e.pending).sort(newest);
  const groups: [string, ActivityEntry[]][] = pending.length > 0 ? [['Pending', pending]] : [];
  for (const e of done) {
    const heading = e.time === null ? 'No Date' : activityGroup(e.time, now);
    const last = groups[groups.length - 1];
    if (last && last[0] === heading) {
      last[1].push(e);
    } else {
      groups.push([heading, [e]]);
    }
  }
  return groups;
}

/** The entries as CSV rows, with a header. */
export function entriesCsvRows(entries: ActivityEntry[]): string[][] {
  return [
    ['Date', 'Activity', 'Status', 'TXID', 'Address', 'Amount (sats)', 'Fee (sats)', 'Mainchain fee (sats)', 'Note'],
    ...entries.map((e) => [
      e.time ? csvTime(e.time) : '',
      e.title,
      e.state ?? 'Confirmed',
      entryTxid(e),
      entryAddress(e),
      e.sats.toString(),
      e.tx && e.tx.feeSats > 0n ? e.tx.feeSats.toString() : '',
      e.move && e.move.mainchainFeeSats > 0n ? e.move.mainchainFeeSats.toString() : '',
      e.move?.note || e.tx?.note || '',
    ]),
  ];
}

/** The sats of a payment without its fee, or the fee of a payment that pays only a fee. */
export function paidSats(net: bigint, fee: bigint): bigint {
  return net >= 0n || -net <= fee ? abs(net) : -net - fee;
}

export const abandonedHint = 'The chain dropped this transaction. It does not count in your balance.';

export const notInMempoolHint =
  'Your node dropped this transaction from its mempool. It does not count in your balance until a node takes it again.';

/** The history of an L1 transaction. */
export function transactionSteps(tx: L1Tx, now: Date = new Date()): ReceiptStep[] {
  const time = tx.confirmations > 0 ? receiptTime(tx.time, now) : '';
  const first: ReceiptStep = { title: tx.netSats > 0n ? 'Seen by Your Node' : 'Sent', detail: time, state: 'done' };
  if (tx.abandoned || tx.notInMempool) {
    const status = txStatus(tx);
    return [first, { title: status.label, detail: status.detail, state: 'failed' }];
  }
  if (isImmature(tx)) {
    return [
      { title: 'Mined', detail: time, state: 'done' },
      {
        title: 'Matures',
        detail: txStatus(tx).detail,
        state: 'current',
        progress: tx.maturity === 0 ? undefined : Math.min(1, tx.confirmations / tx.maturity),
      },
    ];
  }
  const confirmed = tx.confirmations > 0;
  return [
    first,
    ...(tx.bmmSlot !== null ? [{ title: `BMM bid · Slot ${tx.bmmSlot}`, detail: '', state: 'done' as const }] : []),
    {
      title: 'Confirmed',
      detail: confirmed ? confirmationsText(tx.confirmations) : 'Waits for the next block',
      state: confirmed ? 'done' : 'current',
    },
  ];
}

/** The time that blocks mainchain blocks take, in its largest unit. */
function blockTime(blocks: number): [number, string] {
  const minutes = blocks * 10;
  if (minutes < 120) {
    return [minutes, 'minute'];
  }
  if (minutes < 2880) {
    return [Math.round(minutes / 60), 'hour'];
  }
  if (minutes < 20160) {
    return [Math.round(minutes / 1440), 'day'];
  }
  return [Math.round(minutes / 10080), 'week'];
}

/** The time a bundle takes to get more than threshold votes, one for each block, before it ends. */
export function withdrawalDuration(threshold: number): string {
  const [low, lowUnit] = blockTime(threshold + 1);
  const [high, highUnit] = blockTime(threshold * 2);
  return lowUnit === highUnit ? `${low} to ${high} ${highUnit}s` : `${low} ${lowUnit}s to ${high} ${highUnit}s`;
}

/** "In 5 weeks or more", from the votes that a bundle still needs. */
export function payoutEstimate(votes: number, threshold: number): string {
  const left = threshold + 1 - votes;
  if (left <= 0) {
    return 'In the next blocks';
  }
  const [count, unit] = blockTime(left);
  return `In ${count} ${unit}${count === 1 ? '' : 's'} or more`;
}

/** The done part of a vote that passes with more than threshold of the votes, from 0 to 1. */
export function voteProgress(votes: number, threshold: number): number | undefined {
  return threshold <= 0 ? undefined : Math.min(1, Math.max(0, votes / (threshold + 1)));
}

/** The history of a deposit or a withdrawal, from what the chains tell. l1 is the name of the mainchain. */
export function moveReceiptSteps(item: ActivityItem, l1: string, now: Date = new Date()): ReceiptStep[] {
  const at = item.time ? receiptTime(item.time, now) : '';
  const w = item.withdrawal;
  if (!w) {
    const confirmed = item.confirmations > 0;
    const credit = item.creditConfirmations ?? 0;
    const chain = item.toAccountName ?? '';
    return [
      { title: 'Deposit Created', detail: at, state: 'done' },
      {
        title: `Confirmed on ${l1}`,
        detail: confirmationsText(item.confirmations),
        state: confirmed ? 'done' : 'current',
      },
      {
        title: `Paid Out on ${chain}`,
        detail:
          credit > 0
            ? blocksText(credit)
            : confirmed && !item.pending
              ? `BitWindow cannot see this wallet on ${chain}`
              : `After the next ${chain} block`,
        state: credit > 0 ? 'done' : confirmed ? 'current' : 'next',
      },
    ];
  }
  const threshold = w.voteThreshold;
  const votes = w.votes ?? 0;
  const bundle = w.bundleId;
  const created: ReceiptStep = {
    title: 'Withdrawal Created',
    detail: at,
    state: item.status === 'Unconfirmed' ? 'current' : 'done',
  };
  const duration = threshold > 0 ? withdrawalDuration(threshold) : null;
  if (w.bundleStatus === 'failed') {
    return [
      created,
      { title: 'Put in a Bundle', detail: '', state: 'done' },
      {
        title: 'The Bundle Failed',
        detail: threshold > 0 ? `Too few votes in ${blocksText(threshold * 2)}` : 'Too few votes',
        state: 'failed',
      },
      { title: 'Put in a New Bundle', detail: 'Waits for the next bundle', state: 'current' },
      { title: 'Miners Vote', detail: 'The votes start from 0', state: 'next' },
      { title: `Paid Out on ${l1}`, detail: duration ? `${duration} after the new bundle` : '', state: 'next' },
    ];
  }
  const paid = w.bundleStatus === 'paidOut';
  const bundled = bundle !== null;
  return [
    created,
    {
      title: 'Put in a Bundle',
      detail: !bundled
        ? 'Waits for the next bundle'
        : w.bundleHeight === null
          ? `Bundle ${shortId(bundle)}`
          : `${l1} block ${groupThousands(w.bundleHeight)}`,
      state: bundled ? 'done' : created.state === 'done' ? 'current' : 'next',
    },
    {
      title: 'Miners Vote',
      detail: threshold <= 0 || paid ? '' : `${groupThousands(votes)} of ${groupThousands(threshold)} votes`,
      state: paid ? 'done' : bundled ? 'current' : 'next',
      progress: bundled && !paid ? voteProgress(votes, threshold) : undefined,
    },
    {
      title: `Paid Out on ${l1}`,
      detail: paid ? '' : threshold <= 0 ? '' : bundled ? payoutEstimate(votes, threshold) : `${duration} after the bundle`,
      state: paid ? 'done' : 'next',
    },
  ];
}

/** The text under the history of a deposit or a withdrawal, or null. */
export function moveReceiptNote(item: ActivityItem): string | null {
  const w = item.withdrawal;
  if (!w) {
    return item.pending && item.confirmations > 0 ? 'You cannot cancel a deposit.' : null;
  }
  if (w.bundleStatus === 'failed') {
    return 'Your coins go in the next bundle automatically. You do not have to do anything.';
  }
  return item.pending ? 'You cannot cancel a withdrawal.' : null;
}

/** The main action of an L1 transaction, or null. */
export type TransactionPrimary = 'sendAgain' | 'bumpFee' | 'accelerate';

export function transactionPrimary(tx: L1Tx, walletSigns: boolean): TransactionPrimary | null {
  if (tx.notInMempool && !tx.abandoned) {
    return 'sendAgain';
  }
  if (walletSigns && tx.confirmations === 0 && !tx.abandoned) {
    return 'bumpFee';
  }
  return null;
}

/** "4 minutes ago" within the hour, then "14:02" today, "Yesterday", then "21 October". */
export function eventTime(time: Date, now: Date): string {
  if (now.getTime() - time.getTime() < 3600_000) {
    return timeAgo(time, now);
  }
  const group = activityGroup(time, now);
  if (group === 'Today') {
    return formatClock(time);
  }
  if (group === 'Yesterday') {
    return group;
  }
  const year = time.getFullYear() === now.getFullYear() ? '' : ` ${time.getFullYear()}`;
  return `${time.getDate()} ${monthNames[time.getMonth()]}${year}`;
}
