'use client';

import { ConnectError } from '@connectrpc/connect';
import { useQuery } from '@tanstack/react-query';
import { useState } from 'react';
import { ActivityRow, useL1Activity } from '@/components/activity-card';
import { SearchListCard } from '@/components/modern/list-card';
import { Columns, type MenuItem, type Pill } from '@/components/modern/page';
import { Card, GroupTitle, RoundButton, ValueRow } from '@/components/modern/parts';
import { useWalletPanels } from '@/components/wallet-receipt';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { downloadCsv, toCsv } from '@/lib/csv';
import { timeAgo } from '@/lib/format';
import { type Period, periods } from '@/lib/l1';
import { useSearchParams } from '@/lib/navigation';
import { keys, useUtxos } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { useMoney } from '@/lib/unit';
import {
  type ActivityEntryType,
  type ActivitySort,
  activitySorts,
  entriesCsvRows,
  entryTypes,
  filterEntries,
  groupEntries,
  sortEntries,
} from '@/lib/wallet-activity';
import { useWalletBalance, useWalletTransactions } from '@/lib/wallet-hooks';

export function errorText(err: unknown): string {
  return ConnectError.from(err).rawMessage;
}

/** The stats of the L1 wallet. */
function WalletSummary() {
  const money = useMoney();
  const balance = useWalletBalance('l1');
  const txs = useWalletTransactions('l1');
  const utxos = useUtxos();
  const wallet = useClient(WalletManagerService);
  const [since] = useState(() => BigInt(Math.floor(Date.now() / 1000) - 30 * 86400));
  const deposits = useQuery({
    queryKey: [...keys.depositTotals, since.toString()],
    queryFn: () => wallet.getSidechainDepositTotals({ sinceUnix: since }),
  });
  const [now] = useState(() => new Date());
  const coin = (failed: unknown, sats: bigint | undefined) => (failed ? '-' : sats === undefined ? '…' : money.coin(sats));
  const fees = txs.data?.filter((tx) => tx.amountSats < 0n).reduce((sum, tx) => sum + (tx.feeSats ?? 0n), 0n);
  const addresses = new Set((utxos.data ?? []).map((u) => u.address)).size;
  const newest = txs.data?.find((tx) => tx.time !== undefined)?.time;
  return (
    <>
      <ValueRow label="Balance" value={coin(balance.error, balance.data?.confirmedSats)} />
      <ValueRow label="Unconfirmed" value={coin(balance.error, balance.data?.pendingSats)} />
      {!balance.error && (balance.data?.maturingSats ?? 0n) > 0n && (
        <ValueRow label="Maturing" value={coin(null, balance.data?.maturingSats)} />
      )}
      <ValueRow label="Lifetime Fees" value={coin(txs.error, fees)} />
      <ValueRow
        label="UTXOs"
        value={
          utxos.error
            ? '-'
            : utxos.data
              ? `${utxos.data.length} on ${addresses} address${addresses === 1 ? '' : 'es'}`
              : '…'
        }
      />
      <ValueRow label="Sidechain Deposits" value={coin(deposits.error, deposits.data?.totalSats)} />
      <ValueRow label="Last 30 Days" value={coin(deposits.error, deposits.data?.recentSats)} />
      <ValueRow
        label="Last Activity"
        value={txs.error ? '-' : !txs.data ? '…' : newest ? timeAgo(new Date(newest * 1000), now) : 'None'}
      />
    </>
  );
}

/** The Activity page of the L1 wallet. */
export function L1Overview() {
  const params = useSearchParams();
  const { entries, loading, error, walletId } = useL1Activity();
  const panels = useWalletPanels(entries, walletId, params.get('tx'));
  const [query, setQuery] = useState('');
  const [type, setType] = useState<ActivityEntryType | null>(null);
  const [period, setPeriod] = useState<Period>('all');
  const [sort, setSort] = useState<{ by: ActivitySort; ascending: boolean }>({ by: 'date', ascending: false });
  const now = new Date();
  const shown = sortEntries(filterEntries(entries, { query, type, period, now }), sort.by, sort.ascending);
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
  const row = (entry: (typeof shown)[number]) => (
    <ActivityRow key={entry.id} entry={entry} now={now} onClick={() => panels.open(entry)} />
  );
  const lines = grouped
    ? groupEntries(shown, now).flatMap(([heading, rows]) => [<GroupTitle key={`group:${heading}`}>{heading}</GroupTitle>, ...rows.map(row)])
    : shown.map(row);
  const exportCsv = () => {
    const [header, ...rows] = entriesCsvRows(shown);
    downloadCsv('bitwindow-l1-activity.csv', toCsv(header, rows));
  };

  return (
    <Columns
      side={
        <Card title="Your Wallet">
          <WalletSummary />
        </Card>
      }
      panel={panels.panel}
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
      >
        {lines}
      </SearchListCard>
      {panels.dialog}
    </Columns>
  );
}
