'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { useQueries, useQuery } from '@tanstack/react-query';
import { useMemo, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { SearchListCard } from '@/components/modern/list-card';
import { Columns, type MenuItem, type Pill } from '@/components/modern/page';
import { GroupTitle, IconCircle, RoundButton, Row, ValueRow } from '@/components/modern/parts';
import { Receipt } from '@/components/modern/receipt';
import { CoinAmount } from '@/components/modern/unit';
import { copyText } from '@/components/ui';
import { ExplorerService } from '@/gen/explorer/v1/explorer_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { type ChainWalletTx, useChainApi } from '@/lib/chain-api';
import {
  type ChainEntry,
  chainEntries,
  chainEntriesCsvRows,
  chainEntryDetail,
  chainEntryIcon,
  chainEntryPending,
  chainEntryTitle,
  chainReceiptSteps,
  chainReceiptTitle,
  filterChainEntries,
  groupChainEntries,
  ownFeeSats,
  paidSats,
  sortChainEntries,
} from '@/lib/chain-home';
import { slotIconName, slotTint } from '@/lib/chain-icons';
import { downloadCsv, toCsv } from '@/lib/csv';
import { depositBlocksLeft } from '@/lib/deposit-maturity';
import { chainHexColor } from '@/lib/drivechain-events';
import { shortId } from '@/lib/format';
import { type Period, periods } from '@/lib/l1';
import { keys, useBinaries, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { parsePendingBundle } from '@/lib/sidechains';
import { useMoney } from '@/lib/unit';
import type { WalletTx } from '@/lib/wallet';
import { type ActivityEntryType, type ActivitySort, activitySorts, entryTypes } from '@/lib/wallet-activity';
import { useDepositOutputs, useOwnThunderAddresses, useWalletTransactions } from '@/lib/wallet-hooks';

function chainTxOf(tx: WalletTx): ChainWalletTx {
  return {
    txid: tx.txid,
    valueSats: tx.amountSats,
    feeSats: tx.feeSats ?? 0n,
    blockHeight: tx.blockHeight ?? 0,
    blockTime: BigInt(tx.time ?? 0),
    confirmed: tx.confirmed,
    confirmations: tx.confirmations ?? null,
  };
}

/** What a chain history leaves out, by chain. */
const historyNotes: Record<string, string> = { zside: 'Shielded transfers do not show here.' };

/** The rows of the wallet of the sidechain name, newest first. Thunder reads through the wallet, the others from their node. */
export function useChainHistory(name: string) {
  const api = useChainApi(name);
  const explorer = useClient(ExplorerService);
  const manager = useClient(WalletManagerService);
  const binaries = useBinaries();
  const binary = binaries.data?.find((b) => b.name === name);
  const slot = binary && binary.slot > 0 ? binary.slot : null;
  const walletId = useWallets().data?.activeWalletId ?? '';
  const thunder = name === 'thunder';
  const key = keys.chain(name);
  const walletTxs = useWalletTransactions('thunder');
  const ownThunder = useOwnThunderAddresses();
  const nodeTxs = useQuery({
    queryKey: [...key, 'txs'],
    queryFn: async () => (api?.walletTransactions ? await api.walletTransactions() : null),
    enabled: !thunder && api !== null,
  });
  const overview = useQuery({ queryKey: [...key, 'overview'], queryFn: () => explorer.getOverview({ chain: name }) });
  const bundle = useQuery({
    queryKey: [...key, 'bundle'],
    queryFn: async () => parsePendingBundle(api?.pendingBundleJson ? await api.pendingBundleJson() : ''),
    enabled: api !== null,
  });
  const deposits = useQuery({
    queryKey: [...key, 'deposits', walletId, slot],
    queryFn: async () => (await manager.listSidechainDeposits({ slot: slot ?? 0, walletId })).deposits,
    enabled: slot !== null && walletId !== '',
  });
  const txs = thunder ? walletTxs : nodeTxs;
  const txList = useMemo<ChainWalletTx[]>(
    () => (thunder ? (walletTxs.data ?? []).map(chainTxOf) : (nodeTxs.data ?? [])),
    [thunder, walletTxs.data, nodeTxs.data],
  );
  const lookups = useQueries({
    queries: txList.map((tx) => ({
      queryKey: [...key, 'tx', tx.txid, tx.confirmed],
      queryFn: async () => {
        try {
          return (await explorer.getTransaction({ chain: name, txid: tx.txid })).transaction ?? null;
        } catch (e) {
          // The node keeps no transaction index, so an old transaction has no details.
          if (ConnectError.from(e).code === Code.NotFound) {
            return null;
          }
          throw e;
        }
      },
      staleTime: tx.confirmed ? Infinity : 0,
    })),
  });
  const blockTimes = useMemo(() => {
    const out = new Map<number, Date>();
    for (const b of overview.data?.blocks ?? []) {
      if (b.blockTime > 0n) {
        out.set(b.height, new Date(Number(b.blockTime) * 1000));
      }
    }
    return out;
  }, [overview.data]);
  const hasHistory = thunder || api?.walletTransactions !== undefined;
  const entries = chainEntries({
    txs: txList,
    lookups: lookups.map((l) => l.data ?? null),
    deposits: deposits.data ?? [],
    bundleTxids: bundle.data?.txids ?? new Set(),
    blockTimes,
    hasHistory,
    ownAddresses: thunder ? ownThunder : null,
  });
  const failed = txs.error ?? deposits.error ?? lookups.find((l) => l.error)?.error;
  const loading = hasHistory ? txs.isPending : deposits.isPending && slot !== null && walletId !== '';
  return { entries, loading, error: failed ? errorText(failed) : null, note: historyNotes[name] ?? null };
}

/** One row of the Activity of a chain. */
export function EntryRow({ entry: e, l1, now, onOpen }: { entry: ChainEntry; l1: string; now: Date; onOpen: () => void }) {
  return (
    <Row
      icon={chainEntryIcon(e)}
      leading={e.arriving ? <IconCircle icon={slotIconName(e.arriving.slot)} className={slotTint(e.arriving.slot)} /> : undefined}
      accent={chainEntryPending(e)}
      title={chainEntryTitle(e, l1)}
      titleClassName={e.dropped ? 'text-ink-2' : undefined}
      subtitle={chainEntryDetail(e, now)}
      trailing={<CoinAmount sats={e.sats} signed className={e.dropped ? 'text-ink-2' : undefined} />}
      onClick={onOpen}
    />
  );
}

/** The rows of the Activity of a chain under their group headings. */
export function EntryGroups({
  groups,
  l1,
  now,
  onOpen,
}: {
  groups: [string, ChainEntry[]][];
  l1: string;
  now: Date;
  onOpen: (txid: string) => void;
}) {
  return groups.map(([heading, rows]) => (
    <section key={heading} aria-label={heading}>
      <GroupTitle>{heading}</GroupTitle>
      <ul className="flex flex-col">
        {rows.map((e) => (
          <li key={e.txid}>
            <EntryRow entry={e} l1={l1} now={now} onOpen={() => onOpen(e.txid)} />
          </li>
        ))}
      </ul>
    </section>
  ));
}

/** The receipt of one transaction of a sidechain wallet. */
export function EntryReceipt({
  entry: e,
  chain,
  onClose,
}: {
  entry: ChainEntry;
  chain: string;
  onClose: () => void;
}) {
  const money = useMoney();
  const now = new Date();
  const incoming = e.sats >= 0n;
  const fee = ownFeeSats(e);
  const paid = paidSats(e);
  const feeOnly = !incoming && -e.sats <= fee;
  const color = chainHexColor(chain);
  const deposits = useDepositOutputs(chain === 'bitnames' ? 'bitnames' : 'thunder');
  const maturity =
    deposits && (chain === 'thunder' || chain === 'bitnames')
      ? depositBlocksLeft(e.txid, deposits.outputs, deposits.l1Tip, chain === 'thunder' && e.kind === 'deposit' && e.arriving === null)
      : null;
  return (
    <Receipt
      onClose={onClose}
      menu={[
        { label: 'Copy TXID', onSelect: () => void copyText(e.txid) },
        { label: 'Copy Amount', onSelect: () => void copyText(money.signed(e.sats)) },
      ]}
      icon={incoming ? 'arrowDown' : 'arrowUp'}
      accent={color === undefined}
      color={color}
      title={chainReceiptTitle(e, money.coin(paid))}
      address={e.address}
      rows={
        <>
          <ValueRow label="Amount" value={money.other(paid)} />
          {fee > 0n && !feeOnly ? (
            <ValueRow label="Fee" value={money.coin(fee)} />
          ) : (
            !incoming && !feeOnly && <ValueRow label="Fee" value="Part of the amount" />
          )}
          <ValueRow label="TXID" value={shortId(e.txid)} title={e.txid} onClick={() => void copyText(e.txid)} />
        </>
      }
      steps={chainReceiptSteps(e, now, maturity)}
    />
  );
}

/** The Activity page of a sidechain: every row of its wallet under day headings, with a search, filters and a CSV export. */
export function ChainActivityPage({ name }: { name: string }) {
  const { ticker } = useMoney();
  const { entries, loading, error, note } = useChainHistory(name);
  const [open, setOpen] = useState<string | null>(null);
  const [query, setQuery] = useState('');
  const [type, setType] = useState<ActivityEntryType | null>(null);
  const [period, setPeriod] = useState<Period>('all');
  const [sort, setSort] = useState<{ by: ActivitySort; ascending: boolean }>({ by: 'date', ascending: false });
  const now = new Date();
  const l1 = ticker.name;
  const shown = sortChainEntries(filterChainEntries(entries, { query, type, period, now, l1 }), sort.by, sort.ascending, l1);
  const grouped = sort.by === 'date' && !sort.ascending;

  const filter: MenuItem[] = [
    { label: 'All Types', checked: type === null, onSelect: () => setType(null) },
    ...entryTypes.map((t) => ({ label: t.label, checked: type === t.type, onSelect: () => setType(t.type) })),
    ...periods.map((p) => ({ label: p.label, checked: period === p.value, onSelect: () => setPeriod(p.value) })),
    ...activitySorts.map((s) => ({
      label: sort.by === s.sort ? `${s.label} ${sort.ascending ? '↑' : '↓'}` : s.label,
      checked: sort.by === s.sort,
      onSelect: () => setSort({ by: s.sort, ascending: s.sort !== sort.by || !sort.ascending }),
    })),
  ];
  const pills: Pill[] = [
    ...(type ? [{ label: entryTypes.find((t) => t.type === type)?.label ?? '', onClear: () => setType(null) }] : []),
    ...(period !== 'all'
      ? [{ label: periods.find((p) => p.value === period)?.label ?? '', onClear: () => setPeriod('all') }]
      : []),
  ];
  const row = (e: ChainEntry) => (
    <EntryRow key={e.txid} entry={e} l1={l1} now={now} onOpen={() => setOpen(e.txid)} />
  );
  const lines = grouped
    ? groupChainEntries(shown, now).flatMap(([heading, rows]) => [
        <GroupTitle key={`group:${heading}`}>{heading}</GroupTitle>,
        ...rows.map(row),
      ])
    : shown.map(row);
  const exportCsv = () => {
    const [header, ...rows] = chainEntriesCsvRows(shown, l1, now);
    downloadCsv('bitwindow-activity.csv', toCsv(header, rows));
  };
  const selected = open === null ? undefined : entries.find((e) => e.txid === open);

  return (
    <Columns
      panel={selected && <EntryReceipt entry={selected} chain={name} onClose={() => setOpen(null)} />}
    >
      <SearchListCard
        title="Activity"
        level={1}
        query={query}
        onQuery={setQuery}
        searchHint="Search txid, address, amount, note or name"
        actions={<RoundButton icon="externalLink" label="Export CSV" onCard onClick={exportCsv} />}
        filter={filter}
        pills={pills}
        loading={loading ? 'Waiting for the wallet history' : null}
        error={error}
        empty={entries.length === 0 ? 'No activity yet' : 'No activity matches'}
        note={note}
      >
        {lines}
      </SearchListCard>
    </Columns>
  );
}
