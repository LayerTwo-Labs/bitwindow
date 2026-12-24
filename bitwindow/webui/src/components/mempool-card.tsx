'use client';

import { useQuery } from '@tanstack/react-query';
import { type ReactNode, useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { useMoney } from '@/components/news-parts';
import { Card, cx, InlineError } from '@/components/ui';
import { BitcoinService } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { MempoolService } from '@/gen/mempool/v1/mempool_pb';
import {
  bucketColorClass,
  bucketEdges,
  bucketLabel,
  bucketTooltip,
  confTargets,
  distinctTargets,
  estimateLabel,
  type FeeBucket,
  type FeeEstimate,
  feeEstimate,
  formatVsize,
  type MempoolStats,
  mempoolStats,
} from '@/lib/mempool';
import { usePhone } from '@/lib/phone';
import { useClient } from '@/lib/rpc';
import { useStream } from '@/lib/stream';

const estimateInterval = 10_000;
const unreadFigure = '—';

/** The mempool stats from the stream, and the fee estimates of Core, read every 10 seconds. */
export function useMempool() {
  const mempool = useClient(MempoolService);
  const bitcoin = useClient(BitcoinService);
  const [stats, setStats] = useState<MempoolStats | null>(null);
  const statsError = useStream(
    (signal) => mempool.watchStats({ bucketEdges }, { signal }),
    (frame) => {
      if (!frame.heartbeat && frame.stats) {
        setStats(mempoolStats(frame.stats));
      }
    },
  );
  const estimates = useQuery({
    queryKey: ['mempool', 'estimates'],
    queryFn: async () =>
      distinctTargets(
        (await Promise.all(confTargets.map((t) => bitcoin.estimateSmartFee({ confTarget: BigInt(t) })))).map(feeEstimate),
      ),
    refetchInterval: estimateInterval,
    retry: false,
  });
  return {
    stats,
    statsError,
    estimates: estimates.error ? [] : (estimates.data ?? null),
    estimatesError: estimates.error ? errorText(estimates.error) : null,
  };
}

/** The size of the mempool, its fees by fee rate and the fee estimates. */
export function MempoolCard({ className }: { className?: string }) {
  const { stats, statsError, estimates, estimatesError } = useMempool();
  const phone = usePhone();
  const ref = useRef<HTMLDivElement>(null);
  const [wide, setWide] = useState(true);
  useEffect(() => {
    const el = ref.current;
    if (!el) {
      return;
    }
    const observer = new ResizeObserver(() => setWide(el.clientWidth > 600));
    observer.observe(el);
    return () => observer.disconnect();
  }, []);
  const shownEstimatesError = statsError === null ? estimatesError : null;
  return (
    <Card className={cx('flex min-w-0 flex-col gap-4 p-4', className)}>
      <h2 className="text-[15px] font-semibold">Mempool</h2>
      {statsError && <InlineError>{`Could not read the mempool: ${statsError}`}</InlineError>}
      <div ref={ref} className="flex min-w-0 flex-col gap-4">
        <MempoolStatsRow stats={stats} phone={phone} />
        {wide ? (
          <div className="grid h-[200px] grid-cols-3 gap-4">
            <FeeDistributionChart buckets={stats?.feeBuckets ?? null} className="col-span-2" />
            <FeeEstimatesPanel estimates={stats ? estimates : null} error={shownEstimatesError} />
          </div>
        ) : (
          <>
            <FeeDistributionChart buckets={stats?.feeBuckets ?? null} className="h-[150px]" />
            <FeeEstimatesPanel estimates={stats ? estimates : null} error={shownEstimatesError} className="h-[150px]" />
          </>
        )}
      </div>
    </Card>
  );
}

function MempoolStatsRow({ stats, phone }: { stats: MempoolStats | null; phone: boolean }) {
  const { ticker, coin } = useMoney();
  const rows: [string, string][] = [
    ['Transactions', stats ? `${stats.txCount}` : unreadFigure],
    ['Size', stats ? formatVsize(stats.totalVsize) : unreadFigure],
    ['Median Fee', stats ? `${stats.medianFeeRate.toFixed(1)} ${ticker.subunitSingular}/vB` : unreadFigure],
    ['Total Fees', stats ? coin(stats.totalFees) : unreadFigure],
  ];
  if (phone) {
    return (
      <div className="flex flex-col gap-2">
        {rows.map(([label, value]) => (
          <div key={label} className="flex items-center gap-2 text-[12px]">
            <span className="min-w-0 flex-1 truncate text-ink-2">{label}</span>
            <span>{value}</span>
          </div>
        ))}
      </div>
    );
  }
  return (
    <div className="flex flex-wrap gap-x-4 gap-y-2">
      {rows.map(([label, value]) => (
        <div key={label} className="flex flex-col gap-0.5 rounded-card bg-chip px-3 py-2">
          <span className="text-[12px] text-ink-2">{label}</span>
          <span className="text-[13px]">{value}</span>
        </div>
      ))}
    </div>
  );
}

function FeeDistributionChart({ buckets, className }: { buckets: FeeBucket[] | null; className?: string }) {
  const { ticker } = useMoney();
  const [shown, setShown] = useState<string | null>(null);
  if (buckets === null || buckets.length === 0) {
    return (
      <div className={cx('flex items-center justify-center rounded-card bg-chip', className)}>
        {buckets !== null && <span className="text-[12px] text-ink-2">No mempool data</span>}
      </div>
    );
  }
  const most = Math.max(...buckets.map((b) => b.totalVsize));
  const tip = buckets.find((b) => bucketLabel(b) === shown);
  return (
    <div className={cx('flex min-w-0 flex-col gap-2 rounded-card bg-chip p-3', className)}>
      <div className="flex items-center gap-2 text-[12px] text-ink-2">
        <span className="min-w-0 flex-1 truncate">{`Fee Distribution (${ticker.subunitSingular}/vB)`}</span>
        {tip && <span className="shrink-0 whitespace-nowrap text-ink">{bucketTooltip(tip, ticker.subunit).replaceAll('\n', ' · ')}</span>}
      </div>
      <div className="flex min-h-0 flex-1 items-end justify-evenly">
        {buckets.map((b) => {
          const label = bucketLabel(b);
          return (
            <button
              key={label}
              type="button"
              aria-label={`${label}: ${bucketTooltip(b, ticker.subunit).replaceAll('\n', ', ')}`}
              title={bucketTooltip(b, ticker.subunit)}
              onClick={() => setShown(shown === label ? null : label)}
              onMouseEnter={() => setShown(label)}
              onMouseLeave={() => setShown(null)}
              className="flex h-full min-w-0 flex-1 flex-col items-stretch justify-end px-0.5"
            >
              <span
                className={cx('rounded-t-[4px] transition-[height] duration-300', bucketColorClass(b.minFeeRate))}
                style={{ height: Math.max(4, most > 0 ? (b.totalVsize / most) * 100 : 0) }}
              />
              <span className="mt-1 truncate text-center text-[12px] text-ink-2">{label}</span>
            </button>
          );
        })}
      </div>
    </div>
  );
}

function FeeEstimatesPanel({
  estimates,
  error,
  className,
}: {
  estimates: FeeEstimate[] | null;
  error: string | null;
  className?: string;
}) {
  const { ticker } = useMoney();
  let body: ReactNode = null;
  if (error) {
    body = <div className="m-auto text-center text-[12px] text-negative">{`Could not read the fee estimates: ${error}`}</div>;
  } else if (estimates !== null && estimates.length === 0) {
    body = <div className="m-auto text-[12px] text-ink-2">No estimates available</div>;
  } else if (estimates !== null) {
    body = (
      <div className="flex min-h-0 flex-col gap-1 overflow-y-auto">
        {estimates.map((e) => (
          <div key={e.blocks} className="flex items-center gap-2 text-[12px]">
            <span className="min-w-0 flex-1 truncate text-ink-2">{estimateLabel(e)}</span>
            <span>{`${e.feeRate.toFixed(1)} ${ticker.subunitSingular}/vB`}</span>
          </div>
        ))}
      </div>
    );
  }
  return (
    <div className={cx('flex min-w-0 flex-col gap-2 rounded-card bg-chip p-3', className)}>
      <span className="text-[12px] text-ink-2">Fee Estimates</span>
      {body}
    </div>
  );
}
