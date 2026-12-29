'use client';

import { ConnectError } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { ConsoleView } from '@/components/console';
import { ConsoleCard } from '@/components/modern/console';
import { CopyButton } from '@/components/modern/copy';
import { DebugCard, StateRow } from '@/components/modern/debug';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import {
  Amount,
  Card,
  CardError,
  GroupTitle,
  PillTabs,
  plainError,
  RoundButton,
  Row,
  SkeletonRows,
  ValueRow,
} from '@/components/modern/parts';
import { copyText } from '@/components/ui';
import type { Peer } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  binarySubtitle,
  type DebugSection,
  downloadText,
  networkSections,
  nodeSections,
  peerGroups,
  peerSubtitle,
  peerTop,
  pingText,
  readFailure,
} from '@/lib/debug';
import { useCoreSetup } from '@/lib/debug-queries';
import { processStatus } from '@/lib/network';
import { networkKeys, useDebugInfo, useNetworkStatsOnce, usePeers } from '@/lib/network-queries';
import { useBinaries, useNetwork } from '@/lib/queries';

export const debugPath = '/debug';

const title = 'Debug';

const tabNames = ['Information', 'Processes', 'Console', 'Network', 'Peers', 'Binaries'] as const;
type Tab = (typeof tabNames)[number];
const tabList = tabNames.map((id) => ({ id, label: id }));

function errorText(err: unknown): string {
  return plainError(ConnectError.from(err).rawMessage);
}

/** A tab that reads a value, with a refresh button. A failed read keeps the last value. */
function ReadTab({
  tabs,
  error,
  loading,
  onRefresh,
  panel,
  phonePage,
  children,
}: {
  tabs: ReactNode;
  error: string | null;
  loading: boolean;
  onRefresh: () => void;
  panel?: ReactNode;
  phonePage?: boolean;
  children: ReactNode;
}) {
  return (
    <ToolPage
      title={title}
      tabs={tabs}
      panel={panel}
      phonePage={phonePage}
      actions={<RoundButton icon="refreshCw" label="Refresh" onClick={onRefresh} />}
    >
      {error && (
        <Card>
          <CardError error={error} />
        </Card>
      )}
      {loading && !error ? (
        <Card>
          <SkeletonRows label="Loading" />
        </Card>
      ) : (
        children
      )}
    </ToolPage>
  );
}

function Cards({ sections }: { sections: DebugSection[] }) {
  return sections.map((section) => <DebugCard key={section.title} section={section} />);
}

function InformationTab({ tabs }: { tabs: ReactNode }) {
  const info = useDebugInfo();
  const core = useCoreSetup();
  const symbol = useNetwork().ticker.symbol;
  const failed = info.error ?? core.error;
  return (
    <ReadTab
      tabs={tabs}
      error={failed ? readFailure('Could not read the node information', errorText(failed)) : null}
      loading={info.isPending}
      onRefresh={() => {
        void info.refetch();
        void core.refetch();
      }}
    >
      {info.data && <Cards sections={nodeSections(info.data, core.data?.datadir ?? '', symbol)} />}
    </ReadTab>
  );
}

function NetworkTab({ tabs }: { tabs: ReactNode }) {
  const read = useNetworkStatsOnce();
  return (
    <ReadTab
      tabs={tabs}
      error={read.error ? readFailure('Failed to load network statistics', errorText(read.error)) : null}
      loading={read.isPending}
      onRefresh={() => void read.refetch()}
    >
      {read.data && <Cards sections={networkSections(read.data)} />}
    </ReadTab>
  );
}

function ProcessesTab({ tabs }: { tabs: ReactNode }) {
  const binaries = useBinaries();
  const core = useCoreSetup();
  return (
    <ToolPage title={title} tabs={tabs}>
      <ListCard
        title="Processes"
        error={binaries.error ? errorText(binaries.error) : null}
        loading={binaries.isPending ? 'Loading' : null}
        empty="No processes running"
      >
        {(binaries.data ?? []).map((b) => {
          const state = processStatus(b);
          return (
            <StateRow
              key={b.name}
              icon="iconTerminal"
              title={b.displayName || b.name}
              subtitle={`${b.name} · Port ${b.name === 'bitcoind' ? (core.data?.rpcPort ?? b.port) : b.port}`}
              state={state.label}
              tone={state.tone}
            />
          );
        })}
      </ListCard>
    </ToolPage>
  );
}

function PeerPanel({ peer, onClose }: { peer: Peer; onClose: () => void }) {
  return (
    <Panel title={`Peer ${peer.id}`} onClose={onClose}>
      {peerTop(peer).map(([label, value]) => (
        <ValueRow
          key={label}
          label={label}
          value={value}
          onClick={label === 'Address' ? () => void copyText(peer.addr) : undefined}
        />
      ))}
      {peerGroups(peer).map((group) => (
        <div key={group.title}>
          <GroupTitle>{group.title}</GroupTitle>
          {group.rows.map(([label, value]) => (
            <ValueRow key={label} label={label} value={value} />
          ))}
        </div>
      ))}
    </Panel>
  );
}

function PeersTab({ tabs }: { tabs: ReactNode }) {
  const { peers, error, loading } = usePeers();
  const queryClient = useQueryClient();
  const [selected, setSelected] = useState<number | null>(null);
  const peer = peers.find((p) => p.id === selected);
  return (
    <ReadTab
      tabs={tabs}
      error={error}
      loading={loading}
      onRefresh={() => void queryClient.invalidateQueries({ queryKey: networkKeys.peers })}
      panel={peer && <PeerPanel key={peer.id} peer={peer} onClose={() => setSelected(null)} />}
      phonePage
    >
      <ListCard title="Peers" empty="No peers connected">
        {peers.map((p) => (
          <Row
            key={p.id}
            icon="wifi"
            title={p.addr}
            subtitle={peerSubtitle(p)}
            trailing={<Amount value={pingText(p)} />}
            chevron
            onClick={() => setSelected(p.id === selected ? null : p.id)}
          />
        ))}
      </ListCard>
    </ReadTab>
  );
}

function BinaryPanel({ binary, onClose }: { binary: BinaryStatusMsg; onClose: () => void }) {
  const hash = binary.sha256;
  return (
    <Panel
      title={binary.displayName || binary.name}
      onClose={onClose}
      footer={hash ? <CopyButton text={hash} label="Copy Hash" /> : undefined}
    >
      <ValueRow label="Version" value={binary.version} />
      <ValueRow label="Status" value={downloadText(binary)} />
      <ValueRow label="Verified" value="-" />
      <ValueRow label="SHA256 Hash" value={hash || '-'} />
    </Panel>
  );
}

function BinariesTab({ tabs }: { tabs: ReactNode }) {
  const binaries = useBinaries();
  const [selected, setSelected] = useState<string | null>(null);
  const list = binaries.data ?? [];
  const binary = list.find((b) => b.name === selected);
  return (
    <ToolPage
      title={title}
      tabs={tabs}
      panel={binary && <BinaryPanel key={binary.name} binary={binary} onClose={() => setSelected(null)} />}
    >
      <ListCard
        title="Binary Hashes"
        error={binaries.error ? errorText(binaries.error) : null}
        loading={binaries.isPending ? 'Loading' : null}
        empty="No binaries configured"
      >
        {list.map((b) => (
          <Row
            key={b.name}
            icon="fileText"
            title={b.displayName || b.name}
            subtitle={binarySubtitle(b)}
            onClick={() => setSelected(b.name === selected ? null : b.name)}
          />
        ))}
      </ListCard>
    </ToolPage>
  );
}

/** The Debug page: the node, its processes, its console, its network, its peers and the binaries. */
export function DebugWindowPage() {
  const [tab, setTab] = useState<Tab>('Information');
  const tabs = <PillTabs tabs={tabList} selected={tab} onChange={setTab} onCard={false} />;
  switch (tab) {
    case 'Information':
      return <InformationTab tabs={tabs} />;
    case 'Processes':
      return <ProcessesTab tabs={tabs} />;
    case 'Console':
      return (
        <ToolPage title={title} tabs={tabs}>
          <ConsoleCard>
            <ConsoleView />
          </ConsoleCard>
        </ToolPage>
      );
    case 'Network':
      return <NetworkTab tabs={tabs} />;
    case 'Peers':
      return <PeersTab tabs={tabs} />;
    case 'Binaries':
      return <BinariesTab tabs={tabs} />;
  }
}
