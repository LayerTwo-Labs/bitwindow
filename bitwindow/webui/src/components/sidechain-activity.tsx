'use client';

import { useQueries, useQuery } from '@tanstack/react-query';
import { useMemo, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field } from '@/components/modern/field';
import type { MenuItem } from '@/components/modern/page';
import { Panel } from '@/components/modern/page';
import {
  Amount,
  Button,
  CardError,
  Empty,
  FilterPill,
  GroupTitle,
  Row,
  SkeletonRows,
  ValueRow,
} from '@/components/modern/parts';
import { Receipt } from '@/components/modern/receipt';
import { votesOf } from '@/components/sidechain-withdrawals';
import { TransactionDialog } from '@/components/transaction-dialog';
import { TxidRow } from '@/components/txid-row';
import { copyText } from '@/components/ui';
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
  activityMatches,
  bundleOutpointIds,
  groupActivity,
  mergeActivity,
  paidWithdrawals,
  type SidechainHistory,
  unpaidWithdrawals,
  withdrawalFacts,
} from '@/lib/activity';
import { buildChainApi } from '@/lib/chain-api';
import { slotIconName } from '@/lib/chain-icons';
import { downloadCsv, toCsv } from '@/lib/csv';
import { chainHexColor } from '@/lib/drivechain-events';
import { shortId } from '@/lib/format';
import { useL1History } from '@/lib/labels';
import { publicMode } from '@/lib/mode';
import { moveAmountText, moveReceiptNote, moveReceiptSteps, moveState, moveTitle } from '@/lib/moves';
import { usePhone } from '@/lib/phone';
import { keys, useBinaries, useSidechains } from '@/lib/queries';
import { useBitwindowdClient, useClient, useDrivechaindTransport } from '@/lib/rpc';
import { chainOfSlot, chainTitle, sidechainBinaries } from '@/lib/sidechains';
import type { Ticker } from '@/lib/ticker';
import { useMoney, useMoneyOf } from '@/lib/unit';
import { useOwnThunderAddresses, useWalletTransactions } from '@/lib/wallet-hooks';

/** The withdrawal history of every running sidechain wallet. */
function useSidechainHistories(chains: BinaryStatusMsg[]) {
  const transport = useDrivechaindTransport();
  const explorer = useClient(ExplorerService);
  const validator = useClient(ValidatorService);
  const drivechain = useBitwindowdClient(DrivechainService);
  return useQueries({
    queries: chains.map((binary) => ({
      queryKey: [...keys.chain(binary.name), 'activity'],
      // The withdrawal history reads the sidechain node wallet and the validator, which public mode does not have.
      enabled: !publicMode,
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
          ownAddresses: null,
          transactions: (txs ?? []).map((tx) => ({
            txid: tx.txid,
            amountSats: tx.valueSats,
            feeSats: tx.feeSats,
            confirmations: tx.confirmations ?? 1,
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

/** The Thunder history of the browser wallet, which tells which deposits Thunder credited. */
function useThunderWalletHistory(binaries: BinaryStatusMsg[]): SidechainHistory[] {
  const thunder = binaries.find((b) => b.name === 'thunder' && b.slot > 0);
  const txs = useWalletTransactions('thunder');
  const ownAddresses = useOwnThunderAddresses();
  return useMemo(
    () =>
      thunder && txs.data
        ? [
            {
              key: thunder.name,
              name: chainTitle(thunder),
              slot: thunder.slot,
              live: true,
              ownAddresses,
              transactions: txs.data.map((tx) => ({
                txid: tx.txid,
                amountSats: tx.amountSats,
                feeSats: tx.feeSats ?? 0n,
                confirmations: tx.confirmed ? 1 : 0,
                time: tx.time === undefined ? null : new Date(tx.time * 1000),
              })),
              withdrawals: [],
            },
          ]
        : [],
    [thunder, txs.data, ownAddresses],
  );
}

const useBrowserThunderHistory: (binaries: BinaryStatusMsg[]) => SidechainHistory[] = publicMode
  ? useThunderWalletHistory
  : () => [];

/** The deposits and withdrawals of every sidechain. */
export function useActivity() {
  const l1 = useL1History();
  const binaries = useBinaries();
  const sidechains = useSidechains();
  const wallet = useClient(WalletManagerService);
  const chains = sidechainBinaries(binaries.data ?? []).filter((b) => b.connected && sidechains.data?.has(b.slot));
  const histories = useSidechainHistories(chains);
  const browserHistories = useBrowserThunderHistory(binaries.data ?? []);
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
  const ready = [...histories.map((h) => h.data).filter((h): h is SidechainHistory => h !== undefined), ...browserHistories];
  const items = mergeActivity({
    bitcoin: l1.data ?? [],
    sidechains: ready,
    ownAddresses: own.data ?? null,
    chainName: sidechains.chainName,
  });
  return { items, loaded: l1.isSuccess, error: errors.length > 0 ? errors.join('\n') : null };
}

const kinds: { value: ActivityKind | null; label: string }[] = [
  { value: null, label: 'All Types' },
  { value: 'deposit', label: 'Deposits' },
  { value: 'withdrawal', label: 'Withdrawals' },
];

/** A deposit or a withdrawal of the user as a row. */
export function MoveRow({ item, named, onClick }: { item: ActivityItem; named: boolean; onClick: () => void }) {
  const money = useMoney();
  const phone = usePhone();
  const deposit = item.kind === 'deposit';
  const chain = (deposit ? item.toAccountName : item.accountName) ?? '';
  return (
    <Row
      icon="arrowRightLeft"
      accent={item.pending}
      title={named && !phone ? moveTitle(item) : deposit ? 'Deposit' : 'Withdrawal'}
      subtitle={named && phone ? `${chain} · ${moveState(item)}` : moveState(item)}
      trailing={<Amount value={moveAmountText(item, money)} detail={money.symbol} />}
      chevron
      onClick={onClick}
    />
  );
}

/** The deposits and withdrawals of every sidechain, with a search, filters and a CSV export. */
export function MovesPanel({
  items,
  loaded,
  error,
  onOpen,
  onClose,
}: {
  items: ActivityItem[];
  loaded: boolean;
  error: string | null;
  onOpen: (item: ActivityItem) => void;
  onClose: () => void;
}) {
  const [query, setQuery] = useState('');
  const [slot, setSlot] = useState<number | null>(null);
  const [kind, setKind] = useState<ActivityKind | null>(null);
  const [now] = useState(() => new Date());
  const shown = items.filter(
    (m) => (slot === null || m.slot === slot) && (kind === null || m.kind === kind) && activityMatches(m, query),
  );
  const chains = [...new Map(items.filter((m) => m.slot !== null).map((m) => [m.slot, chainName(m)])).entries()].sort(
    ([a], [b]) => (a ?? 0) - (b ?? 0),
  );
  const menu: MenuItem[] = [
    ...kinds.map((k) => ({ label: k.label, checked: k.value === kind, onSelect: () => setKind(k.value) })),
    { label: 'All Sidechains', checked: slot === null, onSelect: () => setSlot(null) },
    ...chains.map(([s, name]) => ({ label: name, checked: s === slot, onSelect: () => setSlot(s) })),
    {
      label: 'Export CSV',
      onSelect: () => downloadCsv('bitwindow-deposits-and-withdrawals.csv', toCsv(activityCsvHeader, activityCsvRows(shown))),
    },
  ];
  const slotName = chains.find(([s]) => s === slot)?.[1];
  return (
    <Panel title="Your History" onClose={onClose} menu={menu}>
      <Field value={query} onChange={setQuery} placeholder="Search txid, address, note or name" />
      {(slot !== null || kind !== null) && (
        <div className="flex flex-wrap gap-2 pt-3">
          {slot !== null && <FilterPill label={slotName ?? `Slot ${slot}`} onCard onClear={() => setSlot(null)} />}
          {kind !== null && (
            <FilterPill label={kind === 'deposit' ? 'Deposits' : 'Withdrawals'} onCard onClear={() => setKind(null)} />
          )}
        </div>
      )}
      <CardError error={error} />
      {!loaded ? (
        <SkeletonRows label="Loading deposits and withdrawals" />
      ) : shown.length === 0 ? (
        <Empty>{items.length === 0 ? 'No deposits or withdrawals yet' : 'No activity matches'}</Empty>
      ) : (
        groupActivity(shown, now).map((line) =>
          line.item ? (
            <MoveRow key={line.item.id} item={line.item} named={slot === null} onClick={() => onOpen(line.item)} />
          ) : (
            <GroupTitle key={`group:${line.heading}`}>{line.heading}</GroupTitle>
          ),
        )
      )}
    </Panel>
  );
}

function chainName(move: ActivityItem): string {
  return (move.kind === 'deposit' ? move.toAccountName : move.accountName) ?? `Slot ${move.slot}`;
}

/** The receipt of a deposit or a withdrawal: its fees, its bundle and its history. */
export function MoveReceipt({
  item,
  ticker,
  onClose,
  onBack,
  onBundle,
}: {
  item: ActivityItem;
  ticker: Ticker;
  onClose: () => void;
  onBack?: () => void;
  /** Absent for a deposit, which has no bundle. */
  onBundle?: (slot: number, m6id: string) => void;
}) {
  const money = useMoneyOf(ticker);
  const [explore, setExplore] = useState(false);
  const deposit = item.kind === 'deposit';
  const slot = item.slot;
  const bundle = item.withdrawal?.bundleId ?? null;
  const color = slot === null ? undefined : chainHexColor(chainOfSlot(slot));
  const coin = (sats: bigint) => money.coin(sats);
  const openBundle = slot !== null && bundle !== null && onBundle ? () => onBundle(slot, bundle) : null;
  return (
    <>
      <Receipt
        onClose={onClose}
        onBack={onBack}
        menu={[
          { label: 'Copy Amount', onSelect: () => void copyText(moveAmountText(item, money)) },
          { label: 'Copy TXID', onSelect: () => void copyText(item.txid) },
          ...(item.withdrawal
            ? [{ label: 'Copy Outpoint', onSelect: () => void copyText(item.withdrawal?.outpoint ?? '') }]
            : []),
        ]}
        icon={slot === null ? 'arrowRightLeft' : slotIconName(slot)}
        accent={color === undefined}
        color={color}
        title={`${deposit ? 'Deposit' : 'Withdrawal'} of ${coin(item.amountSats)}${item.address ? ' to' : ''}`}
        address={item.address}
        rows={
          <>
            <ValueRow label="Amount" value={money.other(item.amountSats)} />
            {deposit ? (
              <ValueRow label="To" value={item.toAccountName ?? `Slot ${slot}`} />
            ) : (
              <ValueRow label="From" value={item.accountName} />
            )}
            {item.feeSats > 0n && <ValueRow label={deposit ? 'Deposit Fee' : 'Sidechain Fee'} value={coin(item.feeSats)} />}
            {item.mainchainFeeSats > 0n && <ValueRow label="Mainchain Fee" value={coin(item.mainchainFeeSats)} />}
            {item.note && <ValueRow label="Note" value={item.note} />}
            {bundle !== null && openBundle && (
              <ValueRow label="Bundle" value={shortId(bundle)} title={bundle} onClick={openBundle} />
            )}
            <TxidRow txid={item.txid} layer={deposit ? 'l1' : 'sidechain'} />
          </>
        }
        steps={moveReceiptSteps(item, ticker.name)}
        note={moveReceiptNote(item)}
        buttons={
          deposit ? (
            <Button label="View in Explorer" onClick={() => setExplore(true)} />
          ) : (
            openBundle && <Button label="View the Bundle" onClick={openBundle} />
          )
        }
      />
      {explore && <TransactionDialog txid={item.txid} onClose={() => setExplore(false)} />}
    </>
  );
}
