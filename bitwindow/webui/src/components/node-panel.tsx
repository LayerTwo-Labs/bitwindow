'use client';

import { create } from '@bufbuild/protobuf';
import { useQuery } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { ChainIcon } from '@/components/chain-icon';
import { errorText } from '@/components/l1-overview';
import { Panel } from '@/components/modern/page';
import { Button, FactRow, GroupTitle, IconCircle, Row, Spinner } from '@/components/modern/parts';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { type BinaryStatusMsg, type ChainSync, ChainSyncSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { NodeMode } from '@/gen/walletmanager/v1/walletmanager_pb';
import { timeAgo } from '@/lib/format';
import { logsPath } from '@/lib/logs';
import { type Daemon, daemonLine, daemonMessage, daemonOf, daemonStatus, type NodeProgram, nodePrograms } from '@/lib/node';
import { usePeerCount } from '@/lib/network-queries';
import { useBinaries, useDownloadsStream, useNetwork, useNodeMode, useSync } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import { settingsPath } from '@/lib/settings';
import { binaryTypeOf, chainPath, chainTitle, nodeStatus, sidechainName } from '@/lib/sidechains';

const bitwindowKey = ['node', 'bitwindowd'];

/** The state of bitwindowd, read every 5 s while a panel shows it. */
function useBitwindowDaemon(): { daemon: Daemon; sync: ChainSync | undefined } {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const info = useQuery({
    queryKey: bitwindowKey,
    queryFn: () => bitwindowd.getSyncInfo({}),
    refetchInterval: 5000,
    retry: false,
  });
  const daemon: Daemon = {
    connected: info.isSuccess,
    initializing: info.isPending,
    stopping: false,
    connectionError: info.error ? errorText(info.error) : '',
    startupError: info.data?.startupMessage ?? '',
  };
  const tip = info.data ? Number(info.data.tipBlockHeight) : 0;
  const goal = info.data ? Number(info.data.headerHeight) : 0;
  return {
    daemon,
    sync:
      info.data && tip > 0
        ? create(ChainSyncSchema, { blocks: tip, headers: Math.max(tip, goal), time: info.data.tipBlockTime })
        : undefined,
  };
}

/** The node: the network, the programs that run, the connection and the other actions. */
export function NodeRows({ onProgram, onLeave }: { onProgram: (program: NodeProgram) => void; onLeave: () => void }) {
  const router = useRouter();
  const network = useNetwork();
  const mode = useNodeMode().data?.mode;
  const binaries = useBinaries().data ?? [];
  const sync = useSync().data;
  const downloads = useDownloadsStream();
  const peers = usePeerCount();
  const bitwindow = useBitwindowDaemon();
  const light = mode === NodeMode.LIGHT;
  const find = (name: string) => binaries.find((b) => b.name === name);
  const core = daemonOf(find('bitcoind'));
  const enforcer = find('enforcer');
  const chains = binaries.filter((b) => b.chainLayer === 2 && (b.connected || b.initializing));
  const go = (href: string) => {
    onLeave();
    router.push(href);
  };
  const lastBlock = sync?.mainchain && sync.mainchain.time > 0n ? new Date(Number(sync.mainchain.time) * 1000) : null;
  const download = (b: BinaryStatusMsg) => {
    const type = binaryTypeOf(b.name);
    return type === null ? undefined : downloads.get(type);
  };
  return (
    <>
      <Row icon="iconNetwork" title="Network" subtitle={network.name} onClick={() => go(settingsPath('network'))} />
      {mode !== undefined && (
        <Row
          icon="iconNetwork"
          title="Node Mode"
          subtitle={mode === NodeMode.LIGHT ? 'Light' : 'Full node'}
          onClick={() => go(settingsPath('node-mode'))}
        />
      )}
      <GroupTitle>Running</GroupTitle>
      <Row
        icon="layers"
        title="Bitcoin Core"
        subtitle={light ? `Remote · ${daemonLine(core, sync?.mainchain)}` : daemonLine(core, sync?.mainchain)}
        onClick={() => onProgram('core')}
      />
      {enforcer && (
        <Row
          icon="shield"
          title="Enforcer"
          subtitle={daemonLine(daemonOf(enforcer), sync?.enforcer)}
          onClick={() => onProgram('enforcer')}
        />
      )}
      <Row icon="boxes" title="BitWindow" subtitle={daemonLine(bitwindow.daemon, undefined)} onClick={() => onProgram('bitwindow')} />
      {chains.map((b) => {
        const status = nodeStatus(
          b,
          sync?.sidechains.find((c) => sidechainName(c.type) === b.name)?.sync,
          download(b),
        );
        return (
          <Row
            key={b.name}
            leading={
              <span className="flex size-11 shrink-0 items-center justify-center rounded-full bg-canvas">
                <ChainIcon name={b.name} size={18} />
              </span>
            }
            title={chainTitle(b)}
            subtitle={[status.label, status.detail].filter(Boolean).join(' · ')}
            onClick={() => go(chainPath(b.name))}
          />
        );
      })}
      {sync?.walletSyncStatus && (
        <div className="flex items-center gap-3 py-2.5">
          <Spinner />
          <span className="line-clamp-3 text-[14px] leading-[1.25] text-ink-2">{sync.walletSyncStatus}</span>
        </div>
      )}
      {!light && (
        <>
          <GroupTitle>Connection</GroupTitle>
          <Row
            icon="iconConnectionStatus"
            title="Peers"
            subtitle={core.connected ? `${peers ?? 0} connected` : 'Bitcoin Core does not run'}
            onClick={() => go('/network')}
          />
          <Row
            icon="clock"
            title="Last Block"
            subtitle={lastBlock ? timeAgo(lastBlock, new Date()) : undefined}
            onClick={() => go('/explorer')}
          />
        </>
      )}
      <GroupTitle>Other Actions</GroupTitle>
      <Row icon="menu" title="View Logs" onClick={() => go('/logs')} />
      <Row icon="refreshCw" title="Reset" onClick={() => go(settingsPath('reset'))} />
    </>
  );
}

/** The state of daemon, its progress and its message. */
function DaemonStatus({
  daemon,
  sync,
  remote = false,
  downloading = false,
}: {
  daemon: Daemon;
  sync: ChainSync | undefined;
  remote?: boolean;
  downloading?: boolean;
}) {
  const { icon, state, details } = daemonStatus(daemon, sync, { remote, downloading });
  const message = daemonMessage(daemon);
  const failed = daemon.connectionError !== '' && !remote;
  return (
    <>
      <FactRow icon={icon} title={state} subtitle={details.join(' · ')} />
      {message !== '' && message !== state && (
        <div className={failed ? 'pt-2 text-[14px] leading-[1.25] break-words text-negative' : 'pt-2 text-[14px] leading-[1.25] break-words text-ink-2'}>
          {message}
        </div>
      )}
    </>
  );
}

/** One program of the node: its state, its logs, its conf, and Start or Stop. */
function useDaemonPanel(program: NodeProgram, onLeave: () => void) {
  const router = useRouter();
  const orchestrator = useClient(OrchestratorService);
  const binaries = useBinaries().data ?? [];
  const sync = useSync().data;
  const downloads = useDownloadsStream();
  const mode = useNodeMode().data?.mode;
  const bitwindow = useBitwindowDaemon();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const { binary: name, label, conf } = nodePrograms[program];
  const binary = binaries.find((b) => b.name === name);
  const elsewhere = program !== 'bitwindow' && mode === NodeMode.LIGHT;
  const daemon = program === 'bitwindow' ? bitwindow.daemon : daemonOf(binary);
  const info = program === 'core' ? sync?.mainchain : program === 'enforcer' ? sync?.enforcer : bitwindow.sync;
  const type = binaryTypeOf(name);
  const downloading = type !== null && downloads.has(type);
  const running = daemon.connected || daemon.initializing || downloading;
  const drivechaind = program === 'bitwindow' ? binaries.find((b) => b.name === 'drivechaind') : undefined;
  const go = (href: string) => {
    onLeave();
    router.push(href);
  };
  const run = async (action: 'start' | 'stop' | 'update') => {
    setBusy(true);
    setError(null);
    try {
      if (action === 'stop') {
        await orchestrator.stopBinary({ name });
      } else if (action === 'start') {
        await orchestrator.startBinary({ name, forceBackend: false });
      } else {
        await orchestrator.downloadBinary({ name, force: true });
      }
    } catch (err) {
      setError(`Could not ${action} ${label}: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };
  const footer =
    !binary || elsewhere || program === 'bitwindow' ? undefined : (
      <Button
        label={running ? 'Stop' : 'Start'}
        secondary={running}
        loading={busy || daemon.stopping}
        onClick={() => void run(running ? 'stop' : 'start')}
      />
    );
  const body = (
    <>
      <GroupTitle>Status</GroupTitle>
      <DaemonStatus
        daemon={daemon}
        sync={elsewhere && program === 'core' ? undefined : info}
        remote={elsewhere}
        downloading={downloading}
      />
      {error && (
        <div role="alert" className="pt-2 text-[14px] leading-[1.25] break-words text-negative">
          {error}
        </div>
      )}
      {(!elsewhere || binary?.updateAvailable) && <GroupTitle>Other Actions</GroupTitle>}
      {binary?.updateAvailable && (
        <Row icon="arrowDown" accent title="Update" onClick={busy ? null : () => void run('update')} />
      )}
      {!elsewhere && (
        <>
          <Row icon="menu" title="View Logs" onClick={() => go(logsPath(name))} />
          {conf && <Row icon="iconPen" title={`Edit ${conf}.conf`} onClick={() => go(`/settings/conf?file=${conf}`)} />}
        </>
      )}
      {drivechaind && (
        <>
          <GroupTitle>{drivechaind.displayName || drivechaind.name}</GroupTitle>
          <DaemonStatus daemon={daemonOf(drivechaind)} sync={undefined} />
          <Row icon="menu" title="View Logs" onClick={() => go(logsPath(drivechaind.name))} />
        </>
      )}
    </>
  );
  return { title: label, footer, body };
}

/** The node panel: the node rows, or one program after a tap on its row. */
export function NodePanel({ onClose }: { onClose: () => void }) {
  const [program, setProgram] = useState<NodeProgram | null>(null);
  if (program) {
    return <DaemonPanel program={program} onBack={() => setProgram(null)} onLeave={onClose} />;
  }
  return (
    <Panel title="Node" onClose={onClose}>
      <NodeRows onProgram={setProgram} onLeave={onClose} />
    </Panel>
  );
}

function DaemonPanel({ program, onBack, onLeave }: { program: NodeProgram; onBack: () => void; onLeave: () => void }) {
  const { title, footer, body } = useDaemonPanel(program, onLeave);
  return (
    <Panel title={title} onClose={null} onBack={onBack} footer={footer}>
      {body}
    </Panel>
  );
}

/** The node panel in a sheet, which has its own title: the node rows, or one program with a way back. */
export function NodeSheet({ onLeave }: { onLeave: () => void }) {
  const [program, setProgram] = useState<NodeProgram | null>(null);
  return program ? (
    <SheetProgram program={program} onBack={() => setProgram(null)} onLeave={onLeave} />
  ) : (
    <NodeRows onProgram={setProgram} onLeave={onLeave} />
  );
}

function SheetProgram({ program, onBack, onLeave }: { program: NodeProgram; onBack: () => void; onLeave: () => void }) {
  const { title, footer, body } = useDaemonPanel(program, onLeave);
  return (
    <>
      <Row leading={<IconCircle icon="arrowLeft" />} title={title} trailing={<span />} label="Back" onClick={onBack} />
      {body}
      {footer && <div className="pt-4">{footer}</div>}
    </>
  );
}
