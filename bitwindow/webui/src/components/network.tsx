'use client';

import { useRouter } from 'next/navigation';
import { type PointerEvent, type ReactNode, useEffect, useRef, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { SignalIcon } from '@/components/icons';
import { barGroups, Bars } from '@/components/modern/bars';
import { ToolPage } from '@/components/modern/page';
import { Card as ModernCard, Button as ModernButton, CardError, plainError, SkeletonRows, SumRow } from '@/components/modern/parts';
import { SmallButton } from '@/components/settings-ui';
import { Card, cx, InlineError } from '@/components/ui';
import type { Peer } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import type { GetNetworkStatsResponse } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  type BandwidthSample,
  compactDuration,
  durationMicros,
  formatBandwidth,
  formatBytes,
  formatPing,
  graphMaxY,
  peerConnectedFor,
  peerCountText,
  type PeerSortKey,
  peerSortValue,
  sampleMs,
} from '@/lib/network';
import { formatDifficulty, networkHashrateText } from '@/lib/mining';
import { groupThousands } from '@/lib/format';
import { useNetworkStats, useNow, usePeerCount, usePeers } from '@/lib/network-queries';
import { usePhone } from '@/lib/phone';

export const networkPath = '/network';

function CardHeader({ title, subtitle, end }: { title: string; subtitle?: string; end?: ReactNode }) {
  return (
    <div className="flex shrink-0 items-start gap-3 px-4 pt-[14px] pb-[10px]">
      <div className="flex min-w-0 flex-1 flex-col">
        <h2 className="text-[15px] font-semibold">{title}</h2>
        {subtitle && <p className="text-[12px] text-ink-2">{subtitle}</p>}
      </div>
      {end}
    </div>
  );
}

const refreshText = 'Auto-refreshing every 5s';

type Series = { label: string; color: string; value: (s: BandwidthSample) => number };

/** A line graph of the receive and send rates. [axes] adds rate and age labels. [fill] shades the area under each line. */
export function BandwidthChart({
  history,
  series,
  axes = false,
  fill = false,
  className,
}: {
  history: BandwidthSample[];
  series: Series[];
  axes?: boolean;
  fill?: boolean;
  className?: string;
}) {
  const [hover, setHover] = useState<number | null>(null);
  const maxY = graphMaxY(history);
  const last = history.length - 1;
  const x = (i: number) => (last > 0 ? (i / last) * 100 : 0);
  const y = (v: number) => 100 - (v / maxY) * 100;
  const points = (s: Series) => history.map((h, i) => `${x(i)},${y(s.value(h))}`).join(' ');
  const move = (e: PointerEvent<SVGSVGElement>) => {
    const box = e.currentTarget.getBoundingClientRect();
    setHover(Math.round(((e.clientX - box.left) / box.width) * last));
  };
  const shown = hover !== null ? history[Math.min(Math.max(hover, 0), last)] : undefined;
  const ages = [0, 1, 2, 3, 4].map((n) => Math.round((last * n) / 4));
  return (
    <div className={cx('flex min-w-0 flex-col gap-1', className)}>
      <div className="h-4 truncate text-[12px] font-semibold" aria-live="polite">
        {shown &&
          series.map((s) => `${s.label === 'Received' ? 'RX' : 'TX'}: ${formatBandwidth(s.value(shown))}`).join(' · ')}
      </div>
      <div className="flex min-h-0 flex-1 gap-2">
        {axes && (
          <div className="flex w-[64px] shrink-0 flex-col justify-between text-right text-[12px] text-ink-2">
            {[4, 3, 2, 1, 0].map((n) => (
              <span key={n}>{formatBandwidth((maxY * n) / 4)}</span>
            ))}
          </div>
        )}
        <svg
          role="img"
          aria-label="Bandwidth graph"
          viewBox="0 0 100 100"
          preserveAspectRatio="none"
          className="min-h-0 min-w-0 flex-1 touch-none overflow-visible border-b border-line"
          onPointerMove={move}
          onPointerDown={move}
          onPointerLeave={() => setHover(null)}
        >
          {axes &&
            [1, 2, 3].map((n) => (
              <line
                key={n}
                x1="0"
                x2="100"
                y1={n * 25}
                y2={n * 25}
                className="stroke-sunken"
                strokeWidth="1"
                vectorEffect="non-scaling-stroke"
              />
            ))}
          {series.map((s) => (
            <g key={s.label}>
              {fill && history.length > 1 && (
                <polygon points={`0,100 ${points(s)} 100,100`} fill={s.color} fillOpacity="0.15" />
              )}
              <polyline
                points={points(s)}
                fill="none"
                stroke={s.color}
                strokeWidth="2"
                vectorEffect="non-scaling-stroke"
              />
            </g>
          ))}
          {shown && hover !== null && (
            <line
              x1={x(hover)}
              x2={x(hover)}
              y1="0"
              y2="100"
              className="stroke-ink-2"
              strokeWidth="1"
              vectorEffect="non-scaling-stroke"
            />
          )}
        </svg>
      </div>
      {axes && (
        <div className="flex justify-between pl-[72px] text-[12px] text-ink-2">
          {ages.map((i) => {
            const age = ((last - i) * sampleMs) / 1000;
            return <span key={i}>{age === 0 ? 'now' : `-${compactDuration(age)}`}</span>;
          })}
        </div>
      )}
    </div>
  );
}

const rx = 'var(--color-accent)';
const tx = 'var(--color-info)';
const _graphSeries: Series[] = [
  { label: 'Received', color: rx, value: (s) => s.rxRate },
  { label: 'Sent', color: tx, value: (s) => s.txRate },
];
const trafficSeries: Series[] = [
  { label: 'Received', color: 'var(--color-positive)', value: (s) => s.rxRate },
  { label: 'Sent', color: rx, value: (s) => s.txRate },
];

function Legend({ items, end }: { items: { label: string; color: string; value?: string }[]; end?: ReactNode }) {
  return (
    <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-[12px] text-ink-2">
      {items.map((i) => (
        <span key={i.label} className="flex items-center gap-1.5">
          <span className="h-[3px] w-3 rounded-full" style={{ background: i.color }} />
          {i.value ? `${i.label}:` : i.label}
          {i.value && <span className="font-semibold text-ink">{i.value}</span>}
        </span>
      ))}
      {end && <span className="ml-auto">{end}</span>}
    </div>
  );
}

const none = 'N/A';

/** A label and its value. Null leaves the row out. */
type Fact = readonly [string, string] | null;

function FactsCard({ title, facts }: { title: string; facts: Fact[] }) {
  return (
    <ModernCard title={title}>
      {facts.map((fact) => fact && <SumRow key={fact[0]} label={fact[0]} value={fact[1]} />)}
    </ModernCard>
  );
}

/** The traffic rate as bars, and the totals since the node started. */
function BandwidthCard({ stats, history }: { stats: GetNetworkStatsResponse; history: BandwidthSample[] }) {
  const rates = history.slice(1);
  const total = (bytes: bigint) => (bytes > 0n ? formatBytes(Number(bytes)) : none);
  const average = (group: BandwidthSample[], rate: (s: BandwidthSample) => number) =>
    group.reduce((sum, s) => sum + rate(s), 0) / group.length;
  const bars = barGroups(rates).map((group) => {
    const received = average(group, (s) => s.rxRate);
    const sent = average(group, (s) => s.txRate);
    return { value: received + sent, tip: `Received ${formatBandwidth(received, 1)}\nSent ${formatBandwidth(sent, 1)}` };
  });
  const first = history[0];
  const last = history.at(-1);
  return (
    <ModernCard
      title="Bandwidth"
      trailing={
        <span className="text-[14px] text-ink-2">
          {rates.length === 0 || !first || !last ? refreshText : `Last ${compactDuration((last.time - first.time) / 1000)}`}
        </span>
      }
    >
      {bars.length > 0 && (
        <div className="pt-2 pb-3">
          <Bars bars={bars} />
        </div>
      )}
      <SumRow label="Received" value={total(stats.totalBytesReceived)} />
      <SumRow label="Sent" value={total(stats.totalBytesSent)} />
    </ModernCard>
  );
}

const processText = (p: { pid: number; connectionCount: number }) => `PID ${p.pid} · ${p.connectionCount} connections`;

/** The Network Statistics page: the bandwidth, the chain, the peers and the processes. */
export function NetworkStatisticsPage() {
  const { stats, history, error, refetch } = useNetworkStats();
  const bitcoind = stats?.bitcoindBandwidth;
  const enforcer = stats?.enforcerBandwidth;
  return (
    <ToolPage title="Network Statistics">
      {error && (
        <ModernCard>
          <CardError error={`Error loading network statistics. ${plainError(error)}`} />
          <div className="w-fit pt-4">
            <ModernButton label="Retry" secondary onClick={() => void refetch()} />
          </div>
        </ModernCard>
      )}
      {!stats && !error && (
        <ModernCard>
          <SkeletonRows label="Loading network statistics" />
        </ModernCard>
      )}
      {stats && (
        <>
          <BandwidthCard stats={stats} history={history} />
          <FactsCard
            title="Blockchain"
            facts={[
              ['Block Height', groupThousands(stats.blockHeight)],
              ['Average Block Time', compactDuration(stats.avgBlockTime)],
              ['Difficulty', stats.difficulty > 0 ? formatDifficulty(stats.difficulty) : none],
              ['Network Hashrate', stats.networkHashrate > 0 ? networkHashrateText(stats.networkHashrate) : none],
            ]}
          />
          <FactsCard
            title="Network"
            facts={[
              ['Peers', `${stats.connectionsOut} out, ${stats.connectionsIn} in`],
              ['Network Version', stats.networkVersion > 0 ? `${stats.networkVersion}` : none],
              stats.subversion ? ['Subversion', stats.subversion] : null,
            ]}
          />
          {(bitcoind || enforcer) && (
            <FactsCard
              title="Processes"
              facts={[bitcoind ? ['Bitcoin Core', processText(bitcoind)] : null, enforcer ? ['Enforcer', processText(enforcer)] : null]}
            />
          )}
        </>
      )}
    </ToolPage>
  );
}

function StatItem({ label, value, subtitle }: { label: string; value: string; subtitle?: string }) {
  return (
    <div className="flex min-w-0 flex-col">
      <span className="text-[12px] text-ink-2">{label}</span>
      <span className="mt-1 truncate text-[15px] font-medium">{value}</span>
      {subtitle && <span className="truncate text-[12px] text-ink-2">{subtitle}</span>}
    </div>
  );
}

function totalText(bytes: bigint): string {
  return `${formatBytes(Number(bytes), 1)} total`;
}

/** The Network Stats widget: peers, height, rates and the node processes. */
export function NetworkStatsCard({ className }: { className?: string }) {
  const router = useRouter();
  const { stats, rxRate, txRate, error } = useNetworkStats();
  const rows: [string, string, string?][][] = stats
    ? [
        [
          ['Peers', `${stats.peerCount}`, `${stats.connectionsIn} in / ${stats.connectionsOut} out`],
          ['Block Height', `${stats.blockHeight}`],
        ],
        [
          ['Download', formatBandwidth(rxRate), totalText(stats.totalBytesReceived)],
          ['Upload', formatBandwidth(txRate), totalText(stats.totalBytesSent)],
        ],
        ...(stats.bitcoindBandwidth
          ? [
              [
                ['bitcoind', `${stats.bitcoindBandwidth.connectionCount} conn`, `PID ${stats.bitcoindBandwidth.pid}`],
                ...(stats.enforcerBandwidth
                  ? [
                      [
                        'enforcer',
                        `${stats.enforcerBandwidth.connectionCount} conn`,
                        `PID ${stats.enforcerBandwidth.pid}`,
                      ] as [string, string, string],
                    ]
                  : []),
              ] as [string, string, string?][],
            ]
          : []),
      ]
    : [];
  return (
    <Card className={cx('flex min-w-0 flex-col', className)}>
      <CardHeader
        title="Network Stats"
        subtitle="Connection summary"
        end={
          <SmallButton variant="secondary" onClick={() => router.push(networkPath)}>
            Details
          </SmallButton>
        }
      />
      <div className="flex flex-col px-4 pb-3">
        {error && <InlineError>{error}</InlineError>}
        {!stats && !error && (
          <div className="flex h-[150px] items-center justify-center text-[13px] text-ink-2">
            Loading network stats...
          </div>
        )}
        {rows.map((items) => (
          <div key={items[0][0]} className="grid grid-cols-2 gap-3 border-b border-sunken py-3">
            {items.map(([label, value, subtitle]) => (
              <StatItem key={label} label={label} value={value} subtitle={subtitle} />
            ))}
          </div>
        ))}
      </div>
    </Card>
  );
}

/** The Network Traffic widget: the receive and send rates over the last 5 minutes. */
export function NetworkTrafficCard({ className }: { className?: string }) {
  const { history, rxRate, txRate, error } = useNetworkStats();
  return (
    <Card className={cx('flex min-w-0 flex-col', className)}>
      <CardHeader title="Network Traffic" subtitle="Bandwidth over time" />
      <div className="flex flex-col gap-3 px-4 pb-4">
        {error && <InlineError>{error}</InlineError>}
        {history.length > 1 ? (
          <>
            <Legend
              items={[
                { label: 'Received', color: trafficSeries[0].color, value: formatBandwidth(rxRate) },
                { label: 'Sent', color: trafficSeries[1].color, value: formatBandwidth(txRate) },
              ]}
            />
            <BandwidthChart history={history} series={trafficSeries} axes fill className="h-[220px]" />
          </>
        ) : (
          !error && (
            <div className="flex h-[200px] flex-col items-center justify-center gap-2 text-[13px] text-ink-2">
              <SignalIcon size={28} />
              Collecting network data...
            </div>
          )
        )}
      </div>
    </Card>
  );
}

const pingOf = (p: Peer) => formatPing(durationMicros(p.pingTime));

/** The Connected Peers widget: a sortable table of the peers of Bitcoin Core. */
export function PeersCard({ className }: { className?: string }) {
  const { peers, error, loading } = usePeers();
  const phone = usePhone();
  const now = useNow();
  const sort = (key: PeerSortKey) => (p: Peer) => peerSortValue(p, key);
  const all: (Column<Peer> & { phone?: boolean })[] = [
    {
      key: 'addr',
      label: 'Address',
      width: phone ? 'minmax(0,1fr)' : 'minmax(140px,1fr)',
      cell: (p) => <span title={p.addr}>{p.addr}</span>,
      sort: sort('addr'),
      phone: true,
    },
    {
      key: 'direction',
      label: 'Direction',
      width: '90px',
      cell: (p) => (p.inbound ? 'Inbound' : 'Outbound'),
      sort: sort('direction'),
    },
    { key: 'ping', label: 'Ping', width: '80px', cell: pingOf, sort: sort('ping'), right: true },
    {
      key: 'sent',
      label: 'Sent',
      width: '90px',
      cell: (p) => formatBytes(Number(p.bytesSent), 1),
      sort: sort('sent'),
      right: true,
    },
    {
      key: 'recv',
      label: 'Received',
      width: phone ? '72px' : '88px',
      cell: (p) => formatBytes(Number(p.bytesReceived), 1),
      sort: sort('recv'),
      right: true,
      phone: true,
    },
    {
      key: 'conntime',
      label: 'Connected',
      width: phone ? '76px' : '88px',
      cell: (p) => peerConnectedFor(p, now),
      sort: sort('conntime'),
      right: true,
      phone: true,
    },
  ];
  const columns = phone ? all.filter((c) => c.phone) : all;
  return (
    <Card className={cx('flex min-h-0 min-w-0 flex-col overflow-hidden', className)}>
      <CardHeader title="Connected Peers" subtitle={`${peerCountText(peers.length)} connected`} />
      {error && (
        <div className="px-4 pb-2">
          <InlineError>{error}</InlineError>
        </div>
      )}
      {peers.length === 0 && !error ? (
        <div className="flex h-[200px] flex-col items-center justify-center gap-2 text-[13px] text-ink-2">
          <SignalIcon size={28} />
          {loading ? 'Loading peers…' : 'No peers connected'}
        </div>
      ) : (
        <div className="flex h-[300px] min-h-0 flex-col px-2 pb-2">
          <DataTable
            label="Connected peers"
            columns={columns}
            rows={peers}
            rowId={(p) => `${p.id}`}
            empty="No peers connected"
            initialSort={{ column: 'addr', ascending: true }}
            fit
          />
        </div>
      )}
    </Card>
  );
}

/** "N peers" in the status bar. A click lists the peers. */
export function PeerCount() {
  const count = usePeerCount();
  const [open, setOpen] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) {
      return;
    }
    const close = (e: MouseEvent) => {
      if (!box.current?.contains(e.target as Node)) {
        setOpen(false);
      }
    };
    document.addEventListener('mousedown', close);
    return () => document.removeEventListener('mousedown', close);
  }, [open]);
  if (count === null) {
    return null;
  }
  return (
    <div ref={box} className="relative flex shrink-0 items-center">
      <button
        type="button"
        aria-expanded={open}
        onClick={() => setOpen(!open)}
        className="flex h-8 items-center px-1 whitespace-nowrap hover:text-ink"
      >
        {peerCountText(count)}
      </button>
      {open && <PeerList />}
    </div>
  );
}

function PeerList() {
  const { peers, error, loading } = usePeers();
  return (
    <div
      role="dialog"
      aria-label="Peers"
      className="fixed right-2 bottom-9 z-30 flex max-h-[50vh] w-[min(320px,calc(100vw-16px))] flex-col gap-1 overflow-y-auto rounded-card border border-line bg-surface p-3 text-[12px] text-ink shadow-[0_4px_16px_rgba(0,0,0,0.08)]"
    >
      {error && <InlineError>{error}</InlineError>}
      {!error && peers.length === 0 && (
        <span className="text-ink-2">{loading ? 'Loading peers…' : 'No peers connected'}</span>
      )}
      {peers.map((p) => (
        <span key={p.id} className="break-all">{`Peer id=${p.id} addr=${p.addr}`}</span>
      ))}
    </div>
  );
}
