'use client';

import { useQuery } from '@tanstack/react-query';
import { useSearchParams } from 'next/navigation';
import { type ReactNode, useCallback, useState } from 'react';
import { DrivechainEventReceipt, DrivechainEventRow, MempoolDepositRow, useOwnDrivechain } from '@/components/drivechain-events';
import { errorText } from '@/components/l1-overview';
import { MenuPill } from '@/components/modern/menu-pill';
import { ListCard, type MenuItem, NearEnd, Panel, ToolPage } from '@/components/modern/page';
import {
  Button,
  Card,
  CardError,
  Empty,
  FactRow,
  GroupTitle,
  IconCircle,
  PillTabs,
  Row,
  SkeletonRows,
  ValueRow,
} from '@/components/modern/parts';
import { CoinAmount } from '@/components/modern/unit';
import { MoveReceipt, MoveRow, MovesPanel, useActivity } from '@/components/sidechain-activity';
import { MovePanel } from '@/components/sidechain-move';
import { type NodeActionKind, NodeActionPanel, NodeSettingsPanel } from '@/components/sidechain-node';
import { SidechainActivationPage } from '@/components/sidechain-proposals';
import { BundlesPanel } from '@/components/sidechain-withdrawals';
import { StartersPage } from '@/components/starters';
import { TransactionDialog } from '@/components/transaction-dialog';
import { copyText } from '@/components/ui';
import type { DrivechainEvent, ListSidechainsResponse_Sidechain } from '@/gen/drivechain/v1/drivechain_pb';
import { type BinaryStatusMsg, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import type { ActivityItem } from '@/lib/activity';
import { useAppRouter } from '@/lib/app-router';
import { slotIconName, slotTint } from '@/lib/chain-icons';
import { confPath, hasSidechainConf } from '@/lib/conf';
import {
  type DrivechainActivityTab,
  drivechainActivityTabs,
  drivechainEventId,
  drivechainEventsOf,
  drivechainTabShowsDeposits,
  eventsBesides,
  isOwnDrivechainEvent,
  isWaitingDeposit,
  waitingDeposits,
} from '@/lib/drivechain-events';
import { shortId } from '@/lib/format';
import { logsPath } from '@/lib/logs';
import { slotInMode } from '@/lib/mode';
import { withdrawalAdminPath } from '@/lib/nav';
import { useDrivechainActivity } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';
import { keys, useBinaries, useDownloadsStream, useNetwork, useSlots, useSync } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import {
  binaryTypeOf,
  chainPath,
  chainTitle,
  type DownloadProgress,
  type NodeStatus,
  nodeStatus,
  sidechainBinaries,
  sidechainName,
  sidechainsOnNetwork,
} from '@/lib/sidechains';
import type { Ticker } from '@/lib/ticker';
import { useMoneyOf } from '@/lib/unit';
import { slotLabel } from '@/lib/withdrawal-admin';

export const sidechainsPath = '/sidechains';

function useNodeStatus() {
  const binaries = useBinaries();
  const sync = useSync();
  const downloads = useDownloadsStream();
  const chains = sidechainBinaries(binaries.data ?? []);
  const bySlot = new Map(chains.map((b) => [b.slot, b]));
  const byName = new Map(chains.map((b) => [b.name, b]));
  const progress = (binary: BinaryStatusMsg): DownloadProgress | undefined => {
    const type = binaryTypeOf(binary.name);
    return type !== null ? downloads.get(type) : undefined;
  };
  const status = (binary: BinaryStatusMsg): NodeStatus =>
    nodeStatus(binary, sync.data?.sidechains.find((s) => sidechainName(s.type) === binary.name)?.sync, progress(binary));
  return { bySlot, byName, downloads, progress, status };
}

type Nodes = ReturnType<typeof useNodeStatus>;

/** The balance of the wallet on a running sidechain. */
function useChainBalance(binary: BinaryStatusMsg | undefined) {
  const orchestrator = useClient(OrchestratorService);
  const type = binary ? binaryTypeOf(binary.name) : null;
  return useQuery({
    queryKey: [...keys.chain(binary?.name ?? ''), 'balance'],
    queryFn: () => orchestrator.getSidechainBalance({ sidechain: type ?? undefined }),
    enabled: binary?.connected === true && type !== null,
  });
}

/** The open, start, download, stop and update items of the node of a slot, whichever apply. */
export function nodeMenu(
  binary: BinaryStatusMsg | undefined,
  downloading: boolean,
  node: (binary: BinaryStatusMsg, kind: NodeActionKind) => void,
  open: (path: string) => void,
): MenuItem[] {
  if (!binary) {
    return [];
  }
  const name = chainTitle(binary);
  const item = (label: string, run: () => void) => ({ label, onSelect: run });
  const openItem = item(`Open ${name}`, () => open(chainPath(binary.name)));
  const update = binary.updateAvailable && !downloading ? [item(`Update ${name}`, () => node(binary, 'update'))] : [];
  if (downloading || binary.stopping || binary.initializing) {
    return [openItem, ...update];
  }
  if (binary.connected) {
    return [openItem, item(`Stop ${name}`, () => node(binary, 'stop')), ...update];
  }
  if (!binary.downloaded) {
    return binary.downloadable ? [item(`Download ${name}`, () => node(binary, 'download'))] : [openItem];
  }
  if (binary.unavailable) {
    return [openItem, ...update];
  }
  return [openItem, item(`Start ${name}`, () => node(binary, 'start')), ...update];
}

/** The Drivechain page, or the Sidechain Activation or Starters page that it opens. */
export function SidechainsPage() {
  const params = useSearchParams();
  const view = params.get('view');
  if (view === 'activation') {
    return <SidechainActivationPage />;
  }
  if (view === 'starters') {
    return <StartersPage />;
  }
  return <DrivechainGate />;
}

function DrivechainGate() {
  const network = useNetwork();
  const binaries = useBinaries();
  const sync = useSync();
  const [reachedTip, setReachedTip] = useState(false);
  if (network.isPending) {
    return null;
  }
  if (!sidechainsOnNetwork(network.id)) {
    return (
      <GatePage>
        <NetworkUnavailable />
      </GatePage>
    );
  }
  const enforcer = binaries.data?.find((b) => b.name === 'enforcer');
  const enforcerSync = sync.data?.enforcer;
  if (enforcer && !enforcer.connected) {
    return (
      <GatePage>
        <GateCard
          title={enforcer.initializing ? 'The enforcer connection starts' : 'The enforcer connection is not ready'}
          text={
            enforcer.initializing
              ? 'The slot list and balances stay empty until the enforcer reaches the chain tip.'
              : 'The enforcer must connect and complete its sync before this tab can show sidechain data.'
          }
        />
      </GatePage>
    );
  }
  const behind = enforcerSync !== undefined && enforcerSync.headers > 0 && enforcerSync.blocks < enforcerSync.headers;
  if (!behind && enforcerSync !== undefined && !reachedTip) {
    setReachedTip(true);
  }
  // Each new block puts the enforcer one block behind for a moment. Only the first sync closes the page.
  if (behind && !reachedTip) {
    return (
      <GatePage>
        <GateCard
          title="The enforcer sync is not complete"
          text="The slot list and balances stay empty until the enforcer reaches the chain tip."
        />
      </GatePage>
    );
  }
  return <DrivechainPage />;
}

function GatePage({ children }: { children: ReactNode }) {
  return (
    <ToolPage title="Drivechain" back={false}>
      {children}
    </ToolPage>
  );
}

function GateCard({ title, text }: { title: string; text: string }) {
  return (
    <Card title={title}>
      <p className="text-[14px] leading-[1.25] text-ink-2">{text}</p>
    </Card>
  );
}

function NetworkUnavailable() {
  const sections: [string, string][] = [
    [
      'What are Sidechains?',
      'Sidechains allow you to move your Bitcoin to separate blockchains with different features, while maintaining the security and scarcity of Bitcoin. Think of them as Bitcoin-backed altcoins that you can freely move between.',
    ],
    [
      'How to Enable Sidechains',
      '1. Go to Settings\n2. Switch to "eCash" or "Signet" network\n3. Restart BitWindow\n4. Return to this tab to activate sidechains',
    ],
    [
      'Learn More',
      'BIP300 (Hashrate Escrows) and BIP301 (Blind Merged Mining) enable true sidechain functionality. Visit drivechain.info to learn more about how Drivechain works and why it matters for Bitcoin.',
    ],
  ];
  return (
    <Card title="Unlock Sidechains with BIP300">
      <p className="text-[14px] leading-[1.25] text-ink-2">
        Sidechains are only available on Drivechain-enabled networks (eCash and Signet). These networks implement BIP300,
        which enables trustless two-way pegged sidechains.
      </p>
      {sections.map(([heading, text]) => (
        <div key={heading}>
          <GroupTitle>{heading}</GroupTitle>
          <p className="text-[14px] leading-[1.25] whitespace-pre-line text-ink-2">{text}</p>
        </div>
      ))}
    </Card>
  );
}

type Open =
  | { kind: 'event'; event: DrivechainEvent }
  | { kind: 'move'; item: ActivityItem; back: boolean }
  | { kind: 'history' }
  | { kind: 'transfer'; slot: number | null }
  | { kind: 'bundles'; slot: number | null; m6id: string | null }
  | { kind: 'sidechains' }
  | { kind: 'sidechain'; slot: number; back: boolean }
  | { kind: 'settings'; name: string; slot: number }
  | { kind: 'node'; name: string; action: NodeActionKind; slot: number };

/** The panels that a phone shows as a sheet. The others cover the whole screen. */
const sheetPanels: ReadonlySet<Open['kind']> = new Set(['event', 'move', 'history']);

function DrivechainPage() {
  const router = useAppRouter();
  const params = useSearchParams();
  const network = useNetwork();
  const ticker = network.ticker;
  const slots = useSlots();
  const activity = useActivity();
  const nodes = useNodeStatus();
  const phone = usePhone();
  const shown = params.get('slot');
  const slot = shown !== null && /^\d+$/.test(shown) ? Number(shown) : null;
  const opened = params.get('sidechain');
  const [open, setOpen] = useState<Open | null>(() =>
    opened !== null && /^\d+$/.test(opened) ? { kind: 'sidechain', slot: Number(opened), back: false } : null,
  );
  const [chaintip, setChaintip] = useState<string | null>(null);
  const active = [...(slots.data?.values() ?? [])].sort((a, b) => a.slot - b.slot);
  const close = () => setOpen(null);
  const setSlot = (next: number | null) => router.replace(next === null ? sidechainsPath : `${sidechainsPath}?slot=${next}`);
  const ack = (s: number | null) => router.push(s === null ? withdrawalAdminPath : `${withdrawalAdminPath}?slot=${s}`);
  const openNode = (binary: BinaryStatusMsg, action: NodeActionKind) =>
    setOpen({ kind: 'node', name: binary.name, action, slot: binary.slot });

  let panel: ReactNode = null;
  if (open?.kind === 'event') {
    panel = <DrivechainEventReceipt event={open.event} ticker={ticker} onClose={close} />;
  } else if (open?.kind === 'move') {
    panel = (
      <MoveReceipt
        item={open.item}
        ticker={ticker}
        onClose={close}
        onBack={open.back ? () => setOpen({ kind: 'history' }) : undefined}
        onBundle={(s, m6id) => setOpen({ kind: 'bundles', slot: s, m6id })}
      />
    );
  } else if (open?.kind === 'history') {
    panel = (
      <MovesPanel
        items={activity.items.filter((m) => slot === null || m.slot === slot)}
        loaded={activity.loaded}
        error={activity.error}
        onOpen={(item) => setOpen({ kind: 'move', item, back: true })}
        onClose={close}
      />
    );
  } else if (open?.kind === 'transfer') {
    panel = <MovePanel key={`move:${open.slot}`} slot={open.slot} withdraw={false} onClose={close} />;
  } else if (open?.kind === 'bundles') {
    panel = (
      <BundlesPanel
        key={`bundles:${open.m6id}`}
        slot={open.slot}
        highlight={open.m6id}
        onSlot={(s) => setOpen({ kind: 'bundles', slot: s, m6id: null })}
        onAck={ack}
        onClose={close}
      />
    );
  } else if (open?.kind === 'sidechains') {
    panel = (
      <SidechainList
        active={active}
        loaded={slots.isSuccess}
        error={slots.error ? errorText(slots.error) : null}
        nodes={nodes}
        onOpen={(s) => setOpen({ kind: 'sidechain', slot: s, back: true })}
        onClose={close}
      />
    );
  } else if (open?.kind === 'sidechain') {
    panel = (
      <SidechainPanel
        info={slots.data?.get(open.slot)}
        slot={open.slot}
        nodes={nodes}
        ticker={ticker}
        onClose={close}
        onBack={open.back ? () => setOpen({ kind: 'sidechains' }) : undefined}
        onNode={openNode}
        onSettings={(binary) => setOpen({ kind: 'settings', name: binary.name, slot: open.slot })}
        onDeposit={() => setOpen({ kind: 'transfer', slot: open.slot })}
        onBundles={() => setOpen({ kind: 'bundles', slot: open.slot, m6id: null })}
        onAck={() => ack(open.slot)}
        onChaintip={setChaintip}
        onPath={(path) => router.push(path)}
      />
    );
  } else if (open?.kind === 'settings') {
    const binary = nodes.byName.get(open.name);
    const back = () => setOpen({ kind: 'sidechain', slot: open.slot, back: false });
    panel = binary && (
      <NodeSettingsPanel
        binary={binary}
        progress={nodes.progress(binary)}
        onUpdate={() => openNode(binary, 'update')}
        onClose={close}
        onBack={back}
      />
    );
  } else if (open?.kind === 'node') {
    const binary = nodes.byName.get(open.name);
    panel = binary && (
      <NodeActionPanel
        binary={binary}
        kind={open.action}
        downloads={nodes.downloads}
        onClose={close}
        onBack={() => setOpen({ kind: 'sidechain', slot: open.slot, back: false })}
      />
    );
  }

  const pending = activity.items.filter((m) => m.pending && !isWaitingDeposit(m) && (slot === null || m.slot === slot));
  const tools = (
    <DrivechainTools
      onHistory={() => setOpen({ kind: 'history' })}
      onBundles={() => setOpen({ kind: 'bundles', slot, m6id: null })}
      onAdmin={() => ack(slot)}
      onActivation={() => router.push(`${sidechainsPath}?view=activation`)}
      onSidechains={() => setOpen(slot === null ? { kind: 'sidechains' } : { kind: 'sidechain', slot, back: true })}
    />
  );
  return (
    <>
      <ToolPage
        title="Drivechain"
        back={false}
        actions={
          phone && slot === null ? undefined : (
            <MenuPill
              label={slot === null ? 'All Chains' : slotLabel(slot, slots.data?.get(slot)?.title)}
              items={active.map((c) => ({ label: slotLabel(c.slot, c.title), onSelect: () => setSlot(c.slot) }))}
              onClear={slot === null ? null : () => setSlot(null)}
            />
          )
        }
        side={tools}
        panel={panel}
        phonePage={open !== null && !sheetPanels.has(open.kind)}
      >
        {(pending.length > 0 || activity.error) && (
          <ListCard title="Yours, on the Way" error={activity.error} empty="">
            {pending.map((m) => (
              <MoveRow key={m.id} item={m} named={slot === null} onClick={() => setOpen({ kind: 'move', item: m, back: false })} />
            ))}
          </ListCard>
        )}
        <DrivechainEvents
          slot={slot}
          moves={activity.items}
          onOpen={(event) => setOpen({ kind: 'event', event })}
          onMove={(item) => setOpen({ kind: 'move', item, back: false })}
        />
        <div className="@min-[820px]:hidden">{tools}</div>
      </ToolPage>
      {chaintip && <TransactionDialog txid={chaintip} onClose={() => setChaintip(null)} />}
    </>
  );
}

/** The rows that the drivechain list draws at first, and adds each time its end comes near. */
export const drivechainRowPage = 50;

/** The drivechain events, one tab for each kind. */
function DrivechainEvents({
  slot,
  moves,
  onOpen,
  onMove,
}: {
  slot: number | null;
  moves: ActivityItem[];
  onOpen: (event: DrivechainEvent) => void;
  onMove: (item: ActivityItem) => void;
}) {
  const activity = useDrivechainActivity();
  const [tab, setTab] = useState<DrivechainActivityTab>('overview');
  const [limit, setLimit] = useState(drivechainRowPage);
  const more = useCallback(() => setLimit((n) => n + drivechainRowPage), []);
  const now = new Date();
  const own = useOwnDrivechain(moves);
  const waiting = drivechainTabShowsDeposits(tab) ? waitingDeposits(moves, slot) : [];
  const events = eventsBesides(drivechainEventsOf(activity.events, tab), waiting).filter((e) => slot === null || e.slot === slot);
  const shownWaiting = waiting.slice(0, limit);
  const shownEvents = events.slice(0, limit - shownWaiting.length);
  const hidden = waiting.length + events.length > limit;
  return (
    <ListCard
      title="Drivechain Activity"
      top={
        <div className="pt-1 pb-2">
          <PillTabs
            tabs={drivechainActivityTabs}
            selected={tab}
            onChange={(next) => {
              setTab(next);
              setLimit(drivechainRowPage);
            }}
          />
        </div>
      }
      error={activity.error}
      loading={activity.loading ? 'Loading drivechain events' : null}
      empty="No drivechain events in the last blocks"
      note={hidden ? <NearEnd onNearEnd={more} /> : undefined}
    >
      {[
        ...shownWaiting.map((m) => <MempoolDepositRow key={m.id} item={m} showChain={slot === null} onClick={() => onMove(m)} />),
        ...shownEvents.map((e) => (
          <DrivechainEventRow
            key={drivechainEventId(e)}
            event={e}
            now={now}
            showChain={slot === null}
            isMine={own !== null && isOwnDrivechainEvent(e, own)}
            onClick={() => onOpen(e)}
          />
        )),
      ]}
    </ListCard>
  );
}

/** The tools for work between the chains. */
function DrivechainTools({
  onHistory,
  onBundles,
  onAdmin,
  onActivation,
  onSidechains,
}: {
  onHistory: () => void;
  onBundles: () => void;
  onAdmin: () => void;
  onActivation: () => void;
  onSidechains: () => void;
}) {
  return (
    <Card title="Other Actions">
      <Row icon="clock" title="Your History" subtitle="Deposits and withdrawals" onClick={onHistory} />
      <Row icon="zap" title="Fast Withdrawal" subtitle="From Thunder or BitNames" onClick={null} />
      <Row icon="layers" title="BMM" subtitle="Bid to mine a sidechain block" onClick={null} />
      <Row icon="search" title="Withdrawal Explorer" onClick={onBundles} />
      <Row icon="refreshCw" title="M4 Explorer" onClick={onAdmin} />
      <Row icon="badgeCheck" title="Sidechain Activation" onClick={onActivation} />
      <Row icon="shield" title="Sidechain Withdrawal Admin" onClick={onAdmin} />
      <Row icon="boxes" title="All Sidechains" onClick={onSidechains} />
    </Card>
  );
}

function SidechainRow({
  info,
  status,
  onClick,
}: {
  info: ListSidechainsResponse_Sidechain;
  status: NodeStatus | null;
  onClick: () => void;
}) {
  return (
    <Row
      leading={<IconCircle icon={slotIconName(info.slot)} className={slotTint(info.slot)} />}
      title={info.title}
      subtitle={[`Slot ${info.slot}`, status?.label].filter((s) => s).join(' · ')}
      trailing={<CoinAmount sats={info.balanceSatoshi} />}
      chevron
      onClick={onClick}
    />
  );
}

/** The active sidechains. */
function SidechainList({
  active,
  loaded,
  error,
  nodes,
  onOpen,
  onClose,
}: {
  active: ListSidechainsResponse_Sidechain[];
  loaded: boolean;
  error: string | null;
  nodes: Nodes;
  onOpen: (slot: number) => void;
  onClose: () => void;
}) {
  const status = (slot: number) => {
    const binary = nodes.bySlot.get(slot);
    return binary ? nodes.status(binary) : null;
  };
  return (
    <Panel title="All Sidechains" onClose={onClose}>
      <CardError error={error} />
      {active.length === 0 && !error && (
        <Empty>{loaded ? 'No sidechains are active yet' : 'Reading the sidechain slots...'}</Empty>
      )}
      {active.length > 0 && (
        <ul aria-label="All Sidechains" className="flex flex-col">
          {active.map((info) => (
            <li key={info.slot}>
              <SidechainRow info={info} status={status(info.slot)} onClick={() => onOpen(info.slot)} />
            </li>
          ))}
        </ul>
      )}
    </Panel>
  );
}

/** One sidechain: its node, its coins on L1, and the fields of its proposal. */
function SidechainPanel({
  info,
  slot,
  nodes,
  ticker,
  onClose,
  onBack,
  onNode,
  onSettings,
  onDeposit,
  onBundles,
  onAck,
  onChaintip,
  onPath,
}: {
  info: ListSidechainsResponse_Sidechain | undefined;
  slot: number;
  nodes: Nodes;
  ticker: Ticker;
  onClose: () => void;
  onBack?: () => void;
  onNode: (binary: BinaryStatusMsg, kind: NodeActionKind) => void;
  onSettings: (binary: BinaryStatusMsg) => void;
  onDeposit: () => void;
  onBundles: () => void;
  onAck: () => void;
  onChaintip: (txid: string) => void;
  onPath: (path: string) => void;
}) {
  const money = useMoneyOf(ticker);
  const binary = nodes.bySlot.get(slot);
  const balance = useChainBalance(binary);
  const name = slotLabel(slot, info?.title);
  if (!info) {
    return (
      <Panel title={name} onClose={onClose} onBack={onBack}>
        <Empty>This sidechain is not active</Empty>
      </Panel>
    );
  }
  const status = binary ? nodes.status(binary) : null;
  const progress = binary ? nodes.progress(binary) : undefined;
  const hash = (label: string, value: string) => (
    <ValueRow
      label={label}
      value={value === '' ? '—' : shortId(value)}
      title={value}
      onClick={value === '' ? undefined : () => void copyText(value)}
    />
  );
  const menu: MenuItem[] = [
    ...nodeMenu(binary, progress !== undefined, onNode, onPath),
    ...(slotInMode(slot) ? [{ label: 'Make Deposit', onSelect: onDeposit }] : []),
    { label: 'See Withdrawals', onSelect: onBundles },
    { label: 'ACK Withdrawals…', onSelect: onAck },
    ...(info.chaintipTxid !== '' ? [{ label: 'Show Chaintip Transaction', onSelect: () => onChaintip(info.chaintipTxid) }] : []),
    ...(binary && hasSidechainConf(binary.name)
      ? [{ label: 'Edit Configuration', onSelect: () => onPath(confPath(binary.name)) }]
      : []),
    ...(binary
      ? [
          { label: 'View Logs', onSelect: () => onPath(logsPath(binary.name)) },
          { label: 'Node Settings', onSelect: () => onSettings(binary) },
        ]
      : []),
  ];
  return (
    <Panel
      title={info.title}
      onClose={onClose}
      onBack={onBack}
      menu={menu}
      footer={binary && <SidechainFooter binary={binary} name={name} status={status} progress={progress} onNode={onNode} onPath={onPath} />}
    >
      {status ? (
        <FactRow icon={slotIconName(slot)} title={status.label} subtitle={status.detail} />
      ) : (
        <FactRow icon={slotIconName(slot)} title={`Slot ${slot}`} />
      )}
      <div className="h-2 shrink-0" />
      {balance.data && <ValueRow label="Your Balance" value={money.coin(balance.data.confirmedSats)} />}
      <ValueRow label={`Coins on ${ticker.name}`} value={money.coin(info.balanceSatoshi)} />
      {balance.error && <CardError error={errorText(balance.error)} />}
      {info.chaintipTxid !== '' && (
        <ValueRow
          label="Chaintip Transaction"
          value={`${shortId(info.chaintipTxid)} ›`}
          onClick={() => onChaintip(info.chaintipTxid)}
        />
      )}
      <GroupTitle>Details</GroupTitle>
      <ValueRow label="Number" value={`${info.slot}`} />
      {info.description !== '' && <ValueRow label="Description" value={info.description} />}
      <ValueRow label="Version" value={`${info.nversion}`} />
      {binary && /^\d/.test(binary.version) && <ValueRow label="Program" value={`v${binary.version}`} />}
      {hash('Hash ID 1', info.hashid1)}
      {hash('Hash ID 2', info.hashid2)}
      <GroupTitle>Actions</GroupTitle>
      {slotInMode(slot) && <Row icon="arrowDown" title="Deposit" onClick={onDeposit} />}
      <Row icon="search" title="Withdrawal Bundles" onClick={onBundles} />
    </Panel>
  );
}

/** Update, the next step of the node, or Open. */
function SidechainFooter({
  binary,
  name,
  status,
  progress,
  onNode,
  onPath,
}: {
  binary: BinaryStatusMsg;
  name: string;
  status: NodeStatus | null;
  progress: DownloadProgress | undefined;
  onNode: (binary: BinaryStatusMsg, kind: NodeActionKind) => void;
  onPath: (path: string) => void;
}) {
  let step: { label: string; run: (() => void) | null } | null = null;
  if (progress || binary.stopping || (binary.initializing && !binary.connected)) {
    step = { label: [status?.label, status?.detail].filter((s) => s).join(' '), run: null };
  } else if (!binary.connected && !binary.downloaded && binary.downloadable) {
    step = { label: `Download ${name}`, run: () => onNode(binary, 'download') };
  } else if (!binary.connected && binary.downloaded && !binary.unavailable) {
    step = { label: `Start ${name}`, run: () => onNode(binary, 'start') };
  }
  return (
    <div className="flex flex-col gap-2">
      {binary.updateAvailable && (step === null || step.run !== null) && (
        <Button label={`Update ${name}`} secondary onClick={() => onNode(binary, 'update')} />
      )}
      {step ? (
        <Button label={step.label} onClick={step.run} />
      ) : (
        binary.connected && <Button label={`Open ${name}`} onClick={() => onPath(chainPath(binary.name))} />
      )}
    </div>
  );
}

/** The active sidechains, for the homepage. A tap opens the sidechain on the Drivechain page. */
export function SidechainsCompact() {
  const slots = useSlots();
  const nodes = useNodeStatus();
  const router = useAppRouter();
  const active = [...(slots.data?.values() ?? [])].sort((a, b) => a.slot - b.slot);
  const status = (slot: number) => {
    const binary = nodes.bySlot.get(slot);
    return binary ? nodes.status(binary) : null;
  };
  if (slots.isPending) {
    return (
      <Card title="Sidechains">
        <SkeletonRows label="Reading the sidechain slots..." />
      </Card>
    );
  }
  return (
    <ListCard title="Sidechains" error={slots.error ? errorText(slots.error) : null} empty="No sidechains are active yet">
      {active.map((info) => (
        <SidechainRow
          key={info.slot}
          info={info}
          status={status(info.slot)}
          onClick={() => router.push(`${sidechainsPath}?sidechain=${info.slot}`)}
        />
      ))}
    </ListCard>
  );
}
