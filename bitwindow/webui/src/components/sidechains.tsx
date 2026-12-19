'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { type ReactNode, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { DepositForm } from '@/components/sidechain-deposit';
import { SidechainActivity } from '@/components/sidechain-activity';
import { DownloadBar, type NodeActionKind, NodeDialog, NodeSettingsDialog } from '@/components/sidechain-node';
import { ActivationDialog } from '@/components/sidechain-proposals';
import { SidechainWithdrawals } from '@/components/sidechain-withdrawals';
import { Starters } from '@/components/starters';
import { TransactionDialog } from '@/components/transaction-dialog';
import { Button, Card, DetailGroup, DetailLine, InlineError, RowMenu, StatusCell, StatusDot, copyText, cx } from '@/components/ui';
import { DrivechainService, type ListSidechainsResponse_Sidechain } from '@/gen/drivechain/v1/drivechain_pb';
import { type BinaryStatusMsg, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { confPath, hasSidechainConf } from '@/lib/conf';
import { formatCoin } from '@/lib/format';
import { usePhone } from '@/lib/phone';
import { keys, useBinaries, useDownloadsStream, useNetwork, useSync } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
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
import { logsPath } from '@/lib/logs';

const slotCount = 256;

/** The active sidechains by slot. */
export function useSlots() {
  const drivechain = useBitwindowdClient(DrivechainService);
  return useQuery({
    queryKey: keys.slots,
    queryFn: async () => {
      const out = new Map<number, ListSidechainsResponse_Sidechain>();
      for (const s of (await drivechain.listSidechains({})).sidechains) {
        out.set(s.slot, s);
      }
      return out;
    },
  });
}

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

/** The Sidechains tab: the slot list and the deposit form of the selected slot. */
export function SidechainsPage() {
  const network = useNetwork();
  const binaries = useBinaries();
  const sync = useSync();
  const [reachedTip, setReachedTip] = useState(false);
  if (network.isPending) {
    return null;
  }
  if (!sidechainsOnNetwork(network.id)) {
    return <NetworkUnavailable />;
  }
  const enforcer = binaries.data?.find((b) => b.name === 'enforcer');
  const enforcerSync = sync.data?.enforcer;
  if (enforcer && !enforcer.connected) {
    return (
      <GateCard
        title={enforcer.initializing ? 'The enforcer connection starts' : 'The enforcer connection is not ready'}
        text={
          enforcer.initializing
            ? 'The slot list and balances stay empty until the enforcer reaches the chain tip.'
            : 'The enforcer must connect and complete its sync before this tab can show sidechain data.'
        }
      />
    );
  }
  const behind = enforcerSync !== undefined && enforcerSync.headers > 0 && enforcerSync.blocks < enforcerSync.headers;
  if (!behind && enforcerSync !== undefined && !reachedTip) {
    setReachedTip(true);
  }
  // Each new block puts the enforcer one block behind for a moment. Only the first sync closes the page.
  if (behind && !reachedTip) {
    return (
      <GateCard
        title="The enforcer sync is not complete"
        text="The slot list and balances stay empty until the enforcer reaches the chain tip."
      />
    );
  }
  return <SidechainsBody />;
}

function GateCard({ title, text }: { title: string; text: string }) {
  return (
    <Card className="flex shrink-0 flex-col gap-2 p-4">
      <h2 className="text-[16px] font-semibold">{title}</h2>
      <p className="text-[13px] text-ink-2">{text}</p>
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
    <Card className="flex shrink-0 flex-col gap-4 p-4">
      <div>
        <h2 className="text-[16px] font-semibold">Sidechains</h2>
        <p className="text-[13px] text-ink-2">Not available on this network</p>
      </div>
      <h3 className="text-[14px] font-semibold">Unlock Sidechains with BIP300</h3>
      <p className="text-[13px] text-ink-2">
        Sidechains are only available on Drivechain-enabled networks (eCash and Signet). These networks implement BIP300,
        which enables trustless two-way pegged sidechains.
      </p>
      {sections.map(([heading, text]) => (
        <div key={heading} className="flex flex-col gap-1">
          <h3 className="text-[13px] font-semibold">{heading}</h3>
          <p className="text-[13px] whitespace-pre-line text-ink-2">{text}</p>
        </div>
      ))}
    </Card>
  );
}

const subtabs = ['Make Deposits', 'See Withdrawals', 'Activity', 'Starters'] as const;
type Subtab = (typeof subtabs)[number];

function SidechainsBody() {
  const slots = useSlots();
  const phone = usePhone();
  const router = useRouter();
  const queryClient = useQueryClient();
  const [tab, setTab] = useState<Subtab>('Make Deposits');
  const [picked, setPicked] = useState<number | null>(null);
  const [highlight, setHighlight] = useState<string | null>(null);
  const [depositSlot, setDepositSlot] = useState<number | null>(null);
  const [withdrawalsSlot, setWithdrawalsSlot] = useState<number | null>(null);
  const [activation, setActivation] = useState(false);
  const [details, setDetails] = useState<ListSidechainsResponse_Sidechain | null>(null);
  const [nodeAction, setNodeAction] = useState<{ name: string; kind: NodeActionKind } | null>(null);
  const [settings, setSettings] = useState<string | null>(null);
  const [chaintip, setChaintip] = useState<string | null>(null);
  const nodes = useNodeStatus();
  const active = slots.data ?? new Map<number, ListSidechainsResponse_Sidechain>();
  const sorted = [...active.values()].sort((a, b) => a.slot - b.slot);
  const firstActive = sorted[0]?.slot ?? null;
  const selected = picked !== null && active.has(picked) ? picked : firstActive;
  const deposit = depositSlot !== null ? active.get(depositSlot) : undefined;
  const withdrawals = withdrawalsSlot !== null ? active.get(withdrawalsSlot) : undefined;
  const ack = (slot: number) => router.push(`/sidechains/withdrawal-admin?slot=${slot}`);
  const showWithdrawals = (slot: number, m6id: string | null = null) => {
    setHighlight(m6id);
    if (phone) {
      setWithdrawalsSlot(slot);
      return;
    }
    setPicked(slot);
    setTab('See Withdrawals');
  };

  const actions: SlotActions = {
    deposit: (slot) => {
      if (phone) {
        setDepositSlot(slot);
        return;
      }
      setPicked(slot);
      setTab('Make Deposits');
    },
    withdrawals: (slot) => showWithdrawals(slot),
    ack,
    details: setDetails,
    node: (binary, kind) => setNodeAction({ name: binary.name, kind }),
    settings: (binary) => setSettings(binary.name),
    chaintip: setChaintip,
  };

  const slotList = (
    <SlotList
      active={active}
      showInactive={!phone}
      selected={phone ? null : selected}
      loading={slots.isPending}
      nodes={nodes}
      actions={actions}
      onSelect={(slot) => {
        if (!phone) {
          setPicked(slot);
        } else if (tab === 'See Withdrawals') {
          showWithdrawals(slot);
        } else {
          setDepositSlot(slot);
        }
      }}
      onAddRemove={() => setActivation(true)}
    />
  );
  const info = selected !== null ? active.get(selected) : undefined;
  let slotBody: ReactNode = (
    <div className="m-auto text-[13px] text-ink-2">
      {slots.isSuccess ? 'No sidechains are active yet. Use Add / Remove to vote one in.' : 'Reading the sidechain slots...'}
    </div>
  );
  if (info) {
    slotBody = (
      <>
        <SidechainHeader info={info} binary={nodes.bySlot.get(info.slot)} nodes={nodes} onNode={actions.node} />
        {tab === 'Make Deposits' ? (
          <div className="max-w-[760px]">
            <DepositForm key={info.slot} slot={info.slot} name={info.title} binary={nodes.bySlot.get(info.slot)} />
          </div>
        ) : (
          <SidechainWithdrawals
            key={`${info.slot}:${highlight}`}
            slot={info.slot}
            name={info.title}
            highlight={highlight}
            onAck={() => ack(info.slot)}
          />
        )}
      </>
    );
  }
  let content: ReactNode;
  if (tab === 'Activity') {
    content = <SidechainActivity active={sorted} onBundle={(slot, m6id) => showWithdrawals(slot, m6id)} />;
  } else if (tab === 'Starters') {
    content = <Starters />;
  } else if (phone) {
    content = slotList;
  } else {
    content = <Card className="flex min-h-0 min-w-0 flex-1 flex-col gap-4 overflow-y-auto p-4">{slotBody}</Card>;
  }

  return (
    <>
      {slots.error && (
        <div className="flex shrink-0 flex-col items-start gap-2">
          <InlineError>{errorText(slots.error)}</InlineError>
          <Button variant="secondary" onClick={() => void queryClient.invalidateQueries({ queryKey: keys.slots })}>
            Retry connection
          </Button>
        </div>
      )}
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        {!phone && slotList}
        <div className="flex min-h-0 min-w-0 flex-1 flex-col gap-3">
          <div role="tablist" aria-label="Sidechain subtabs" className="flex shrink-0 gap-[22px] overflow-x-auto border-b border-line px-1 [scrollbar-width:none]">
            {subtabs.map((t) => (
              <button
                key={t}
                type="button"
                role="tab"
                aria-selected={t === tab}
                onClick={() => {
                  setTab(t);
                  setHighlight(null);
                }}
                className={cx('relative h-9 shrink-0 text-[13px] whitespace-nowrap', t === tab ? 'text-ink' : 'text-ink-2 hover:text-ink')}
              >
                {t}
                {t === tab && <span className="absolute right-0 bottom-0 left-0 h-[2px] rounded-full bg-accent/60" />}
              </button>
            ))}
          </div>
          {content}
        </div>
      </div>
      {deposit && (
        <Dialog
          title={`Deposit to ${deposit.title}`}
          subtitle={`Slot ${deposit.slot}`}
          onClose={() => setDepositSlot(null)}
          onSubmit={() => {}}
        >
          <DepositForm slot={deposit.slot} name={deposit.title} binary={nodes.bySlot.get(deposit.slot)} compact />
        </Dialog>
      )}
      {withdrawals && (
        <Dialog
          title={`${withdrawals.slot}: ${withdrawals.title}`}
          subtitle="See Withdrawals"
          className="h-[min(640px,calc(100dvh-32px))] w-[900px]"
          onClose={() => setWithdrawalsSlot(null)}
          onSubmit={() => {}}
        >
          <SidechainWithdrawals
            slot={withdrawals.slot}
            name={withdrawals.title}
            highlight={highlight}
            onAck={() => ack(withdrawals.slot)}
          />
        </Dialog>
      )}
      {activation && <ActivationDialog active={sorted} onClose={() => setActivation(false)} />}
      {details && <DetailsDialog info={details} onClose={() => setDetails(null)} />}
      {nodeAction && nodes.byName.get(nodeAction.name) && (
        <NodeDialog
          binary={nodes.byName.get(nodeAction.name) as BinaryStatusMsg}
          kind={nodeAction.kind}
          downloads={nodes.downloads}
          onClose={() => setNodeAction(null)}
        />
      )}
      {settings && nodes.byName.get(settings) && (
        <NodeSettingsDialog
          binary={nodes.byName.get(settings) as BinaryStatusMsg}
          progress={nodes.progress(nodes.byName.get(settings) as BinaryStatusMsg)}
          onUpdate={() => {
            setSettings(null);
            setNodeAction({ name: settings, kind: 'update' });
          }}
          onClose={() => setSettings(null)}
        />
      )}
      {chaintip && <TransactionDialog txid={chaintip} onClose={() => setChaintip(null)} />}
    </>
  );
}

type SlotActions = {
  deposit: (slot: number) => void;
  withdrawals: (slot: number) => void;
  ack: (slot: number) => void;
  details: (info: ListSidechainsResponse_Sidechain) => void;
  node: (binary: BinaryStatusMsg, kind: NodeActionKind) => void;
  settings: (binary: BinaryStatusMsg) => void;
  chaintip: (txid: string) => void;
};

/** The open, start, download, stop and update items of the node of a slot, whichever apply. */
export function nodeMenu(
  binary: BinaryStatusMsg | undefined,
  downloading: boolean,
  node: (binary: BinaryStatusMsg, kind: NodeActionKind) => void,
  open: (path: string) => void,
) {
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

/** Every sidechain slot, one row each: state, number, name and escrow balance. */
function SlotList({
  active,
  showInactive,
  selected,
  loading,
  nodes,
  actions,
  onSelect,
  onAddRemove,
  className,
}: {
  active: Map<number, ListSidechainsResponse_Sidechain>;
  showInactive: boolean;
  selected: number | null;
  loading: boolean;
  nodes: ReturnType<typeof useNodeStatus>;
  actions: SlotActions;
  onSelect?: (slot: number) => void;
  onAddRemove?: () => void;
  className?: string;
}) {
  const network = useNetwork();
  const slots = showInactive
    ? Array.from({ length: slotCount }, (_, i) => i)
    : [...active.keys()].sort((a, b) => a - b);
  const router = useRouter();
  const open = (path: string) => router.push(path);
  let body: ReactNode;
  if (loading) {
    body = <div className="px-4 py-3 text-[13px] text-ink-2">Waiting for enforcer to become available..</div>;
  } else if (slots.length === 0) {
    body = <div className="m-auto py-6 text-[13px] text-ink-2">No active sidechains</div>;
  } else {
    body = slots.map((slot) => {
      const info = active.get(slot);
      if (!info) {
        return (
          <div key={slot} role="row" className="flex h-8 shrink-0 items-center gap-2 px-3 font-mono text-[12px] text-ink-2/60">
            <span className="w-[7px]" />
            <span className="w-9">{slot}:</span>
            <span>Inactive</span>
          </div>
        );
      }
      const binary = nodes.bySlot.get(slot);
      const status = binary ? nodes.status(binary) : null;
      return (
        <div
          key={slot}
          role="row"
          aria-selected={onSelect ? slot === selected : undefined}
          tabIndex={onSelect ? 0 : undefined}
          onClick={onSelect && (() => onSelect(slot))}
          onKeyDown={
            onSelect &&
            ((e) => {
              if (e.key === 'Enter' || e.key === ' ') {
                e.preventDefault();
                onSelect(slot);
              }
            })
          }
          className={cx(
            'flex h-11 shrink-0 items-center gap-2 px-3 font-mono text-[12px] outline-none md:h-8',
            onSelect && 'cursor-pointer',
            slot === selected ? 'bg-sunken' : onSelect && 'hover:bg-canvas focus-visible:bg-canvas',
          )}
        >
          <span title={status ? [status.label, status.detail].filter(Boolean).join(' ') : undefined} className="flex w-[7px]">
            {status && <StatusDot tone={status.tone} />}
          </span>
          <span className="w-9 shrink-0">{slot}:</span>
          <span className="min-w-0 flex-1 truncate">{info.title}</span>
          <span className="shrink-0">{formatCoin(info.balanceSatoshi)}</span>
          <RowMenu
            label={`${info.title} menu`}
            items={[
              ...nodeMenu(binary, binary ? nodes.progress(binary) !== undefined : false, actions.node, open),
              { label: 'Make deposit', onSelect: () => actions.deposit(slot) },
              { label: 'See withdrawals', onSelect: () => actions.withdrawals(slot) },
              { label: 'ACK withdrawals…', onSelect: () => actions.ack(slot) },
              { label: 'Details', onSelect: () => actions.details(info) },
              ...(info.chaintipTxid !== ''
                ? [{ label: 'Show chaintip transaction', onSelect: () => actions.chaintip(info.chaintipTxid) }]
                : []),
              ...(binary && hasSidechainConf(binary.name)
                ? [{ label: 'Edit configuration', onSelect: () => open(confPath(binary.name)) }]
                : []),
              ...(binary
                ? [
                    { label: 'View logs', onSelect: () => open(logsPath(binary.name)) },
                    { label: 'Node settings', onSelect: () => actions.settings(binary) },
                  ]
                : []),
            ]}
          />
        </div>
      );
    });
  }
  return (
    <Card className={cx('flex min-h-0 w-full shrink-0 flex-col overflow-hidden', className ?? 'md:w-[320px]')}>
      <div className="flex items-center gap-2 px-4 pt-[14px] pb-[10px]">
        <h2 className="flex-1 text-[16px] font-semibold">Sidechains</h2>
        <span className="text-[12px] text-ink-2">{network.ticker.symbol}</span>
      </div>
      <div role="table" aria-label="Sidechain slots" className="flex min-h-0 flex-1 flex-col overflow-y-auto pb-2">
        {body}
      </div>
      {onAddRemove && (
        <div className="shrink-0 border-t border-line p-2">
          <Button variant="secondary" className="w-full" onClick={onAddRemove}>
            Add / Remove
          </Button>
        </div>
      )}
    </Card>
  );
}

/** One line about the selected slot: its name, node state, balance and node buttons. */
function SidechainHeader({
  info,
  binary,
  nodes,
  onNode,
}: {
  info: ListSidechainsResponse_Sidechain;
  binary: BinaryStatusMsg | undefined;
  nodes: ReturnType<typeof useNodeStatus>;
  onNode: (binary: BinaryStatusMsg, kind: NodeActionKind) => void;
}) {
  const network = useNetwork();
  const balance = useChainBalance(binary);
  const state = binary ? nodes.status(binary) : null;
  const progress = binary ? nodes.progress(binary) : undefined;
  const version = binary && /^\d/.test(binary.version) ? `v${binary.version}` : null;
  let action: ReactNode = null;
  if (progress) {
    action = null;
  } else if (binary?.stopping) {
    action = (
      <Button variant="secondary" disabled>
        Stopping...
      </Button>
    );
  } else if (binary?.connected) {
    action = (
      <Button variant="secondary" onClick={() => onNode(binary, 'stop')}>
        Stop
      </Button>
    );
  } else if (binary?.initializing) {
    action = (
      <Button variant="secondary" disabled>
        Launching...
      </Button>
    );
  } else if (binary && !binary.downloaded && binary.downloadable) {
    action = (
      <Button variant="secondary" onClick={() => onNode(binary, 'download')}>
        Download
      </Button>
    );
  } else if (binary?.downloaded && !binary.unavailable) {
    action = (
      <Button variant="secondary" onClick={() => onNode(binary, 'start')}>
        Start
      </Button>
    );
  }
  return (
    <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
      <div className="flex min-w-0 flex-1 flex-wrap items-center gap-x-3 gap-y-1">
        <span className="text-[13px] font-semibold">
          {info.slot}: {info.title}
        </span>
        {version && <span className="text-[12px] text-ink-2">{version}</span>}
        {binary && progress ? (
          <DownloadBar label={binary.downloaded ? 'Updating' : 'Downloading'} progress={progress} />
        ) : (
          state && <StatusCell tone={state.tone} label={state.label} detail={state.detail} />
        )}
        {binary?.updateAvailable && !progress && (
          <button type="button" className="text-[12px] text-ink-2 hover:text-ink" onClick={() => onNode(binary, 'update')}>
            Update available
          </button>
        )}
        {balance.data && (
          <span className="text-[12px] text-ink-2">
            Your balance {formatCoin(balance.data.confirmedSats, network.ticker.symbol)}
          </span>
        )}
      </div>
      {action}
      {binary?.connected && (
        <Link
          href={chainPath(binary.name)}
          className="inline-flex h-9 items-center justify-center rounded-control bg-sunken px-4 text-[14px] font-semibold hover:bg-sunken/90"
        >
          Open
        </Link>
      )}
    </div>
  );
}

/** The fields of a sidechain as its proposal declared them. */
function DetailsDialog({ info, onClose }: { info: ListSidechainsResponse_Sidechain; onClose: () => void }) {
  const hash = (label: string, value: string) => (
    <DetailLine
      label={label}
      title={value}
      value={
        <button type="button" className="font-mono break-all hover:text-accent" onClick={() => void copyText(value)}>
          {value}
        </button>
      }
    />
  );
  return (
    <Dialog title="Sidechain Details" className="w-[640px]" onClose={onClose} onSubmit={onClose}>
      <DetailGroup>
        <DetailLine label="Number" value={`${info.slot}`} />
        <DetailLine label="Title" value={info.title} />
        <DetailLine label="Description" value={info.description} />
        <DetailLine label="Version" value={`${info.nversion}`} />
        {hash('Hash ID 1', info.hashid1)}
        {hash('Hash ID 2', info.hashid2)}
      </DetailGroup>
    </Dialog>
  );
}

/** The active sidechain slots, for the homepage. */
export function SidechainsCompact() {
  const slots = useSlots();
  const nodes = useNodeStatus();
  const router = useRouter();
  const [deposit, setDeposit] = useState<number | null>(null);
  const [withdrawals, setWithdrawals] = useState<number | null>(null);
  const [details, setDetails] = useState<ListSidechainsResponse_Sidechain | null>(null);
  const [nodeAction, setNodeAction] = useState<{ name: string; kind: NodeActionKind } | null>(null);
  const [settings, setSettings] = useState<string | null>(null);
  const [chaintip, setChaintip] = useState<string | null>(null);
  const active = slots.data ?? new Map<number, ListSidechainsResponse_Sidechain>();
  const depositInfo = deposit !== null ? active.get(deposit) : undefined;
  const withdrawalsInfo = withdrawals !== null ? active.get(withdrawals) : undefined;
  const ack = (slot: number) => router.push(`/sidechains/withdrawal-admin?slot=${slot}`);
  return (
    <>
      <SlotList
        active={active}
        showInactive={false}
        selected={null}
        loading={slots.isPending}
        nodes={nodes}
        actions={{
          deposit: setDeposit,
          withdrawals: setWithdrawals,
          ack,
          details: setDetails,
          node: (binary, kind) => setNodeAction({ name: binary.name, kind }),
          settings: (binary) => setSettings(binary.name),
          chaintip: setChaintip,
        }}
        className="h-[300px]"
      />
      {slots.error && <InlineError>{errorText(slots.error)}</InlineError>}
      {depositInfo && (
        <Dialog title={`Deposit to ${depositInfo.title}`} subtitle={`Slot ${depositInfo.slot}`} onClose={() => setDeposit(null)} onSubmit={() => {}}>
          <DepositForm slot={depositInfo.slot} name={depositInfo.title} binary={nodes.bySlot.get(depositInfo.slot)} compact />
        </Dialog>
      )}
      {withdrawalsInfo && (
        <Dialog
          title={`${withdrawalsInfo.slot}: ${withdrawalsInfo.title}`}
          subtitle="See Withdrawals"
          className="h-[min(640px,calc(100dvh-32px))] w-[900px]"
          onClose={() => setWithdrawals(null)}
          onSubmit={() => {}}
        >
          <SidechainWithdrawals slot={withdrawalsInfo.slot} name={withdrawalsInfo.title} highlight={null} onAck={() => ack(withdrawalsInfo.slot)} />
        </Dialog>
      )}
      {details && <DetailsDialog info={details} onClose={() => setDetails(null)} />}
      {nodeAction && nodes.byName.get(nodeAction.name) && (
        <NodeDialog
          binary={nodes.byName.get(nodeAction.name) as BinaryStatusMsg}
          kind={nodeAction.kind}
          downloads={nodes.downloads}
          onClose={() => setNodeAction(null)}
        />
      )}
      {settings && nodes.byName.get(settings) && (
        <NodeSettingsDialog
          binary={nodes.byName.get(settings) as BinaryStatusMsg}
          progress={nodes.progress(nodes.byName.get(settings) as BinaryStatusMsg)}
          onUpdate={() => {
            setSettings(null);
            setNodeAction({ name: settings, kind: 'update' });
          }}
          onClose={() => setSettings(null)}
        />
      )}
      {chaintip && <TransactionDialog txid={chaintip} onClose={() => setChaintip(null)} />}
    </>
  );
}
