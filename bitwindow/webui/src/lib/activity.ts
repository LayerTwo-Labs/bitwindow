import type { WithdrawalBundle } from '@/gen/drivechain/v1/drivechain_pb';
import { confirmationsText, formatTime, groupThousands, shortId } from '@/lib/format';
import { inPeriod, type L1Tx, type Period, type Tone, txStatus } from '@/lib/l1';
import { sameWithdrawalHash, txidOrder } from '@/lib/sidechain-admin';

/** The key of the Bitcoin account. A sidechain account uses the binary name of its chain. */
export const bitcoinAccountKey = 'bitcoin';
export const bitcoinAccountName = 'Bitcoin';

export type BundleStatus = 'pending' | 'paidOut' | 'failed';

/** One withdrawal output of a sidechain wallet. */
export type Withdrawal = {
  outpoint: string;
  mainAddress: string;
  valueSats: bigint;
  mainFeeSats: bigint;
  /** The M6ID of the bundle that paid it out, or null while the chain still holds it. */
  paidIn: string | null;
};

/** A withdrawal and what the mainchain knows about its bundle. */
export type WithdrawalFacts = Withdrawal & {
  /** The bundle hash in txid order, or null while the withdrawal waits for a bundle. */
  bundleId: string | null;
  bundleStatus: BundleStatus | null;
  bundleHeight: number | null;
  /** Null when the mainchain does not vote on the bundle. */
  votes: number | null;
  /** 0 when the enforcer does not say. */
  voteThreshold: number;
};

/** One wallet transaction of a sidechain. */
export type SideTx = { txid: string; amountSats: bigint; feeSats: bigint; confirmations: number; time: Date | null };

/** The history of one sidechain account. */
export type SidechainHistory = {
  key: string;
  name: string;
  slot: number;
  transactions: SideTx[];
  withdrawals: WithdrawalFacts[];
  /** True when the node answers, so a deposit it did not credit yet waits for it. */
  live: boolean;
};

export type ActivityKind = 'deposit' | 'withdrawal';

/** One deposit or withdrawal of the wallet. */
export type ActivityItem = {
  id: string;
  kind: ActivityKind;
  txid: string;
  account: string;
  accountName: string;
  toAccount: string | null;
  toAccountName: string | null;
  amountSats: bigint;
  time: Date | null;
  pending: boolean;
  status: string;
  statusDetail: string;
  tone: Tone;
  note: string;
  address: string | null;
  feeSats: bigint;
  mainchainFeeSats: bigint;
  withdrawal: WithdrawalFacts | null;
  confirmations: number;
  creditConfirmations: number | null;
  slot: number | null;
};

type Json = Record<string, unknown>;

const isObject = (value: unknown): value is Json => typeof value === 'object' && value !== null && !Array.isArray(value);

/** The id of an outpoint in a node's JSON, such as "txid:0". */
export function outpointId(json: unknown): string {
  if (!isObject(json)) {
    throw new Error('an outpoint is not an object');
  }
  const regular = json.Regular;
  if (isObject(regular)) {
    return `${regular.txid}:${regular.vout}`;
  }
  const coinbase = json.Coinbase;
  if (isObject(coinbase)) {
    return `${coinbase.txid ?? coinbase.merkle_root}:${coinbase.vout}`;
  }
  const payout = json.Payout;
  if (isObject(payout)) {
    return `${payout.hash}:${payout.vout}`;
  }
  const unsuccessful = json.UnsuccessfulWithdrawal;
  if (isObject(unsuccessful)) {
    return `${unsuccessful.m6id}:${unsuccessful.vout}`;
  }
  if (typeof json.Deposit === 'string') {
    return json.Deposit;
  }
  throw new Error(`unknown outpoint kind: ${Object.keys(json).join(', ')}`);
}

function payoutOf(output: Json): Omit<Withdrawal, 'outpoint' | 'paidIn'> | null {
  const content = output.content;
  if (!isObject(content)) {
    return null;
  }
  const payout = content.Withdrawal ?? content.BitcoinWithdrawal;
  if (!isObject(payout)) {
    return null;
  }
  return {
    mainAddress: String(payout.main_address),
    valueSats: BigInt(Number(payout.value_sats ?? payout.value)),
    mainFeeSats: BigInt(Number(payout.main_fee_sats ?? payout.main_fee)),
  };
}

/** The withdrawals in a node's get_wallet_utxos JSON. */
export function unpaidWithdrawals(utxosJson: string): Withdrawal[] {
  const list: unknown = JSON.parse(utxosJson || '[]');
  if (!Array.isArray(list)) {
    throw new Error('the wallet UTXOs are not a list');
  }
  const out: Withdrawal[] = [];
  for (const item of list) {
    if (!isObject(item) || !isObject(item.outpoint) || !isObject(item.output)) {
      throw new Error('an entry is not an {outpoint, output} pair');
    }
    const payout = payoutOf(item.output);
    if (payout) {
      out.push({ outpoint: outpointId(item.outpoint), ...payout, paidIn: null });
    }
  }
  return out;
}

/** The withdrawals a bundle paid out, from a node's get_stxos JSON. */
export function paidWithdrawals(stxosJson: string): Withdrawal[] {
  const list: unknown = JSON.parse(stxosJson || '[]');
  if (!Array.isArray(list)) {
    throw new Error('the spent outputs are not a list');
  }
  const out: Withdrawal[] = [];
  for (const item of list) {
    const [outpoint, spent] = Array.isArray(item) && item.length === 2 ? item : isObject(item) ? [item.outpoint, item.output] : [];
    if (!isObject(outpoint) || !isObject(spent)) {
      throw new Error('an entry is not an {outpoint, output} pair');
    }
    if (!isObject(spent.output)) {
      throw new Error('a spent output has no output');
    }
    const payout = payoutOf(spent.output);
    const bundle = isObject(spent.inpoint) ? spent.inpoint.Withdrawal : null;
    if (payout && isObject(bundle) && typeof bundle.m6id === 'string') {
      out.push({ outpoint: outpointId(outpoint), ...payout, paidIn: bundle.m6id });
    }
  }
  return out;
}

/** The outpoint of each output in a node's pending bundle JSON. */
export function bundleOutpointIds(bundleJson: string): Set<string> {
  if (!bundleJson.trim()) {
    return new Set();
  }
  const bundle: unknown = JSON.parse(bundleJson);
  if (!isObject(bundle)) {
    return new Set();
  }
  const spent = bundle.spend_utxos;
  if (!Array.isArray(spent)) {
    throw new Error('the bundle has no spend_utxos list');
  }
  const out = new Set<string>();
  for (const pair of spent) {
    if (!Array.isArray(pair) || pair.length !== 2) {
      throw new Error('a spend_utxos entry is not an [outpoint, output] pair');
    }
    out.add(outpointId(pair[0]));
  }
  return out;
}

function statusOf(bundle: WithdrawalBundle): BundleStatus {
  if (bundle.status === 'succeeded') {
    return 'paidOut';
  }
  return bundle.status === 'failed' ? 'failed' : 'pending';
}

/** Joins each withdrawal with the bundle that holds it, from the proposed bundle and the bundles of the mainchain. */
export function withdrawalFacts({
  mine,
  proposed,
  proposedM6id,
  bundles,
  votes,
  threshold,
}: {
  mine: Withdrawal[];
  proposed: Set<string>;
  proposedM6id: string | null;
  bundles: WithdrawalBundle[];
  votes: (m6id: string) => number | null;
  threshold: number;
}): WithdrawalFacts[] {
  return mine.map((w) => {
    const bundle = w.paidIn ?? (proposed.has(w.outpoint) ? proposedM6id : null);
    const record = bundle === null ? undefined : bundles.find((b) => sameWithdrawalHash(b.m6id, bundle));
    return {
      ...w,
      bundleId: record ? txidOrder(record.m6id) : bundle,
      bundleStatus: record ? statusOf(record) : bundle === null ? null : 'pending',
      bundleHeight: record ? record.blockHeight : null,
      votes: record ? votes(record.m6id) : null,
      voteThreshold: threshold,
    };
  });
}

export function blocksText(blocks: number): string {
  return `${groupThousands(blocks)} block${blocks === 1 ? '' : 's'}`;
}

/** True for a withdrawal to an address that is not in this wallet. */
export function leavesWallet(item: ActivityItem): boolean {
  return item.kind === 'withdrawal' && item.toAccount === null;
}

export function activityTitle(item: ActivityItem): string {
  if (item.note) {
    return item.note;
  }
  if (item.kind === 'deposit') {
    return `Deposit to ${item.toAccountName}`;
  }
  return leavesWallet(item) ? 'Withdrawal' : `Withdrawal to ${item.toAccountName}`;
}

/** One name, or "from → to" when the coins stay in the wallet. */
export function accountLabel(item: ActivityItem): string {
  return leavesWallet(item) ? item.accountName : `${item.accountName} → ${item.toAccountName}`;
}

function deposit(tx: L1Tx, chain: SidechainHistory | undefined, slot: number, chainName: (slot: number) => string): ActivityItem {
  const name = chain?.name ?? chainName(slot);
  const credit = chain?.transactions.find((t) => t.txid === tx.txid);
  const amount = credit && credit.amountSats > 0n ? credit.amountSats : -tx.netSats - tx.feeSats;
  let status: string;
  let detail: string;
  let tone: Tone;
  let pending: boolean;
  if (tx.abandoned || tx.notInMempool || tx.confirmations === 0) {
    const l1 = txStatus(tx);
    status = l1.label;
    detail = tx.abandoned || tx.notInMempool ? l1.detail : confirmationsText(tx.confirmations);
    tone = l1.tone;
    pending = !tx.abandoned;
  } else if (credit) {
    pending = credit.confirmations === 0;
    status = pending ? `Waits for ${name}` : 'Confirmed';
    detail = pending ? confirmationsText(tx.confirmations) : blocksText(credit.confirmations);
    tone = pending ? 'warning' : 'success';
  } else if (chain?.live) {
    pending = true;
    status = `Waits for ${name}`;
    detail = confirmationsText(tx.confirmations);
    tone = 'warning';
  } else {
    pending = false;
    status = 'Confirmed';
    detail = confirmationsText(tx.confirmations);
    tone = 'success';
  }
  return {
    id: `deposit:${tx.txid}`,
    kind: 'deposit',
    txid: tx.txid,
    account: bitcoinAccountKey,
    accountName: bitcoinAccountName,
    toAccount: chain?.key ?? null,
    toAccountName: name,
    amountSats: amount,
    time: tx.confirmations > 0 ? tx.time : null,
    pending,
    status,
    statusDetail: detail,
    tone,
    note: tx.label,
    address: tx.depositAddress || null,
    feeSats: tx.feeSats,
    mainchainFeeSats: 0n,
    withdrawal: null,
    confirmations: tx.confirmations,
    creditConfirmations: credit?.confirmations ?? null,
    slot,
  };
}

function withdrawal(chain: SidechainHistory, w: WithdrawalFacts, tx: SideTx | undefined, own: boolean): ActivityItem {
  const bundle = w.bundleId;
  let status: string;
  let detail: string;
  let tone: Tone;
  let pending = true;
  if (tx && tx.confirmations === 0) {
    status = 'Unconfirmed';
    detail = blocksText(0);
    tone = 'warning';
  } else if (bundle === null) {
    status = 'Waits for a bundle';
    detail = tx ? blocksText(tx.confirmations) : '';
    tone = 'warning';
  } else if (w.bundleStatus === 'paidOut') {
    status = 'Paid out';
    detail = `bundle ${shortId(bundle)}`;
    tone = 'success';
    pending = false;
  } else if (w.bundleStatus === 'failed') {
    status = 'Bundle failed';
    detail = `bundle ${shortId(bundle)}`;
    tone = 'error';
  } else {
    status = 'In bundle';
    if (w.votes === null) {
      detail = `bundle ${shortId(bundle)}`;
    } else if (w.voteThreshold > 0) {
      detail = `${groupThousands(w.votes)} / ${groupThousands(w.voteThreshold)} votes`;
    } else {
      detail = `${groupThousands(w.votes)} votes`;
    }
    tone = 'warning';
  }
  return {
    id: `withdrawal:${chain.key}:${w.outpoint}`,
    kind: 'withdrawal',
    txid: w.outpoint.split(':')[0],
    account: chain.key,
    accountName: chain.name,
    toAccount: own ? bitcoinAccountKey : null,
    toAccountName: own ? bitcoinAccountName : null,
    amountSats: w.valueSats,
    time: tx?.time ?? null,
    pending,
    status,
    statusDetail: detail,
    tone,
    note: '',
    address: w.mainAddress,
    feeSats: tx?.feeSats ?? 0n,
    mainchainFeeSats: w.mainFeeSats,
    withdrawal: w,
    confirmations: tx?.confirmations ?? 0,
    creditConfirmations: null,
    slot: chain.slot,
  };
}

/** Pending rows first, then newest first. A row with no time sorts as the newest. */
export function newestActivityFirst(a: ActivityItem, b: ActivityItem): number {
  if (a.time === null || b.time === null) {
    return (a.time === null ? 0 : 1) - (b.time === null ? 0 : 1);
  }
  return b.time.getTime() - a.time.getTime();
}

/**
 * The deposits of the Bitcoin account and the withdrawals of each sidechain account, newest first. A withdrawal to
 * an address outside [ownAddresses] leaves the wallet. Null [ownAddresses] counts every address as own.
 */
export function mergeActivity({
  bitcoin,
  sidechains,
  ownAddresses,
  chainName,
}: {
  bitcoin: L1Tx[];
  sidechains: SidechainHistory[];
  ownAddresses: Set<string> | null;
  chainName: (slot: number) => string;
}): ActivityItem[] {
  const bySlot = new Map(sidechains.map((c) => [c.slot, c]));
  const out: ActivityItem[] = [];
  const payouts = new Map<string, WithdrawalFacts[]>();
  for (const chain of sidechains) {
    for (const w of chain.withdrawals) {
      if (w.bundleStatus === 'paidOut' && (ownAddresses === null || ownAddresses.has(w.mainAddress))) {
        const key = w.bundleId ?? w.outpoint;
        payouts.set(key, [...(payouts.get(key) ?? []), w]);
      }
    }
  }
  const used = new Set<WithdrawalFacts[]>();
  for (const tx of bitcoin) {
    if (tx.depositSlot !== null) {
      out.push(deposit(tx, bySlot.get(tx.depositSlot), tx.depositSlot, chainName));
      continue;
    }
    const payout = [...payouts.values()].find(
      (bundle) =>
        !used.has(bundle) &&
        tx.netSats > 0n &&
        bundle.some((w) => w.mainAddress === tx.address) &&
        tx.netSats === bundle.reduce((sum, w) => sum + w.valueSats, 0n),
    );
    if (payout) {
      used.add(payout);
    }
  }
  const paidToWallet = new Set([...used].flatMap((bundle) => bundle.map((w) => w.outpoint)));
  const own = (w: WithdrawalFacts) => ownAddresses === null || ownAddresses.has(w.mainAddress) || paidToWallet.has(w.outpoint);
  for (const chain of sidechains) {
    for (const w of chain.withdrawals) {
      const txid = w.outpoint.split(':')[0];
      out.push(withdrawal(chain, w, chain.transactions.find((t) => t.txid === txid), own(w)));
    }
  }
  return out.sort(newestActivityFirst);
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

/** The group heading of a row: Today, Yesterday, or the month. */
export function activityGroup(time: Date | null, now: Date): string {
  if (time === null) {
    return 'Today';
  }
  const day = new Date(time.getFullYear(), time.getMonth(), time.getDate());
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const days = Math.round((today.getTime() - day.getTime()) / 86400_000);
  if (days <= 0) {
    return 'Today';
  }
  if (days === 1) {
    return 'Yesterday';
  }
  const month = monthNames[time.getMonth()];
  return time.getFullYear() === now.getFullYear() ? month : `${month} ${time.getFullYear()}`;
}

export type ActivityLine = { heading: string; item?: undefined } | { heading?: undefined; item: ActivityItem };

/** [items] under group headings: the pending rows first, then the rest by day and month, newest first. */
export function groupActivity(items: ActivityItem[], now: Date): ActivityLine[] {
  const pending = items.filter((i) => i.pending).sort(newestActivityFirst);
  const done = items.filter((i) => !i.pending).sort(newestActivityFirst);
  const out: ActivityLine[] = [];
  if (pending.length > 0) {
    out.push({ heading: 'Pending' }, ...pending.map((item) => ({ item })));
  }
  let group: string | null = null;
  for (const item of done) {
    const next = activityGroup(item.time, now);
    if (next !== group) {
      group = next;
      out.push({ heading: next });
    }
    out.push({ item });
  }
  return out;
}

/** True when [item] matches [query] on its txid, address, note or title. */
export function activityMatches(item: ActivityItem, query: string): boolean {
  const q = query.trim().toLowerCase();
  if (!q) {
    return true;
  }
  return [item.txid, item.address ?? '', item.note, activityTitle(item), accountLabel(item)].some((f) =>
    f.toLowerCase().includes(q),
  );
}

/** The items that pass the slot, type, period and search filters. */
export function filterActivity(
  items: ActivityItem[],
  { slot, kind, period, query, now }: { slot: number | null; kind: ActivityKind | null; period: Period; query: string; now: Date },
): ActivityItem[] {
  return items.filter(
    (item) =>
      (slot === null || item.slot === slot) &&
      (kind === null || item.kind === kind) &&
      (period === 'all' || (item.time !== null && inPeriod(item.time, period, now))) &&
      activityMatches(item, query),
  );
}

const pad = (n: number) => n.toString().padStart(2, '0');

/** "2026-12-17 18:42:05". */
export function csvTime(time: Date): string {
  return `${time.getFullYear()}-${pad(time.getMonth() + 1)}-${pad(time.getDate())} ${pad(time.getHours())}:${pad(time.getMinutes())}:${pad(time.getSeconds())}`;
}

export const activityCsvHeader = ['Date', 'Activity', 'Chain', 'Status', 'TXID', 'Address', 'Amount (sats)', 'Fee (sats)', 'Note'];

/** The activity as CSV rows, one per item. */
export function activityCsvRows(items: ActivityItem[]): string[][] {
  return items.map((item) => [
    item.time ? csvTime(item.time) : '',
    activityTitle(item),
    accountLabel(item),
    item.statusDetail ? `${item.status} (${item.statusDetail})` : item.status,
    item.txid,
    item.address ?? '',
    (leavesWallet(item) ? -item.amountSats : item.amountSats).toString(),
    item.feeSats.toString(),
    item.note,
  ]);
}

export type MoveStepState = 'done' | 'current' | 'next';
export type MoveStep = { title: string; detail: string; state: MoveStepState };

/** "ecash:qp3w…k8v2". */
export function shortMiddle(value: string, keep = 10): string {
  return value.length <= keep * 2 + 1 ? value : `${value.slice(0, keep)}…${value.slice(-4)}`;
}

/** The steps of a deposit or a withdrawal, from what the chains tell. */
export function moveSteps(item: ActivityItem): MoveStep[] {
  const time = item.time;
  const w = item.withdrawal;
  if (item.kind === 'withdrawal' && w) {
    const bundle = w.bundleId;
    const paid = w.bundleStatus === 'paidOut';
    const votes = w.votes;
    const threshold = w.voteThreshold;
    return [
      {
        title: `Requested on ${item.accountName}`,
        detail: time ? formatTime(time) : '',
        state: item.confirmations > 0 ? 'done' : 'current',
      },
      bundle === null
        ? { title: 'In a bundle', detail: 'Waits for the next bundle', state: 'current' }
        : {
            title: `In bundle ${shortId(bundle)}`,
            detail: w.bundleHeight === null ? '' : `At mainchain block ${groupThousands(w.bundleHeight)}`,
            state: 'done',
          },
      {
        title:
          votes === null || threshold <= 0 ? 'Votes' : `Votes: ${groupThousands(votes)} of ${groupThousands(threshold)}`,
        detail:
          votes === null || threshold <= 0 || paid
            ? ''
            : `${groupThousands(Math.max(threshold - votes, 0))} more votes`,
        state: paid ? 'done' : bundle === null ? 'next' : 'current',
      },
      {
        title: leavesWallet(item) ? `Paid out to ${shortMiddle(item.address ?? '')}` : 'Paid out to your Bitcoin wallet',
        detail: paid || threshold <= 0 ? '' : `After the bundle gets ${groupThousands(threshold)} votes`,
        state: paid ? 'done' : 'next',
      },
    ];
  }
  const confirmed = item.confirmations > 0;
  const credit = item.creditConfirmations;
  return [
    { title: `Sent from ${item.accountName}`, detail: time ? formatTime(time) : '', state: 'done' },
    {
      title: `Confirmed on ${item.accountName}`,
      detail: confirmed ? confirmationsText(item.confirmations) : '',
      state: confirmed ? 'done' : 'current',
    },
    {
      title: item.toAccount === bitcoinAccountKey ? 'In your Bitcoin wallet' : `On ${item.toAccountName}`,
      detail: credit !== null && credit > 0 ? blocksText(credit) : `After the next ${item.toAccountName} block`,
      state: credit !== null && credit > 0 ? 'done' : confirmed ? 'current' : 'next',
    },
  ];
}
