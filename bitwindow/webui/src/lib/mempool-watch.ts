import type { BlockStats, GetMempoolWatchStatusResponse, MempoolTransaction } from '@/gen/bitwindowd/v1/bitwindowd_pb';

/** A pending transaction that scores above this counts as censored. */
export const alarmScore = 100;

/** F* spreads the fees of a block over a full block. */
export const blockVbytes = 1_000_000;

/** F* is the mean over this many blocks, so one light block does not swing it. */
export const referenceBlocks = 6;

/** The view ranks on the page, so it loads the mempool up to this many rows. */
export const maxPendingRows = 2000;

/** Block stats reach back one difficulty period. */
export const blockStatsWindow = 2016;

export type BlockStatsByHeight = Map<number, BlockStats>;

export function blocksWaited(tx: MempoolTransaction, tip: number): number {
  return Math.max(0, tip - tx.firstSeenHeight);
}

/** F* at the height: the mean fees of the last recorded blocks at or below it, over a full block. Null before any block. */
export function referenceFeeRateAt(stats: BlockStatsByHeight, height: number): number | null {
  const recent = [...stats.values()].filter((b) => b.height <= height).sort((a, b) => b.height - a.height);
  if (recent.length === 0) {
    return null;
  }
  const window = recent.slice(0, referenceBlocks);
  const fees = window.reduce((sum, b) => sum + Number(b.totalFeeSats), 0);
  return fees / window.length / blockVbytes;
}

/** The blocks mined while the transaction waited whose lowest fee rate it met. */
export function blocksEligible(tx: MempoolTransaction, stats: BlockStatsByHeight, tip: number): number {
  let n = 0;
  for (const b of stats.values()) {
    if (b.height > tx.firstSeenHeight && b.height <= tip && b.minFeeRate <= tx.feeRate) {
      n++;
    }
  }
  return n;
}

/** (fee rate - F*) / F* * blocks waited. Null before any block with fees. */
export function scoreOf(tx: MempoolTransaction, fstar: number | null, tip: number): number | null {
  if (fstar === null || fstar <= 0) {
    return null;
  }
  return ((tx.feeRate - fstar) / fstar) * blocksWaited(tx, tip);
}

export function isAlarmed(tx: MempoolTransaction, fstar: number | null, tip: number): boolean {
  const score = scoreOf(tx, fstar, tip);
  return score !== null && score > alarmScore;
}

function firstSeen(tx: MempoolTransaction): Date {
  return new Date(Number(tx.firstSeen?.seconds ?? 0n) * 1000);
}

export function waitedMs(tx: MempoolTransaction, now: Date): number {
  return now.getTime() - firstSeen(tx).getTime();
}

const units: [string, number][] = [
  ['y', 365 * 86400],
  ['w', 7 * 86400],
  ['d', 86400],
  ['h', 3600],
  ['m', 60],
  ['s', 1],
];

/** A duration in its two largest units, such as "45s", "14m14s", "3h05m" or "5w". */
export function compactDuration(ms: number): string {
  const seconds = Math.floor(ms / 1000);
  if (seconds <= 0) {
    return '0s';
  }
  const i = units.findIndex(([, size]) => seconds >= size);
  const [name, size] = units[i];
  const head = `${Math.floor(seconds / size)}${name}`;
  if (i + 1 === units.length) {
    return head;
  }
  const [subName, subSize] = units[i + 1];
  const sub = Math.floor((seconds % size) / subSize);
  if (sub === 0) {
    return head;
  }
  const width = `${Math.floor(size / subSize) - 1}`.length;
  return `${head}${`${sub}`.padStart(width, '0')}${subName}`;
}

export type WatchSort = 'feeRate' | 'fee' | 'vsize' | 'firstSeen' | 'blocksWaited' | 'blocksEligible' | 'score' | 'timeWaited';

export type WatchContext = { fstar: number | null; eligible: Map<string, number>; tip: number; now: Date };

/** Orders by the sort key, then by fee rate high to low, then by txid. */
export function compareMempoolTx(
  sort: WatchSort,
  descending: boolean,
  ctx: WatchContext,
  a: MempoolTransaction,
  b: MempoolTransaction,
): number {
  const direction = (cmp: number) => (descending ? -cmp : cmp);
  const sign = (x: number, y: number) => (x < y ? -1 : x > y ? 1 : 0);
  let primary: number;
  switch (sort) {
    case 'feeRate':
      primary = direction(sign(a.feeRate, b.feeRate));
      break;
    case 'fee':
      primary = direction(sign(Number(a.feeSats), Number(b.feeSats)));
      break;
    case 'vsize':
      primary = direction(sign(a.vsize, b.vsize));
      break;
    case 'firstSeen':
      primary = direction(sign(firstSeen(a).getTime(), firstSeen(b).getTime()));
      break;
    case 'blocksWaited':
      primary = direction(sign(blocksWaited(a, ctx.tip), blocksWaited(b, ctx.tip)));
      break;
    case 'blocksEligible':
      primary = direction(sign(ctx.eligible.get(a.txid) ?? 0, ctx.eligible.get(b.txid) ?? 0));
      break;
    case 'timeWaited':
      primary = direction(sign(waitedMs(a, ctx.now), waitedMs(b, ctx.now)));
      break;
    case 'score': {
      const sa = scoreOf(a, ctx.fstar, ctx.tip);
      const sb = scoreOf(b, ctx.fstar, ctx.tip);
      primary = sa === null || sb === null ? 0 : direction(sign(sa, sb));
      break;
    }
  }
  if (primary !== 0) {
    return primary;
  }
  const byFeeRate = sign(b.feeRate, a.feeRate);
  return byFeeRate !== 0 ? byFeeRate : a.txid < b.txid ? -1 : a.txid > b.txid ? 1 : 0;
}

export function watchStatusText(status: GetMempoolWatchStatusResponse | undefined): string {
  if (!status) {
    return 'Loading…';
  }
  if (!status.enabled) {
    return 'Not watching';
  }
  if (status.error !== '') {
    return `Error: ${status.error}`;
  }
  if (!status.running) {
    return 'Starting…';
  }
  return `Watching at height ${status.tipHeight} · ${status.pendingCount} in the mempool`;
}

export function watchEmptyText(status: GetMempoolWatchStatusResponse | undefined, search: string): string {
  if (!status) {
    return 'Loading the mempool…';
  }
  if (!status.enabled) {
    return 'Start watching to record the mempool';
  }
  return search === '' ? 'The mempool is empty' : 'No transaction matches';
}

export function alarmText(count: number): string {
  return `Censorship alarm: ${count} pending ${count === 1 ? 'transaction scores' : 'transactions score'} above ${alarmScore}`;
}
