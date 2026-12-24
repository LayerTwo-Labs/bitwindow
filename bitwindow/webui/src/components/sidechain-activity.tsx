'use client';

import { useQueries, useQuery } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { CaretDownIcon, SearchIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import {
  AmountBlock,
  Button,
  Card,
  DetailGroup,
  DetailLine,
  DotsMenu,
  InlineError,
  Menu,
  RowMenu,
  SidePanel,
  StatusCell,
  StatusChip,
  copyText,
  cx,
} from '@/components/ui';
import { ValidatorService } from '@/gen/cusf/mainchain/v1/validator_pb';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { ExplorerService } from '@/gen/explorer/v1/explorer_pb';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  type ActivityItem,
  type ActivityKind,
  activityCsvHeader,
  activityCsvRows,
  activityTitle,
  bitcoinAccountKey,
  bundleOutpointIds,
  filterActivity,
  groupActivity,
  leavesWallet,
  mergeActivity,
  moveSteps,
  type MoveStep,
  type SidechainHistory,
  shortMiddle,
  paidWithdrawals,
  unpaidWithdrawals,
  withdrawalFacts,
} from '@/lib/activity';
import { buildChainApi } from '@/lib/chain-api';
import { downloadCsv, toCsv } from '@/lib/csv';
import { formatClock, formatCoin, formatDay, formatTime, groupThousands, shortId } from '@/lib/format';
import { type Period, periods } from '@/lib/l1';
import { usePhone } from '@/lib/phone';
import { useL1History } from '@/lib/labels';
import { keys, useBinaries, useNetwork, useSidechains } from '@/lib/queries';
import { useBitwindowdClient, useClient, useDrivechaindTransport } from '@/lib/rpc';
import { chainTitle, sidechainBinaries } from '@/lib/sidechains';
import { votesOf } from '@/components/sidechain-withdrawals';

/** The withdrawal history of every running sidechain wallet. */
function useSidechainHistories(chains: BinaryStatusMsg[]) {
  const transport = useDrivechaindTransport();
  const explorer = useClient(ExplorerService);
  const validator = useClient(ValidatorService);
  const drivechain = useBitwindowdClient(DrivechainService);
  return useQueries({
    queries: chains.map((binary) => ({
      queryKey: [...keys.chain(binary.name), 'activity'],
      refetchInterval: 10_000,
      queryFn: async (): Promise<SidechainHistory> => {
        const api = buildChainApi(binary.name, transport);
        const [utxos, stxos, pending, proposed, bundles, proposals, info, txs] = await Promise.all([
          api?.walletUtxosJson ? api.walletUtxosJson() : Promise.resolve('[]'),
          api?.walletStxosJson ? api.walletStxosJson() : Promise.resolve('[]'),
          api?.pendingBundleJson ? api.pendingBundleJson() : Promise.resolve(''),
          explorer.getWithdrawals({ chain: binary.name }),
          drivechain.listWithdrawals({ sidechainId: binary.slot }),
          validator.getWithdrawalBundleProposals({ sidechainId: binary.slot }),
          validator.getChainInfo({}),
          api?.walletTransactions ? api.walletTransactions() : Promise.resolve(null),
        ]);
        const votes = new Map<string, number>();
        for (const p of proposals.proposals) {
          if (p.m6id?.hex !== undefined && p.voteCount !== undefined) {
            votes.set(p.m6id.hex.toLowerCase(), p.voteCount);
          }
        }
        return {
          key: binary.name,
          name: chainTitle(binary),
          slot: binary.slot,
          live: txs !== null,
          transactions: (txs?.transactions ?? []).map((tx) => ({
            txid: tx.txid,
            amountSats: tx.valueSats,
            feeSats: tx.feeSats,
            confirmations: !tx.confirmed
              ? 0
              : txs && txs.tipHeight > 0 && tx.blockHeight > 0
                ? txs.tipHeight - tx.blockHeight + 1
                : 1,
            time: tx.blockTime > 0n ? new Date(Number(tx.blockTime) * 1000) : null,
          })),
          withdrawals: withdrawalFacts({
            mine: [...unpaidWithdrawals(utxos), ...paidWithdrawals(stxos)],
            proposed: bundleOutpointIds(pending),
            proposedM6id: proposed.bundle?.present ? proposed.bundle.m6id : null,
            bundles: bundles.bundles,
            votes: (m6id) => votesOf(votes, m6id),
            threshold: info.bip300Constants?.withdrawalBundleInclusionThreshold ?? 0,
          }),
        };
      },
    })),
  });
}

/** The deposits and withdrawals of every sidechain. */
export function useActivity() {
  const l1 = useL1History();
  const binaries = useBinaries();
  const sidechains = useSidechains();
  const wallet = useClient(WalletManagerService);
  const chains = sidechainBinaries(binaries.data ?? []).filter((b) => b.connected && sidechains.data?.has(b.slot));
  const histories = useSidechainHistories(chains);
  const own = useQuery({
    queryKey: [...keys.addresses, 'own'],
    queryFn: async () => new Set((await wallet.listReceiveAddresses({})).addresses.map((a) => a.address)),
  });
  const errors = [
    l1.error ? errorText(l1.error) : null,
    l1.labelsError ? `Could not read the notes and labels: ${errorText(l1.labelsError)}` : null,
    own.error ? `Could not read the wallet addresses: ${errorText(own.error)}` : null,
    ...histories.map((h, i) => (h.error ? `${chainTitle(chains[i])} withdrawals: ${errorText(h.error)}` : null)),
  ].filter((e): e is string => e !== null);
  const ready = histories.map((h) => h.data).filter((h): h is SidechainHistory => h !== undefined);
  const items = mergeActivity({
    bitcoin: l1.data ?? [],
    sidechains: ready,
    ownAddresses: own.data ?? null,
    chainName: sidechains.chainName,
  });
  return { items, loaded: l1.isSuccess, error: errors.length > 0 ? errors.join('\n') : null };
}

const kinds: { value: ActivityKind | null; label: string }[] = [
  { value: null, label: 'All types' },
  { value: 'deposit', label: 'Deposits' },
  { value: 'withdrawal', label: 'Withdrawals' },
];

function FilterMenu<T>({
  label,
  value,
  items,
  onChange,
}: {
  label: string;
  value: T;
  items: { value: T; label: string }[];
  onChange: (value: T) => void;
}) {
  return (
    <Menu
      items={items.map((i) => ({ label: i.label, checked: i.value === value, onSelect: () => onChange(i.value) }))}
      trigger={(toggle) => (
        <button
          type="button"
          aria-label={label}
          onClick={toggle}
          className="flex h-8 items-center gap-1.5 rounded-control bg-sunken px-[10px] text-[13px] font-semibold whitespace-nowrap"
        >
          {items.find((i) => i.value === value)?.label}
          <CaretDownIcon size={12} className="text-ink-2" />
        </button>
      )}
    />
  );
}

const columns = 'grid grid-cols-[minmax(160px,1fr)_156px_110px_150px_30px] items-center';

/** The deposits and withdrawals of every sidechain, with filters and the receipt of the picked row. */
export function SidechainActivity({
  active,
  onBundle,
}: {
  active: { slot: number; title: string }[];
  onBundle: (slot: number, m6id: string) => void;
}) {
  const { items: moves, loaded, error } = useActivity();
  const network = useNetwork();
  const phone = usePhone();
  const [search, setSearch] = useState('');
  const [slot, setSlot] = useState<number | null>(null);
  const [kind, setKind] = useState<ActivityKind | null>(null);
  const [period, setPeriod] = useState<Period>('all');
  const [selected, setSelected] = useState<string | null>(null);
  const [now] = useState(() => new Date());
  const unit = network.ticker.symbol;
  const items = filterActivity(moves, { slot, kind, period, query: search, now });
  const lines = groupActivity(items, now);
  const picked = moves.find((i) => i.id === selected) ?? null;
  const slotItems = [
    { value: null as number | null, label: 'All sidechains' },
    ...active.map((s) => ({ value: s.slot as number | null, label: s.title })),
  ];

  let body: ReactNode;
  if (!loaded) {
    body = <div className="px-[18px] py-4 text-[13px] text-ink-2">Waiting for the wallet history</div>;
  } else if (lines.length === 0) {
    body = (
      <div className="px-[18px] py-4 text-[13px] text-ink-2">
        {items.length === moves.length ? 'No sidechain activity yet' : 'No activity matches'}
      </div>
    );
  } else {
    body = lines.map((line) =>
      line.heading !== undefined ? (
        <div key={`heading:${line.heading}`} className="mx-2 flex h-9 shrink-0 items-end px-[10px] pb-1.5 text-[12px] font-semibold text-ink-2">
          {line.heading}
        </div>
      ) : (
        <ActivityRow
          key={line.item.id}
          item={line.item}
          unit={unit}
          selected={line.item.id === selected}
          onSelect={() => setSelected(line.item.id === selected ? null : line.item.id)}
        />
      ),
    );
  }

  return (
    <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
      <Card className={cx('flex min-h-0 min-w-0 flex-1 flex-col', phone && picked && 'hidden')}>
        <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
          <label className="flex h-8 w-full items-center gap-2 rounded-control bg-sunken px-[10px] text-ink-2 sm:w-[260px]">
            <SearchIcon size={14} />
            <input
              aria-label="Search activity"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Search txid, address, note, name"
              spellCheck={false}
              className="min-w-0 flex-1 bg-transparent text-[16px] text-ink outline-none sm:text-[13px]"
            />
          </label>
          <FilterMenu label="Sidechain filter" value={slot} items={slotItems} onChange={setSlot} />
          <FilterMenu label="Type filter" value={kind} items={kinds} onChange={setKind} />
          <FilterMenu label="Date filter" value={period} items={periods} onChange={setPeriod} />
          <Button
            variant="ghost"
            className="h-8 px-3"
            disabled={items.length === 0}
            onClick={() => downloadCsv('bitwindow-sidechain-activity.csv', toCsv(activityCsvHeader, activityCsvRows(items)))}
          >
            Export CSV
          </Button>
        </div>
        {error && (
          <div className="px-4 pb-2 whitespace-pre-line">
            <InlineError>{error}</InlineError>
          </div>
        )}
        <div role="table" aria-label="Sidechain activity" className="flex min-h-0 flex-1 flex-col overflow-auto pb-2">
          <div className="flex min-w-max flex-1 flex-col">
            <div
              role="row"
              className={cx(columns, 'sticky top-0 z-10 mx-2 h-[30px] shrink-0 border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2')}
            >
              <span>Activity</span>
              <span>Status</span>
              <span>Date</span>
              <span className="text-right">Amount</span>
              <span />
            </div>
            {body}
          </div>
        </div>
      </Card>
      {picked && (
        <ActivityReceipt
          key={picked.id}
          item={picked}
          unit={unit}
          onBundle={onBundle}
          onClose={() => setSelected(null)}
        />
      )}
    </div>
  );
}

function amountText(item: ActivityItem): string {
  const text = formatCoin(item.amountSats);
  return leavesWallet(item) ? `-${text}` : text;
}

function activityMenu(item: ActivityItem) {
  return [
    { label: 'Copy TXID', onSelect: () => void copyText(item.txid) },
    ...(item.address ? [{ label: 'Copy address', onSelect: () => void copyText(item.address as string) }] : []),
  ];
}

function ActivityRow({
  item,
  unit,
  selected,
  onSelect,
}: {
  item: ActivityItem;
  unit: string;
  selected: boolean;
  onSelect: () => void;
}) {
  return (
    <div
      role="row"
      aria-selected={selected}
      tabIndex={0}
      onClick={onSelect}
      onKeyDown={(e) => {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault();
          onSelect();
        }
      }}
      className={cx(
        columns,
        'mx-2 h-[55px] shrink-0 cursor-pointer border-b border-sunken px-[10px] outline-none',
        selected ? 'bg-sunken' : 'hover:bg-canvas focus-visible:bg-canvas',
      )}
    >
      <div className="flex min-w-0 flex-col pr-3">
        <span className="truncate text-[13px] font-semibold">{activityTitle(item)}</span>
        <span className="truncate text-[12px] text-ink-2">{shortId(item.txid)}</span>
      </div>
      <StatusCell tone={item.tone} label={item.status} detail={item.statusDetail || undefined} />
      <div className="flex flex-col">
        {item.time ? (
          <>
            <span className="text-[13px]">{formatDay(item.time)}</span>
            <span className="text-[12px] text-ink-2">{formatClock(item.time)}</span>
          </>
        ) : (
          <span className="text-[13px] text-ink-2">—</span>
        )}
      </div>
      <div className="flex flex-col items-end">
        <span className="text-[13px] font-semibold">{amountText(item)}</span>
        <span className="text-[12px] text-ink-2">{unit}</span>
      </div>
      <RowMenu label="Activity menu" items={activityMenu(item)} />
    </div>
  );
}

function StepIcon({ step }: { step: MoveStep }) {
  if (step.state === 'done') {
    return (
      <svg width={16} height={16} viewBox="0 0 16 16" aria-hidden="true" className="mt-px shrink-0">
        <circle cx="8" cy="8" r="7" fill="none" stroke="currentColor" strokeWidth="1.5" />
        <path d="M5 8.2l2 2 4-4.2" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    );
  }
  if (step.state === 'current') {
    return (
      <svg width={16} height={16} viewBox="0 0 16 16" aria-hidden="true" className="mt-px shrink-0">
        <circle cx="8" cy="8" r="7" fill="none" stroke="currentColor" strokeWidth="1.5" />
        <path d="M8 4.5V8l2.5 1.5" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" />
      </svg>
    );
  }
  return (
    <svg width={16} height={16} viewBox="0 0 16 16" aria-hidden="true" className="mt-px shrink-0 text-ink-2">
      <circle cx="8" cy="8" r="7" fill="none" stroke="currentColor" strokeWidth="1.5" />
    </svg>
  );
}

/** The receipt of one activity row: amount, status, progress and the details. */
function ActivityReceipt({
  item,
  unit,
  onBundle,
  onClose,
}: {
  item: ActivityItem;
  unit: string;
  onBundle: (slot: number, m6id: string) => void;
  onClose: () => void;
}) {
  const w = item.withdrawal;
  const bundle = w?.bundleId ?? null;
  const fee = (sats: bigint) => formatCoin(sats, unit);
  return (
    <SidePanel title={activityTitle(item)} onClose={onClose} actions={<DotsMenu label="Activity menu" items={activityMenu(item)} />}>
      <div className="flex flex-col gap-3">
        <AmountBlock amount={`${amountText(item)} ${unit}`} subunits={`${groupThousands(item.amountSats)} sats`} />
        <StatusChip tone={item.tone} label={item.statusDetail ? `${item.status} · ${item.statusDetail}` : item.status} />
      </div>
      <div className="flex flex-col gap-2">
        <div className="text-[13px] font-semibold">Progress</div>
        <div className="flex flex-col gap-[14px]">
          {moveSteps(item).map((step) => (
            <div key={step.title} className="flex items-start gap-2.5">
              <StepIcon step={step} />
              <div className="flex min-w-0 flex-col">
                <span className={cx('text-[13px] font-semibold break-words', step.state === 'next' && 'text-ink-2')}>{step.title}</span>
                {step.detail && <span className="text-[12px] text-ink-2">{step.detail}</span>}
              </div>
            </div>
          ))}
        </div>
      </div>
      <DetailGroup title="Details">
        <DetailLine label="From" value={item.slot !== null && item.kind === 'withdrawal' ? `${item.accountName} · slot ${item.slot}` : item.accountName} />
        <DetailLine
          label="To"
          value={
            item.kind === 'withdrawal'
              ? shortMiddle(item.address ?? '')
              : item.toAccount === bitcoinAccountKey
                ? 'Bitcoin wallet'
                : (item.toAccountName ?? '')
          }
          title={item.kind === 'withdrawal' ? (item.address ?? undefined) : undefined}
        />
        {item.time && <DetailLine label="Date" value={formatTime(item.time)} />}
        {item.feeSats > 0n && <DetailLine label={item.kind === 'withdrawal' ? 'Sidechain fee' : 'Deposit fee'} value={fee(item.feeSats)} />}
        {item.mainchainFeeSats > 0n && <DetailLine label="Mainchain fee" value={fee(item.mainchainFeeSats)} />}
        <DetailLine
          label="TXID"
          title={item.txid}
          value={
            <button type="button" className="hover:text-accent" onClick={() => void copyText(item.txid)}>
              {shortId(item.txid)}
            </button>
          }
        />
        {bundle !== null && item.slot !== null && (
          <DetailLine
            label="Bundle"
            title={bundle}
            value={
              <button type="button" className="underline hover:text-accent" onClick={() => onBundle(item.slot as number, bundle)}>
                {shortId(bundle)}
              </button>
            }
          />
        )}
        {item.note && <DetailLine label="Note" value={item.note} />}
      </DetailGroup>
      <p className="text-[12px] text-ink-2">
        {item.kind === 'withdrawal'
          ? 'You cannot cancel a withdrawal. A click on the bundle opens it in See Withdrawals.'
          : 'You cannot cancel a deposit.'}
      </p>
    </SidePanel>
  );
}
