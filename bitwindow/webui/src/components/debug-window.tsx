'use client';

import { ConnectError } from '@connectrpc/connect';
import { type ReactNode, useState } from 'react';
import { ConsoleView } from '@/components/console';
import { type Column, DataTable } from '@/components/data-table';
import { CopyValue, Tabs } from '@/components/explorer-parts';
import { SmallButton } from '@/components/settings-ui';
import { Button, Card, cx, DetailGroup, DetailLine, InlineError, SidePanel, StatusDot } from '@/components/ui';
import type { Peer } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  compactDuration,
  durationSeconds,
  peerConnectionType,
  peerDetails,
  peerNetwork,
  processStatus,
} from '@/lib/network';
import { useDebugInfo, useNetworkStatsOnce, usePeers } from '@/lib/network-queries';
import { usePhone } from '@/lib/phone';
import { useBinaries, useNetwork } from '@/lib/queries';

export const debugPath = '/debug';

function errorText(err: unknown): string {
  return ConnectError.from(err).rawMessage;
}

function TabCard({
  title,
  subtitle,
  end,
  className,
  children,
}: {
  title: string;
  subtitle: string;
  end?: ReactNode;
  className?: string;
  children: ReactNode;
}) {
  return (
    <Card className={cx('flex min-h-0 min-w-0 flex-col overflow-hidden', className)}>
      <div className="flex shrink-0 items-start gap-3 px-4 pt-[14px] pb-[10px]">
        <div className="flex min-w-0 flex-1 flex-col">
          <h2 className="text-[15px] font-semibold">{title}</h2>
          <p className="text-[12px] text-ink-2">{subtitle}</p>
        </div>
        {end}
      </div>
      {children}
    </Card>
  );
}

function InfoSection({ title, rows }: { title: string; rows: [string, string][] }) {
  return (
    <DetailGroup title={title}>
      {rows.map(([label, value]) => (
        <DetailLine key={label} label={label} value={value} />
      ))}
    </DetailGroup>
  );
}

const loadingText = 'Loading...';

function InformationTab() {
  const info = useDebugInfo();
  const symbol = useNetwork().ticker.symbol;
  const chain = info.data?.chain;
  const network = info.data?.network;
  const mempool = info.data?.mempool;
  const or = (v: string | undefined) => v ?? loadingText;
  return (
    <TabCard title="Debug Information" subtitle="General information about the node">
      <div className="flex min-h-0 flex-col gap-3 overflow-y-auto px-4 pb-4">
        {info.error && <InlineError>{`Could not read the node: ${errorText(info.error)}`}</InlineError>}
        <InfoSection
          title="General Info"
          rows={[
            ['Client version', or(network && `${network.version}`)],
            ['User Agent', or(network?.subversion)],
            ['Protocol Version', or(network && `${network.protocolVersion}`)],
          ]}
        />
        <InfoSection
          title="Network Info"
          rows={[
            ['Chain', or(chain?.chain)],
            ['Network Activity', network ? (network.networkActive ? 'Enabled' : 'Disabled') : loadingText],
          ]}
        />
        <InfoSection
          title="Blockchain Info"
          rows={[
            ['Current number of blocks', or(chain && `${chain.blocks}`)],
            ['Headers', or(chain && `${chain.headers}`)],
            ['Verification Progress', `${((chain?.verificationProgress ?? 0) * 100).toFixed(0)}%`],
            ['Difficulty', or(chain && `${chain.difficulty}`)],
            ['Size on Disk', `${chain?.sizeOnDisk ?? 0} bytes`],
            [
              'Last block time',
              chain && chain.time > 0n ? new Date(Number(chain.time) * 1000).toLocaleString() : loadingText,
            ],
          ]}
        />
        <InfoSection
          title="Mempool Info"
          rows={[
            ['Transaction Count', or(mempool && `${mempool.size}`)],
            ['Memory Usage', `${mempool?.usage ?? 0} bytes`],
            ['Total Fee', `${mempool?.totalFee ?? 0} ${symbol}`],
            ['Min Relay Fee', `${mempool?.minRelayTxFee ?? 0} ${symbol}`],
          ]}
        />
      </div>
    </TabCard>
  );
}

function ProcessesTab() {
  const binaries = useBinaries();
  const phone = usePhone();
  const all: (Column<BinaryStatusMsg> & { phone?: boolean })[] = [
    {
      key: 'name',
      label: 'Name',
      width: 'minmax(120px,1fr)',
      cell: (b) => b.displayName || b.name,
      sort: (b) => b.displayName || b.name,
      phone: true,
    },
    { key: 'port', label: 'Port', width: '80px', cell: (b) => (b.port > 0 ? `${b.port}` : '-'), sort: (b) => b.port },
    { key: 'pid', label: 'PID', width: '80px', cell: (b) => (b.pid > 0 ? `${b.pid}` : '-'), sort: (b) => b.pid },
    {
      key: 'status',
      label: 'Status',
      width: '130px',
      phone: true,
      sort: (b) => processStatus(b).label,
      cell: (b) => {
        const s = processStatus(b);
        return (
          <span className="flex items-center gap-1.5">
            <StatusDot tone={s.tone} />
            {s.label}
          </span>
        );
      },
    },
  ];
  return (
    <TabCard title="Binaries" subtitle="Managed by orchestrator" className="flex-1">
      {binaries.error && (
        <div className="px-4 pb-2">
          <InlineError>{errorText(binaries.error)}</InlineError>
        </div>
      )}
      <div className="flex min-h-0 flex-1 flex-col px-2 pb-2">
        <DataTable
          label="Processes"
          columns={phone ? all.filter((c) => c.phone) : all}
          rows={binaries.data ?? []}
          rowId={(b) => b.name}
          empty={binaries.isPending ? loadingText : 'No processes running'}
          fit
        />
      </div>
    </TabCard>
  );
}

function NetworkTab() {
  const read = useNetworkStatsOnce();
  const stats = read.data;
  const refresh = (
    <SmallButton variant="secondary" busy={read.isFetching} onClick={() => void read.refetch()}>
      Refresh
    </SmallButton>
  );
  if (read.isPending) {
    return (
      <TabCard title="Network Statistics" subtitle="Bitcoin network and node statistics">
        <div className="p-10 text-center text-[13px] text-ink-2">{loadingText}</div>
      </TabCard>
    );
  }
  if (!stats) {
    return (
      <TabCard title="Network Statistics" subtitle="Bitcoin network and node statistics">
        <div className="flex flex-col items-center gap-4 p-10 text-center">
          <span className="text-[13px] text-ink-2">Failed to load network statistics</span>
          {read.error && <InlineError>{errorText(read.error)}</InlineError>}
          <Button variant="secondary" busy={read.isFetching} onClick={() => void read.refetch()}>
            Retry
          </Button>
        </div>
      </TabCard>
    );
  }
  return (
    <TabCard title="Network Statistics" subtitle="Bitcoin network and node statistics" end={refresh}>
      <div className="flex min-h-0 flex-col gap-3 overflow-y-auto px-4 pb-4">
        {read.error && <InlineError>{`Could not refresh: ${errorText(read.error)}`}</InlineError>}
        <InfoSection
          title="Connection Status"
          rows={[
            ['Connected Peers', `${stats.peerCount}`],
            ['Inbound Connections', `${stats.connectionsIn}`],
            ['Outbound Connections', `${stats.connectionsOut}`],
          ]}
        />
        <InfoSection
          title="Block Information"
          rows={[
            ['Current Height', `${stats.blockHeight}`],
            ['Average Block Time', compactDuration(stats.avgBlockTime)],
            ['Difficulty', stats.difficulty.toFixed(2)],
          ]}
        />
        <InfoSection
          title="Network Activity"
          rows={[
            ['Total Bytes Received', `${stats.totalBytesReceived} bytes`],
            ['Total Bytes Sent', `${stats.totalBytesSent} bytes`],
            ['Network Version', `${stats.networkVersion}`],
          ]}
        />
        {stats.bitcoindBandwidth && (
          <InfoSection
            title={`Bitcoind Process (PID ${stats.bitcoindBandwidth.pid})`}
            rows={[['Connections', `${stats.bitcoindBandwidth.connectionCount}`]]}
          />
        )}
        {stats.enforcerBandwidth && (
          <InfoSection
            title={`Enforcer Process (PID ${stats.enforcerBandwidth.pid})`}
            rows={[['Connections', `${stats.enforcerBandwidth.connectionCount}`]]}
          />
        )}
      </div>
    </TabCard>
  );
}

function PeerPanel({ peer, onClose }: { peer: Peer; onClose: () => void }) {
  return (
    <SidePanel title="Peer Details" onClose={onClose}>
      <span className="text-[12px] text-ink-2">Full details about the peer</span>
      {peerDetails(peer).map((g) => (
        <InfoSection key={g.title} title={g.title} rows={g.rows} />
      ))}
    </SidePanel>
  );
}

function PeersTab() {
  const { peers, error, loading } = usePeers();
  const phone = usePhone();
  const [selected, setSelected] = useState<number | null>(null);
  const peer = peers.find((p) => p.id === selected);
  const all: (Column<Peer> & { phone?: boolean })[] = [
    { key: 'id', label: 'ID', width: '48px', cell: (p) => `${p.id}`, phone: true },
    {
      key: 'addr',
      label: 'Address',
      width: 'minmax(140px,1fr)',
      cell: (p) => <span title={p.addr}>{p.addr}</span>,
      phone: true,
    },
    { key: 'network', label: 'Network', width: '80px', cell: peerNetwork },
    {
      key: 'version',
      label: 'Version',
      width: 'minmax(120px,1fr)',
      cell: (p) => <span title={p.subver}>{p.subver}</span>,
    },
    { key: 'connection', label: 'Connection', width: '140px', cell: peerConnectionType },
    {
      key: 'ping',
      label: 'Ping',
      width: '72px',
      right: true,
      phone: true,
      cell: (p) => `${durationSeconds(p.pingTime).toFixed(3)}s`,
    },
  ];
  const table = (
    <TabCard title="Peer Information" subtitle="Connected peers and their details" className="flex-1">
      {error && (
        <div className="px-4 pb-2">
          <InlineError>{error}</InlineError>
        </div>
      )}
      <div className="flex min-h-0 flex-1 flex-col px-2 pb-2">
        <DataTable
          label="Peers"
          columns={phone ? all.filter((c) => c.phone) : all}
          rows={peers}
          rowId={(p) => `${p.id}`}
          empty={loading ? loadingText : 'No peers connected'}
          selected={peer ? `${peer.id}` : null}
          onSelect={(p) => setSelected(p.id === selected ? null : p.id)}
          fit
        />
      </div>
    </TabCard>
  );
  const panel = peer ? <PeerPanel peer={peer} onClose={() => setSelected(null)} /> : null;
  if (phone) {
    return panel ?? table;
  }
  return (
    <div className="flex min-h-0 flex-1 gap-3">
      {table}
      {panel}
    </div>
  );
}

function BinariesTab() {
  const binaries = useBinaries();
  const phone = usePhone();
  const all: (Column<BinaryStatusMsg> & { phone?: boolean })[] = [
    { key: 'name', label: 'Name', width: 'minmax(110px,1fr)', cell: (b) => b.displayName || b.name, phone: true },
    { key: 'version', label: 'Version', width: 'minmax(90px,1fr)', cell: (b) => b.version || '-' },
    { key: 'status', label: 'Status', width: '120px', cell: (b) => (b.downloaded ? 'Downloaded' : 'Not downloaded') },
    {
      key: 'hash',
      label: 'SHA256 Hash',
      width: 'minmax(120px,2fr)',
      phone: true,
      cell: (b) =>
        b.sha256 ? <CopyValue text={b.sha256} value={b.sha256} className="min-h-8 w-full" /> : '-',
    },
  ];
  return (
    <TabCard title="Binary Hashes" subtitle="SHA256 hashes of downloaded binaries for verification." className="flex-1">
      {binaries.error && (
        <div className="px-4 pb-2">
          <InlineError>{errorText(binaries.error)}</InlineError>
        </div>
      )}
      <div className="flex min-h-0 flex-1 flex-col px-2 pb-2">
        <DataTable
          label="Binary hashes"
          columns={phone ? all.filter((c) => c.phone) : all}
          rows={binaries.data ?? []}
          rowId={(b) => b.name}
          empty={binaries.isPending ? loadingText : 'No binaries configured'}
          fit
        />
      </div>
    </TabCard>
  );
}

/** The Debug Window: node info, processes, console, network stats, peers and binary hashes. */
export function DebugWindowPage() {
  return (
    <Tabs
      className="min-h-[480px] flex-1"
      tabs={[
        { label: 'Information', content: <InformationTab /> },
        { label: 'Processes', content: <ProcessesTab /> },
        {
          label: 'Console',
          content: (
            <Card className="flex min-h-0 flex-1 flex-col overflow-hidden">
              <ConsoleView />
            </Card>
          ),
        },
        { label: 'Network', content: <NetworkTab /> },
        { label: 'Peers', content: <PeersTab /> },
        { label: 'Binaries', content: <BinariesTab /> },
      ]}
    />
  );
}
