'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useMemo, useState } from 'react';
import { useConsolidationRuns } from '@/components/consolidation-store';
import { DenyPanel } from '@/components/deniability';
import { errorText } from '@/components/l1-overview';
import { Fields, SavedRow } from '@/components/modern/field';
import { ListCard, type MenuItem, Panel, type Pill, ToolPage } from '@/components/modern/page';
import {
  Amount,
  BigValue,
  Button,
  Card,
  CardError,
  GroupTitle,
  Link,
  Row,
  SumRow,
  shortOutput,
  ValueRow,
} from '@/components/modern/parts';
import { copyText, cx, Menu } from '@/components/ui';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { type UnspentOutput, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { receiveLabels, useAddressBook } from '@/lib/address-book';
import { denialCoin, denialStatus, denialStatusWithHops } from '@/lib/deniability';
import { useDenials } from '@/lib/deniability-queries';
import { confirmationsText, formatCoin, formatDateTime, formatDay, shortAddress } from '@/lib/format';
import { inPeriod, type Period, periods, walletPath } from '@/lib/l1';
import { coinLabel, labelKeys, lockingDraftName, useCoinLabels, useDrafts } from '@/lib/labels';
import { usePhone } from '@/lib/phone';
import { keys, useFrozenCoins, useNetwork, useUtxos } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';
import {
  bucketLabels,
  type CoinHolds,
  coinHolds,
  hasSmallUtxos,
  holdOf,
  isHeld,
  phoneBucketLabels,
  sortUtxos,
  type UtxoBucket,
  type UtxoSort,
  utxoBuckets,
  utxoKey,
  utxoMatchesSearch,
  utxoSplitText,
  utxoStatus,
  utxoTime,
  withFrozen,
} from '@/lib/utxos';

/** The denial state of each coin with a denial, such as "Active (1/3)", by "txid:vout". */
type DenialTexts = Map<string, string>;

type Sort = { column: UtxoSort; ascending: boolean };

const sortLabels: { column: UtxoSort; label: string }[] = [
  { column: 'date', label: 'Date' },
  { column: 'value', label: 'Amount' },
  { column: 'label', label: 'Label' },
  { column: 'frozen', label: 'Status' },
  { column: 'address', label: 'Address' },
];

function titleOf(utxo: UnspentOutput, label: string): string {
  return label || (utxo.isChange ? 'Change' : 'No label');
}

export function UtxosPage() {
  const router = useRouter();
  const network = useNetwork();
  const utxos = useUtxos();
  const frozen = useFrozenCoins();
  const denials = useDenials();
  const consolidation = useConsolidationRuns();
  const coinLabels = useCoinLabels();
  const drafts = useDrafts();
  const book = useAddressBook();
  const [selected, setSelected] = useState<string | null>(null);
  const [denying, setDenying] = useState(false);
  const [help, setHelp] = useState(false);
  const [query, setQuery] = useState('');
  const [period, setPeriod] = useState<Period>('all');
  const [hideFrozen, setHideFrozen] = useState(false);
  const [sort, setSort] = useState<Sort>({ column: 'date', ascending: false });
  const [now] = useState(() => new Date());
  const ticker = network.ticker;
  const list = utxos.data ?? [];
  const holds = useMemo(() => coinHolds(frozen.data?.frozen ?? [], frozen.data?.drafts ?? []), [frozen.data]);
  const receive = useMemo(() => receiveLabels(book.data ?? []), [book.data]);
  const own = coinLabels.data;
  const labelOf = useMemo(() => {
    const labels = own ?? new Map<string, string>();
    return (utxo: UnspentOutput) => coinLabel(utxo, labels, receive);
  }, [own, receive]);
  const failed = [utxos.error, frozen.error, denials.error, coinLabels.error, drafts.error, book.error].find((e) => e);
  const readError = failed ? errorText(failed) : null;
  const loading = utxos.isPending || frozen.isPending || denials.isPending;
  const denialTexts = useMemo(() => {
    const texts: DenialTexts = new Map();
    for (const u of list) {
      const coin = denialCoin(u, denials.data ?? new Map());
      if (denialStatus(coin) !== 'none') {
        texts.set(coin.output, denialStatusWithHops(coin));
      }
    }
    return texts;
  }, [list, denials.data]);
  const frozenCount = loading ? 0 : list.filter((u) => isHeld(holds, utxoKey(u))).length;
  const search = query.trim().toLowerCase();
  const shown = useMemo(() => {
    const kept = list.filter((u) => {
      const time = utxoTime(u);
      if (period !== 'all' && (!time || !inPeriod(time, period, now))) {
        return false;
      }
      if (hideFrozen && isHeld(holds, utxoKey(u))) {
        return false;
      }
      return !search || utxoMatchesSearch(u, search, labelOf(u));
    });
    return sortUtxos(kept, sort.column, sort.ascending, holds, labelOf);
  }, [list, period, now, hideFrozen, holds, search, sort, labelOf]);
  const selectedUtxo = loading ? null : (list.find((u) => utxoKey(u) === selected) ?? null);
  const reserved = consolidation.reservedOutpoints;
  const freeze = useFreeze(holds);
  const freezeTitle = (key: string) =>
    reserved.has(key) ? 'Held by a consolidation' : holds.frozen.has(key) ? 'Unfreeze UTXO' : 'Freeze UTXO';

  const sendCoins = (outpoints: string[]) => {
    const free = outpoints.filter((key) => !isHeld(holds, key));
    if (free.length > 0) {
      router.push(`/send?coins=${free.join(',')}`);
    }
  };
  const showTransaction = (txid: string) => router.push(`${walletPath}?tx=${txid}`);
  const bucketMenu = (bucket: UtxoBucket): MenuItem[] => {
    const single = bucket.count === 1 ? list.find((u) => utxoKey(u) === bucket.outpoints[0]) : undefined;
    const free = bucket.outpoints.filter((key) => !isHeld(holds, key));
    return [
      ...(single
        ? [
            ...(reserved.has(utxoKey(single))
              ? []
              : [{ label: freezeTitle(utxoKey(single)), onSelect: () => freeze.toggle(utxoKey(single)) }]),
            { label: 'Show Transaction', onSelect: () => showTransaction(single.txid) },
          ]
        : []),
      ...(free.length > 0
        ? [
            {
              label: free.length === 1 ? 'Send This UTXO' : `Send These ${free.length} UTXOs`,
              onSelect: () => sendCoins(free),
            },
          ]
        : []),
    ];
  };
  const filter: MenuItem[] = [
    { label: `Hide Frozen (${frozenCount})`, checked: hideFrozen, onSelect: () => setHideFrozen(!hideFrozen) },
    ...periods.map((p) => ({ label: p.label, checked: p.value === period, onSelect: () => setPeriod(p.value) })),
    ...sortLabels.map(({ column, label }) => ({
      label: column === sort.column ? `Sort by ${label} ${sort.ascending ? '↑' : '↓'}` : `Sort by ${label}`,
      checked: column === sort.column,
      onSelect: () => setSort({ column, ascending: column !== sort.column || !sort.ascending }),
    })),
    { label: 'About UTXO Distribution', onSelect: () => setHelp(true) },
  ];
  const pills: Pill[] = [
    ...(hideFrozen ? [{ label: 'No Frozen', onClear: () => setHideFrozen(false) }] : []),
    ...(period !== 'all'
      ? [{ label: periods.find((p) => p.value === period)?.label ?? period, onClear: () => setPeriod('all') }]
      : []),
  ];

  const panel = help ? (
    <Panel title="About UTXO Distribution" onClose={() => setHelp(false)}>
      <Fields>
        {distributionNotes.map((note) => (
          <p key={note} className="text-[16px] leading-[1.25]">
            {note}
          </p>
        ))}
      </Fields>
    </Panel>
  ) : selectedUtxo && denying ? (
    <DenyPanel
      key={utxoKey(selectedUtxo)}
      coins={[denialCoin(selectedUtxo, denials.data ?? new Map())]}
      batch={false}
      ticker={ticker}
      onBack={() => setDenying(false)}
      onClose={() => {
        setDenying(false);
        setSelected(null);
      }}
    />
  ) : selectedUtxo ? (
    <UtxoPanel
      key={utxoKey(selectedUtxo)}
      utxo={selectedUtxo}
      holds={holds}
      freezeTitle={freezeTitle(utxoKey(selectedUtxo))}
      onFreeze={
        reserved.has(utxoKey(selectedUtxo)) || freeze.busy ? null : () => freeze.toggle(utxoKey(selectedUtxo))
      }
      freezeError={freeze.error}
      denial={denialTexts.get(utxoKey(selectedUtxo)) ?? null}
      ticker={ticker}
      label={labelOf(selectedUtxo)}
      labelsReady={coinLabels.isSuccess && book.isSuccess}
      lockedBy={lockingDraftName(drafts.data ?? [], utxoKey(selectedUtxo))}
      onSend={() => sendCoins([utxoKey(selectedUtxo)])}
      onDeny={() => setDenying(true)}
      onTransaction={() => showTransaction(selectedUtxo.txid)}
      onClose={() => setSelected(null)}
    />
  ) : undefined;

  return (
    <ToolPage
      title="UTXOs"
      search={{ query, onQuery: setQuery, placeholder: 'Search output, address, label' }}
      filter={filter}
      pills={pills}
      panel={panel}
      phonePage
    >
      {!loading && (
        <Distribution
          utxos={list}
          frozen={frozenCount}
          failed={readError !== null}
          bucketMenu={bucketMenu}
          onConsolidate={() => router.push('/consolidate')}
        />
      )}
      {!selectedUtxo && <CardError error={freeze.error} />}
      <ListCard
        title="Your UTXOs"
        error={readError}
        loading={loading ? 'Waiting for enforcer to start and wallet to sync..' : null}
        empty={search ? 'No UTXOs match' : hideFrozen ? 'No unfrozen UTXOs' : 'No UTXOs in wallet'}
      >
        {shown.map((utxo) => {
          const key = utxoKey(utxo);
          const held = isHeld(holds, key);
          const pending = utxo.confirmations === 0;
          const time = utxoTime(utxo);
          const detail = held ? utxoStatus(utxo, holds) : pending ? '0 confirmations' : time ? formatDay(time) : null;
          return (
            <Row
              key={key}
              icon={held ? 'snowflake' : 'coins'}
              accent={pending && !held}
              title={titleOf(utxo, labelOf(utxo))}
              subtitle={[shortOutput(key), detail].filter(Boolean).join(' · ')}
              trailing={<Amount value={formatCoin(utxo.amountSats)} detail={ticker.symbol} />}
              chevron
              onClick={() => {
                setDenying(false);
                setSelected(key === selected ? null : key);
              }}
            />
          );
        })}
      </ListCard>
    </ToolPage>
  );
}

const distributionNotes = [
  'UTXOs (Unspent Transaction Outputs) are the individual "coins" in your wallet. This chart shows how your balance is distributed across different UTXO sizes.',
  'Why it matters: Many small UTXOs can lead to higher transaction fees. Consider consolidating small UTXOs when fees are low.',
  'Click on any bar to see options for the UTXOs in that bucket.',
];

/** The bars of the value ranges, and the counts of the coins. */
function Distribution({
  utxos,
  frozen,
  failed,
  bucketMenu,
  onConsolidate,
}: {
  utxos: UnspentOutput[];
  frozen: number;
  failed: boolean;
  bucketMenu: (bucket: UtxoBucket) => MenuItem[];
  onConsolidate: () => void;
}) {
  const phone = usePhone();
  const { ticker } = useNetwork();
  const buckets = utxoBuckets(failed ? [] : utxos, phone ? phoneBucketLabels : bucketLabels);
  const most = buckets.reduce((max, b) => Math.max(max, b.count), 0);
  const largest = utxos.reduce((max, u) => (u.amountSats > max ? u.amountSats : max), 0n);
  const value = (text: string) => (failed ? '-' : text);
  return (
    <Card
      title="UTXO Distribution"
      trailing={
        !failed && hasSmallUtxos(buckets) ? <Link label="Consolidate Small UTXOs" onClick={onConsolidate} /> : undefined
      }
    >
      <div className="flex items-end gap-2">
        {buckets.map((bucket, index) => {
          const items = bucket.count === 0 ? [] : bucketMenu(bucket);
          const bar = (open?: () => void) => (
            <button
              type="button"
              aria-label={`${bucket.label}: ${bucket.count} UTXO${bucket.count === 1 ? '' : 's'}`}
              disabled={!open}
              onClick={open}
              onContextMenu={(e) => {
                if (open) {
                  e.preventDefault();
                  open();
                }
              }}
              className="flex w-full min-w-0 flex-col items-center"
            >
              <span className="text-[14px]">{failed ? '-' : bucket.count}</span>
              <span
                className={cx(
                  'mt-1 w-full',
                  bucket.count === 0 ? 'bg-line' : bucket.count === most ? 'rounded-[5px] bg-accent' : 'rounded-[5px] bg-ink-2/40',
                )}
                style={{ height: bucket.count === 0 ? 1 : Math.max(4, (32 * bucket.count) / most) }}
              />
              <span className="mt-1.5 text-[12px] whitespace-nowrap text-ink-2">{bucket.label}</span>
            </button>
          );
          return items.length === 0 ? (
            <div key={bucket.label} className="min-w-0 flex-1">
              {bar()}
            </div>
          ) : (
            <Menu
              key={bucket.label}
              align={index < buckets.length / 2 ? 'left' : 'right'}
              className="min-w-0 flex-1"
              items={items}
              trigger={(toggle) => bar(toggle)}
            />
          );
        })}
      </div>
      <div className="mt-2">
        <SumRow label="UTXOs" value={value(`${utxos.length}`)} />
        <SumRow label="Frozen" value={value(`${frozen}`)} />
        <SumRow label="Largest" value={utxos.length === 0 ? '-' : value(formatCoin(largest, ticker.symbol))} />
      </div>
    </Card>
  );
}

/** One coin: its amount, status, details and actions. */
export function UtxoPanel({
  utxo,
  holds,
  freezeTitle,
  onFreeze,
  freezeError,
  denial,
  ticker,
  label,
  labelsReady,
  lockedBy,
  onSend,
  onDeny,
  onTransaction,
  onClose,
}: {
  utxo: UnspentOutput;
  holds: CoinHolds;
  freezeTitle: string;
  /** Null dims the freeze row. */
  onFreeze: (() => void) | null;
  freezeError: string | null;
  denial: string | null;
  ticker: Ticker;
  label: string;
  labelsReady: boolean;
  lockedBy: string | null;
  onSend: () => void;
  onDeny: () => void;
  onTransaction: () => void;
  onClose: () => void;
}) {
  const labels = useBitwindowdClient(WalletService);
  const queryClient = useQueryClient();
  const key = utxoKey(utxo);
  const hold = holdOf(holds, key);
  const status = utxoStatus(utxo, holds);
  const time = utxoTime(utxo);
  const split = utxoSplitText(utxo);
  const saveLabel = async (text: string) => {
    try {
      await labels.setUTXOMetadata({ outpoint: key, label: text });
      await queryClient.invalidateQueries({ queryKey: labelKeys.allCoinLabels });
    } catch (err) {
      throw new Error(`BitWindow could not save the label: ${errorText(err)}`);
    }
  };
  return (
    <Panel
      title={titleOf(utxo, label)}
      onClose={onClose}
      menu={[{ label: 'Show Transaction', onSelect: onTransaction }]}
      footer={<Button label="Send This UTXO" onClick={hold === 'none' ? onSend : null} />}
    >
      <BigValue
        value={formatCoin(utxo.amountSats, ticker.symbol)}
        detail={`${status} · ${confirmationsText(utxo.confirmations)}`}
      />
      <ValueRow label="Output" value={shortOutput(key)} title={key} onClick={() => void copyText(key)} />
      <ValueRow
        label="Address"
        value={shortAddress(utxo.address, 10, 10)}
        title={utxo.address}
        onClick={() => void copyText(utxo.address)}
      />
      {utxo.derivationPath && <ValueRow label="Path" value={utxo.derivationPath} />}
      {time && <ValueRow label="Date" value={formatDateTime(time)} />}
      {utxo.isChange && <ValueRow label="Change" value="Yes" />}
      {hold === 'locked' && lockedBy && <ValueRow label="Locked By" value={lockedBy} />}
      {(denial !== null || split !== null) && (
        <>
          <GroupTitle>Privacy</GroupTitle>
          {denial !== null && <ValueRow label="Deniability" value={denial} />}
          {split !== null && <ValueRow label="Split" value={split} />}
        </>
      )}
      <GroupTitle>Other Actions</GroupTitle>
      {labelsReady && <SavedRow label="Label" placeholder="No label" value={label} onSave={saveLabel} />}
      <Row icon="snowflake" title={freezeTitle} onClick={onFreeze} />
      {denial === null && <Row icon="eyeOff" title="Deny" onClick={hold === 'none' ? onDeny : null} />}
      <Row icon="arrowRightLeft" title="Show Transaction" onClick={onTransaction} />
      <CardError error={freezeError} />
    </Panel>
  );
}

/** Freezes or unfreezes one coin, and keeps the error of the last try. */
function useFreeze(holds: CoinHolds): { toggle: (key: string) => void; busy: boolean; error: string | null } {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const run = async (key: string) => {
    const freeze = !holds.frozen.has(key);
    setBusy(true);
    setError(null);
    try {
      const current = await wallet.listFrozenCoins({});
      await wallet.setFrozenCoins({ outpoints: withFrozen(current.frozen, key, freeze) });
      await queryClient.invalidateQueries({ queryKey: keys.frozen });
    } catch (err) {
      setError(`BitWindow could not ${freeze ? 'freeze' : 'unfreeze'} the coin: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };
  return { toggle: (key) => void run(key), busy, error };
}
