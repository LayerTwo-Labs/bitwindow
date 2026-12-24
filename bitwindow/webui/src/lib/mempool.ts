import type { EstimateSmartFeeResponse } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import type { GetStatsResponse } from '@/gen/mempool/v1/mempool_pb';

export type FeeBucket = { minFeeRate: number; maxFeeRate: number; txCount: number; totalVsize: number; totalFees: number };

export type FeeEstimate = { blocks: number; feeRate: number };

export type MempoolStats = {
  txCount: number;
  totalVsize: number;
  totalFees: number;
  medianFeeRate: number;
  feeBuckets: FeeBucket[];
};

export const bucketRanges: [number, number][] = [
  [0, 1],
  [1, 2],
  [2, 5],
  [5, 10],
  [10, 20],
  [20, 50],
  [50, 100],
  [100, Number.POSITIVE_INFINITY],
];

export const bucketEdges = bucketRanges.map(([min]) => min);

/** Core estimates 2 blocks at the least. */
export const confTargets = [2, 3, 6, 12, 24, 144];

/** The stats with the buckets that hold transactions. */
export function mempoolStats(res: GetStatsResponse): MempoolStats {
  const feeBuckets: FeeBucket[] = [];
  for (let i = 0; i < bucketRanges.length && i < res.buckets.length; i++) {
    const bucket = res.buckets[i];
    if (bucket.txCount > 0n) {
      feeBuckets.push({
        minFeeRate: bucketRanges[i][0],
        maxFeeRate: bucketRanges[i][1],
        txCount: Number(bucket.txCount),
        totalVsize: Number(bucket.vsize),
        totalFees: Number(bucket.feeSats),
      });
    }
  }
  return {
    txCount: Number(res.txCount),
    totalVsize: Number(res.vsize),
    totalFees: Number(res.feeSats),
    medianFeeRate: res.medianFeeRate,
    feeBuckets,
  };
}

export function bucketLabel(bucket: FeeBucket): string {
  return bucket.maxFeeRate === Number.POSITIVE_INFINITY
    ? `${Math.trunc(bucket.minFeeRate)}+`
    : `${Math.trunc(bucket.minFeeRate)}-${Math.trunc(bucket.maxFeeRate)}`;
}

/** The estimate in sat/vB, or null when the node has none. Core answers in BTC/kvB. */
export function feeEstimate(res: EstimateSmartFeeResponse): FeeEstimate | null {
  if (res.feeRate <= 0 || res.blocks <= 0n) {
    return null;
  }
  return { blocks: Number(res.blocks), feeRate: (res.feeRate * 100_000_000) / 1000 };
}

/** One estimate per target that Core answered, shortest first. Core can answer another target than the one asked. */
export function distinctTargets(estimates: (FeeEstimate | null)[]): FeeEstimate[] {
  const byTarget = new Map<number, FeeEstimate>();
  for (const e of estimates) {
    if (e && !byTarget.has(e.blocks)) {
      byTarget.set(e.blocks, e);
    }
  }
  return [...byTarget.values()].sort((a, b) => a.blocks - b.blocks);
}

function countText(n: number, unit: string): string {
  return `${n} ${unit}${n === 1 ? '' : 's'}`;
}

/** The expected time to confirm, at 10 minutes per block. */
export function estimateLabel(estimate: FeeEstimate): string {
  const minutes = estimate.blocks * 10;
  if (minutes < 60) {
    return `${minutes} minutes`;
  }
  if (minutes % 1440 === 0) {
    return countText(minutes / 1440, 'day');
  }
  const hours = countText(Math.floor(minutes / 60), 'hour');
  const rest = minutes % 60;
  return rest === 0 ? hours : `${hours} ${countText(rest, 'minute')}`;
}

/** A virtual size in vB, kvB or MvB. */
export function formatVsize(vbytes: number): string {
  if (vbytes < 1000) {
    return `${vbytes} vB`;
  }
  if (vbytes < 999_995) {
    return `${(vbytes / 1000).toFixed(2)} kvB`;
  }
  return `${(vbytes / 1_000_000).toFixed(2)} MvB`;
}

/** The bar color of a fee bucket, from green for a low fee to red for a high fee. */
export function bucketColorClass(minFeeRate: number): string {
  if (minFeeRate < 2) {
    return 'bg-positive';
  }
  if (minFeeRate < 5) {
    return 'bg-positive/70';
  }
  if (minFeeRate < 10) {
    return 'bg-accent/70';
  }
  if (minFeeRate < 20) {
    return 'bg-accent';
  }
  if (minFeeRate < 50) {
    return 'bg-negative/70';
  }
  return 'bg-negative';
}

/** "3 txs\n1.2 kB\n450 szats". */
export function bucketTooltip(bucket: FeeBucket, subunit: string): string {
  return `${bucket.txCount} txs\n${(bucket.totalVsize / 1000).toFixed(1)} kB\n${bucket.totalFees.toFixed(0)} ${subunit}`;
}
