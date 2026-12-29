'use client';

import { skipToken, useQuery } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import type { ModernIconName } from '@/components/modern/icon';
import { Panel, ToolPage } from '@/components/modern/page';
import { Card, Row, RowGrid, ValueRow } from '@/components/modern/parts';
import { MovePanel } from '@/components/sidechain-move';
import { type NodeActionKind, NodeActionPanel, NodeSettingsPanel } from '@/components/sidechain-node';
import { useBundleRows } from '@/components/sidechain-withdrawals';
import { useTruthcoinOpen } from '@/components/truthcoin-parts';
import { StatusDot } from '@/components/ui';
import { useNextBundle } from '@/components/withdrawal-explorer';
import { ExplorerService } from '@/gen/explorer/v1/explorer_pb';
import { type BinaryStatusMsg, type ChainSync, MainchainSyncPhase } from '@/gen/orchestrator/v1/orchestrator_pb';
import { useAppRouter } from '@/lib/app-router';
import { useChainApi } from '@/lib/chain-api';
import { bundleBanner, chainNodeState, chainNodeStep, formatTimeDifference, niceTimeOffset } from '@/lib/chain-more';
import { confPath, hasSidechainConf } from '@/lib/conf';
import { logsPath } from '@/lib/logs';
import { pageInMode, publicMode } from '@/lib/mode';
import { chainWithdrawalsPath } from '@/lib/nav';
import { useNow } from '@/lib/network-queries';
import { keys, useBinaries, useDownloadsStream, useSync } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { binaryTypeOf, chainTitle, type DownloadProgress, nodeStatus, sidechainName } from '@/lib/sidechains';
import { truthcoinPages } from '@/lib/truthcoin';
import { bundleVotes, currentBundle } from '@/lib/withdrawal-explorer';

const refresh = 5_000;

/** One row of the chain More page. A null onClick dims the row. */
type MoreItem = { label: string; icon: ModernIconName; onClick: (() => void) | null };

type Open = { kind: 'about' } | { kind: 'move' } | { kind: 'settings' } | { kind: 'node'; action: NodeActionKind } | null;

/** The chain's own tool rows, Parent Chain and Node of one hosted sidechain, under its status card. */
export function ChainMorePage({ name }: { name: string }) {
  const binary = useBinaries().data?.find((b) => b.name === name);
  const downloads = useDownloadsStream();
  const type = binaryTypeOf(name);
  const progress = type !== null ? downloads.get(type) : undefined;
  return (
    <ChainMoreView
      name={name}
      title={binary ? chainTitle(binary) : name}
      binary={binary}
      downloads={downloads}
      progress={progress}
    />
  );
}

function ChainMoreView({
  name,
  title,
  binary,
  downloads,
  progress,
}: {
  name: string;
  title: string;
  binary: BinaryStatusMsg | undefined;
  downloads: Map<number, DownloadProgress>;
  progress: DownloadProgress | undefined;
}) {
  const router = useAppRouter();
  const openTruthcoin = useTruthcoinOpen();
  const sync = useSync().data?.sidechains.find((s) => sidechainName(s.type) === name)?.sync;
  const [open, setOpen] = useState<Open>(null);
  const running = binary?.connected ?? false;
  const starting = !running && (binary?.initializing ?? false);
  const page = (path: string) => (pageInMode(path.split('?')[0]) ? [path] : []);
  const slot = binary && binary.slot > 0 ? binary.slot : null;

  const own: MoreItem[] = [
    ...(name === 'truthcoin'
      ? truthcoinPages.map((p) => ({ label: p.label, icon: 'layers' as const, onClick: running ? () => openTruthcoin(p.tab) : null }))
      : []),
    ...page('/console').map((path) => ({ label: 'Console', icon: 'iconTerminal' as const, onClick: running ? () => router.push(path) : null })),
  ];
  const parent: MoreItem[] = [
    ...(slot !== null ? [{ label: 'Transfer', icon: 'arrowRightLeft' as const, onClick: () => setOpen({ kind: 'move' }) }] : []),
    { label: 'Withdrawal Explorer', icon: 'layers', onClick: () => router.push(chainWithdrawalsPath(name)) },
  ];
  const node: MoreItem[] = [];
  if (binary) {
    const step = chainNodeStep(binary, title, nodeStatus(binary, sync, progress), progress !== undefined, !publicMode);
    if (!publicMode && (running || starting)) {
      node.push({ label: `Stop ${title}`, icon: 'stop', onClick: () => setOpen({ kind: 'node', action: 'stop' }) });
    } else if (step) {
      const action = step.action;
      node.push({
        label: step.label,
        icon: step.label.startsWith('Download') ? 'download' : 'play',
        onClick: action ? () => setOpen({ kind: 'node', action }) : null,
      });
    }
    node.push({ label: 'Node Settings', icon: 'settings', onClick: () => setOpen({ kind: 'settings' }) });
  }
  if (hasSidechainConf(name)) {
    node.push(...page(confPath(name)).map((path) => ({ label: 'Edit Configuration', icon: 'iconPen' as const, onClick: () => router.push(path) })));
  }
  node.push(...page(logsPath(name)).map((path) => ({ label: 'View Logs', icon: 'menu' as const, onClick: () => router.push(path) })));
  if (binary) {
    node.push({ label: `About ${title}`, icon: 'info', onClick: () => setOpen({ kind: 'about' }) });
  }
  const groups: { title: string; items: MoreItem[] }[] = [
    { title, items: own },
    { title: 'Parent Chain', items: parent },
    { title: 'Node', items: node },
  ];

  const close = () => setOpen(null);
  let panel: ReactNode = null;
  if (binary && open?.kind === 'about') {
    panel = <AboutPanel binary={binary} title={title} onClose={close} />;
  } else if (binary && open?.kind === 'settings') {
    panel = (
      <NodeSettingsPanel
        binary={binary}
        progress={progress}
        onUpdate={() => setOpen({ kind: 'node', action: 'update' })}
        onClose={close}
      />
    );
  } else if (open?.kind === 'move' && slot !== null) {
    panel = <MovePanel slot={slot} withdraw onClose={close} />;
  } else if (binary && open?.kind === 'node') {
    panel = <NodeActionPanel binary={binary} kind={open.action} downloads={downloads} onClose={close} />;
  }

  return (
    <ToolPage title="More" back={false} panel={panel} phonePage={open !== null && open.kind !== 'about'}>
      {binary && (
        <Card flush className="py-2">
          <ChainStatusBar name={name} binary={binary} blocksSynced={syncedBlocks(sync)} />
        </Card>
      )}
      {groups
        .filter((g) => g.items.length > 0)
        .map((g) => (
          <section key={g.title} aria-label={g.title}>
            <Card title={g.title}>
              <RowGrid>
                {g.items.map((item) => (
                  <Row key={item.label} icon={item.icon} title={item.label} onClick={item.onClick} />
                ))}
              </RowGrid>
            </Card>
          </section>
        ))}
    </ToolPage>
  );
}

/** The blocks of the chain from the sync stream, or 0 while the node reads the mainchain or has no sync. */
function syncedBlocks(sync: ChainSync | undefined): number {
  return sync && sync.mainchainSyncPhase === MainchainSyncPhase.UNSPECIFIED ? sync.blocks : 0;
}

/** The node state of a chain while it does not run; else its bundle, blocks, peers and the age of its last block. */
function ChainStatusBar({ name, binary, blocksSynced }: { name: string; binary: BinaryStatusMsg; blocksSynced: number }) {
  const state = chainNodeState(binary);
  return (
    <div role="group" aria-label="Chain status" className="flex items-center px-3 text-[12px] leading-[1.25] text-ink-2">
      {state !== null ? (
        <>
          <StatusDot tone={state === 'Node starting' ? 'warning' : state.includes('failed') ? 'error' : 'neutral'} />
          <span className="ml-2 min-w-0 flex-1 truncate">{state}</span>
        </>
      ) : (
        <RunningSegments name={name} slot={binary.slot} blocksSynced={blocksSynced} />
      )}
    </div>
  );
}

function RunningSegments({ name, slot, blocksSynced }: { name: string; slot: number; blocksSynced: number }) {
  const router = useAppRouter();
  const explorer = useClient(ExplorerService);
  const callRaw = useChainApi(name)?.callRaw;
  const now = useNow(1000);
  const next = useNextBundle(name);
  const history = useBundleRows(slot);
  const tip = useQuery({
    queryKey: [...keys.chain(name), 'tip'],
    queryFn: async () => (await explorer.listBlocks({ chain: name, limit: 1 })).blocks[0] ?? null,
    refetchInterval: refresh,
  });
  const peers = useQuery({
    queryKey: [...keys.chain(name), 'peers'],
    queryFn: callRaw
      ? async () => {
          const rows: unknown = JSON.parse(await callRaw('list_peers', '[]'));
          return Array.isArray(rows) ? rows.length : null;
        }
      : skipToken,
    refetchInterval: refresh,
  });
  const block = tip.data ?? null;
  const blocks = blocksSynced > 0 ? blocksSynced : (block?.height ?? null);
  const current = currentBundle(next.data?.bundle, history.real);
  const unjudged = next.error !== null && history.unjudged;
  const bundle = bundleBanner({ own: next.data, current, blockCount: blocks, unjudged });
  const votes = current === null ? null : history.votesFor(current);
  const tooltip = [
    ...(votes !== null ? [`${bundleVotes(votes, history.threshold)} votes`] : []),
    ...(unjudged && next.error ? [errorText(next.error)] : []),
    'Open Withdrawal Explorer',
  ].join('\n');
  const lastBlockAt = block && block.blockTime > 0n ? Number(block.blockTime) * 1000 : null;
  return (
    <div className="flex min-w-0 flex-1 flex-wrap gap-x-4 gap-y-1">
      {bundle !== null && (
        <button type="button" title={tooltip} className="max-w-full truncate text-left" onClick={() => router.push(chainWithdrawalsPath(name))}>
          {bundle}
        </button>
      )}
      {blocks !== null && <span>{formatTimeDifference(blocks, 'block')}</span>}
      {peers.data != null && <span>{formatTimeDifference(peers.data, 'peer')}</span>}
      {block && lastBlockAt !== null && (
        <span title={`Block ${block.height}\nHash=${block.hash}`}>{`Last Block: ${niceTimeOffset(now - lastBlockAt)} ago`}</span>
      )}
    </div>
  );
}

/** The description, version, slot and source code of a chain. */
function AboutPanel({ binary, title, onClose }: { binary: BinaryStatusMsg; title: string; onClose: () => void }) {
  return (
    <Panel title={`About ${title}`} onClose={onClose}>
      <div className="line-clamp-12 pb-2 text-[16px] leading-[1.25]">{binary.description}</div>
      <ValueRow label="Version" value={binary.version} />
      <ValueRow label="Sidechain Slot" value={`${binary.slot}`} />
      <Row
        icon="externalLink"
        title="View Source Code"
        subtitle={binary.repoUrl}
        subtitleLines={3}
        onClick={() => window.open(binary.repoUrl, '_blank', 'noopener,noreferrer')}
      />
    </Panel>
  );
}
