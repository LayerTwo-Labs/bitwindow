'use client';

import { useRouter } from 'next/navigation';
import { type PointerEvent, type ReactNode, useEffect, useRef, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { SignalIcon } from '@/components/icons';
import { SmallButton } from '@/components/settings-ui';
import { Button, Card, cx, DetailGroup, DetailLine, InlineError } from '@/components/ui';
import type { Peer } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import type { GetNetworkStatsResponse } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  type BandwidthSample,
  compactDuration,
  durationMicros,
  formatBandwidth,
  formatBytes,
  formatHashrate,
  formatPing,
  graphMaxY,
  peerConnectedFor,
  peerCountText,
  type PeerSortKey,
  peerSortValue,
  sampleMs,
} from '@/lib/network';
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

function Group({ title, rows }: { title: string; rows: [string, string][] }) {
  return (
    <DetailGroup title={title}>
      {rows.map(([label, value]) => (
        <DetailLine key={label} label={label} value={value} />
      ))}
    </DetailGroup>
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
const graphSeries: Series[] = [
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

function BandwidthGraph({ history }: { history: BandwidthSample[] }) {
  return (
    <section className="flex flex-col gap-3 rounded-card border border-line p-4">
      <div className="flex items-center gap-2">
        <h3 className="min-w-0 flex-1 text-[13px] font-semibold">Bandwidth Graph</h3>
        <span className="text-[12px] text-ink-2">{`Last ${compactDuration((history.length * sampleMs) / 1000)}`}</span>
      </div>
      <BandwidthChart history={history} series={graphSeries} className="h-[150px] sm:h-[200px]" />
      <Legend items={graphSeries.map(({ label, color }) => ({ label, color }))} end={refreshText} />
    </section>
  );
}

function statsGroups(stats: GetNetworkStatsResponse) {
  const bitcoind = stats.bitcoindBandwidth;
  const enforcer = stats.enforcerBandwidth;
  const blockchain: [string, string][] = [
    ['Block Height', `${stats.blockHeight}`],
    ['Average Block Time', compactDuration(stats.avgBlockTime)],
    ['Difficulty', stats.difficulty > 0 ? `${stats.difficulty}` : 'N/A'],
    ['Network Hashrate', stats.networkHashrate > 0 ? formatHashrate(stats.networkHashrate) : 'N/A'],
  ];
  const network: [string, string][] = [
    ['Total Peers', `${stats.peerCount}`],
    ['Inbound Connections', `${stats.connectionsIn}`],
    ['Outbound Connections', `${stats.connectionsOut}`],
    ['Network Version', stats.networkVersion > 0 ? `${stats.networkVersion}` : 'N/A'],
    ...(stats.subversion ? [['Subversion', stats.subversion] as [string, string]] : []),
  ];
  const transfer: [string, string][] = [
    ['Total Received', stats.totalBytesReceived > 0n ? formatBytes(Number(stats.totalBytesReceived)) : 'N/A'],
    ['Total Sent', stats.totalBytesSent > 0n ? formatBytes(Number(stats.totalBytesSent)) : 'N/A'],
  ];
  const processes: [string, string][] = [
    ...(bitcoind
      ? ([
          ['bitcoind PID', `${bitcoind.pid}`],
          ['bitcoind Connections', `${bitcoind.connectionCount}`],
        ] as [string, string][])
      : []),
    ...(enforcer
      ? ([
          ['enforcer PID', `${enforcer.pid}`],
          ['enforcer Connections', `${enforcer.connectionCount}`],
        ] as [string, string][])
      : []),
  ];
  return { blockchain, network, transfer, processes };
}

/** Network Statistics: the chain, the connections, the traffic and a bandwidth graph, read every 5 s. */
export function NetworkStatisticsPage() {
  const { stats, history, error, refetch } = useNetworkStats();
  const phone = usePhone();
  let body: ReactNode;
  if (error) {
    body = (
      <div className="flex flex-col items-center gap-2 p-10 text-center">
        <span className="text-[15px] font-semibold">Error loading network statistics</span>
        <span className="text-[13px] break-words text-ink-2">{error}</span>
        <Button variant="secondary" className="mt-4" onClick={() => void refetch()}>
          Retry
        </Button>
      </div>
    );
  } else if (!stats) {
    body = <div className="p-10 text-center text-[13px] text-ink-2">Loading network statistics…</div>;
  } else {
    const g = statsGroups(stats);
    const graph = history.length > 1 ? <BandwidthGraph history={history} /> : null;
    const processes = g.processes.length > 0 ? <Group title="Processes" rows={g.processes} /> : null;
    body = phone ? (
      <div className="flex flex-col gap-3 px-4 pb-4">
        <Group title="Blockchain" rows={g.blockchain} />
        <Group title="Network" rows={g.network} />
        <Group title="Data Transfer" rows={g.transfer} />
        {graph}
        {processes}
        <span className="text-[12px] text-ink-2">{refreshText}</span>
      </div>
    ) : (
      <div className="flex flex-col gap-3 px-4 pb-4">
        <div className="grid grid-cols-2 items-start gap-3">
          <div className="flex flex-col gap-3">
            <Group title="Blockchain" rows={g.blockchain} />
            <Group title="Network" rows={g.network} />
          </div>
          <div className="flex flex-col gap-3">
            <Group title="Data Transfer" rows={g.transfer} />
            {processes}
          </div>
        </div>
        {graph ?? <span className="self-end text-[12px] text-ink-2">{refreshText}</span>}
      </div>
    );
  }
  return (
    <Card className="flex shrink-0 flex-col">
      <CardHeader title="Network Statistics" subtitle="Real-time Bitcoin network metrics with bandwidth graph" />
      {body}
    </Card>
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
