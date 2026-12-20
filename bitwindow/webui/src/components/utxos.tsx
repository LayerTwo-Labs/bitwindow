'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { type ReactNode, useId, useMemo, useState } from 'react';
import { useConsolidationRuns } from '@/components/consolidation-store';
import { Dialog } from '@/components/dialog';
import { CaretDownIcon, CheckIcon, QuestionIcon, SearchIcon, SnowflakeIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import {
  AmountBlock,
  Button,
  Card,
  cx,
  DetailGroup,
  DetailLine,
  DotsMenu,
  InlineError,
  Menu,
  RowMenu,
  SidePanel,
  Stat,
  StatusCell,
  StatusChip,
  TextInput,
} from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { type UnspentOutput, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { receiveLabels, useAddressBook } from '@/lib/address-book';
import { denialCoin, denialStatus, denialStatusWithHops } from '@/lib/deniability';
import { useDenials } from '@/lib/deniability-queries';
import {
  confirmationsText,
  formatClock,
  formatCoin,
  formatDateTime,
  formatDay,
  formatSubunits,
  shortAddress,
  shortId,
} from '@/lib/format';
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
  utxoStatusDetail,
  utxoTime,
  utxoTone,
  withFrozen,
} from '@/lib/utxos';

type MenuItem = { label: string; onSelect: () => void };

/** The denial state of each coin with a denial, such as "Active (1/3)", by "txid:vout". */
type DenialTexts = Map<string, string>;

/** The short output of a coin, such as "7c1e…9f03:1". */
function shortOutput(utxo: UnspentOutput): string {
  return `${shortId(utxo.txid)}:${utxo.vout}`;
}

export function UtxosPage() {
  const router = useRouter();
  const network = useNetwork();
  const utxos = useUtxos();
  const frozen = useFrozenCoins();
  const denials = useDenials();
  const phone = usePhone();
  const consolidation = useConsolidationRuns();
  const [selected, setSelected] = useState<string | null>(null);
  const [freezing, setFreezing] = useState<UnspentOutput | null>(null);
  const [labeling, setLabeling] = useState<UnspentOutput | null>(null);
  const coinLabels = useCoinLabels();
  const drafts = useDrafts();
  const book = useAddressBook();
  const [help, setHelp] = useState(false);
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
  const selectedUtxo = loading ? null : (list.find((u) => utxoKey(u) === selected) ?? null);

  const userFrozen = (key: string) => holds.frozen.has(key);
  const reserved = consolidation.reservedOutpoints;
  const freezeLabel = (key: string) =>
    reserved.has(key) ? 'Held by a consolidation' : userFrozen(key) ? 'Unfreeze UTXO' : 'Freeze UTXO';
  const sendCoins = (outpoints: string[]) => {
    const free = outpoints.filter((key) => !isHeld(holds, key));
    if (free.length > 0) {
      router.push(`/send?coins=${free.join(',')}`);
    }
  };
  const showTransaction = (txid: string) => router.push(`${walletPath}?tx=${txid}`);
  const coinMenu = (utxo: UnspentOutput): MenuItem[] => [
    { label: freezeLabel(utxoKey(utxo)), onSelect: () => setFreezing(utxo) },
    ...(coinLabels.isSuccess && book.isSuccess ? [{ label: 'Edit Label', onSelect: () => setLabeling(utxo) }] : []),
    { label: 'Show Details', onSelect: () => showTransaction(utxo.txid) },
  ];
  const bucketMenu = (bucket: UtxoBucket): MenuItem[] => {
    const single = bucket.count === 1 ? list.find((u) => utxoKey(u) === bucket.outpoints[0]) : undefined;
    const free = bucket.outpoints.filter((key) => !isHeld(holds, key));
    return [
      ...(single
        ? [
            { label: freezeLabel(utxoKey(single)), onSelect: () => setFreezing(single) },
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

  return (
    <>
      {!loading && (
        <UtxoStrip
          utxos={list}
          holds={holds}
          failed={readError !== null}
          bucketMenu={bucketMenu}
          onHelp={() => setHelp(true)}
          onConsolidate={() => router.push('/consolidate')}
        />
      )}
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        {!(phone && selectedUtxo) && (
          <UtxoTable
            utxos={list}
            holds={holds}
            denials={denialTexts}
            ticker={ticker}
            loading={loading}
            error={readError}
            selected={selectedUtxo ? selected : null}
            onSelect={setSelected}
            menu={coinMenu}
            labelOf={labelOf}
          />
        )}
        {selectedUtxo && (
          <UtxoPanel
            key={utxoKey(selectedUtxo)}
            utxo={selectedUtxo}
            holds={holds}
            denial={denialTexts.get(utxoKey(selectedUtxo)) ?? null}
            ticker={ticker}
            label={labelOf(selectedUtxo)}
            lockedBy={lockingDraftName(drafts.data ?? [], utxoKey(selectedUtxo))}
            menu={coinMenu(selectedUtxo)}
            onSend={() => sendCoins([utxoKey(selectedUtxo)])}
            onClose={() => setSelected(null)}
          />
        )}
      </div>
      {freezing && (
        <FreezeDialog
          utxo={freezing}
          reserved={reserved.has(utxoKey(freezing))}
          freeze={!userFrozen(utxoKey(freezing))}
          ticker={ticker}
          onClose={() => setFreezing(null)}
        />
      )}
      {labeling && <UtxoLabelDialog utxo={labeling} label={labelOf(labeling)} onClose={() => setLabeling(null)} />}
      {help && <DistributionHelp phone={phone} onClose={() => setHelp(false)} />}
    </>
  );
}

function UtxoStrip({
  utxos,
  holds,
  failed,
  bucketMenu,
  onHelp,
  onConsolidate,
}: {
  utxos: UnspentOutput[];
  holds: CoinHolds;
  failed: boolean;
  bucketMenu: (bucket: UtxoBucket) => MenuItem[];
  onHelp: () => void;
  onConsolidate: () => void;
}) {
  const phone = usePhone();
  const largest = utxos.reduce((most, u) => (u.amountSats > most ? u.amountSats : most), 0n);
  const frozen = utxos.filter((u) => isHeld(holds, utxoKey(u))).length;
  const value = (text: string) => (failed ? '-' : text);
  return (
    <Card className="flex shrink-0 flex-wrap items-center gap-x-8 gap-y-4 px-4 py-[14px]">
      <div className="flex w-full min-w-0 flex-col gap-1 sm:w-auto">
        <div className="flex items-center gap-1.5 text-[12px] font-semibold text-ink-2">
          UTXO distribution
          <button
            type="button"
            aria-label="About UTXO Distribution"
            title="About UTXO Distribution"
            className="flex rounded-control hover:text-ink"
            onClick={onHelp}
          >
            <QuestionIcon size={14} />
          </button>
        </div>
        <UtxoBars utxos={failed ? [] : utxos} failed={failed} labels={phone ? phoneBucketLabels : bucketLabels} menu={bucketMenu} />
      </div>
      <div className="flex min-w-0 flex-1 flex-wrap items-center gap-x-8 gap-y-2">
        <Stat label="UTXOs" value={value(`${utxos.length}`)} />
        <Stat label="Frozen" value={value(`${frozen}`)} />
        <Stat label="Largest" value={utxos.length === 0 ? '-' : value(formatCoin(largest))} />
      </div>
      {!failed && hasSmallUtxos(utxoBuckets(utxos)) && (
        <Button variant="secondary" onClick={onConsolidate}>
          Consolidate Small UTXOs
        </Button>
      )}
    </Card>
  );
}

function UtxoBars({
  utxos,
  failed,
  labels,
  menu,
}: {
  utxos: UnspentOutput[];
  failed: boolean;
  labels: string[];
  menu: (bucket: UtxoBucket) => MenuItem[];
}) {
  const buckets = utxoBuckets(utxos, labels);
  const most = buckets.reduce((max, b) => Math.max(max, b.count), 0);
  return (
    <div className="grid w-full grid-cols-6 gap-1.5 sm:flex sm:w-auto">
      {buckets.map((bucket, index) => {
        const items = bucket.count === 0 ? [] : menu(bucket);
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
            className="flex h-[66px] w-full min-w-0 flex-col items-center justify-end sm:w-[64px]"
          >
            <span className={cx('text-[12px]', bucket.count === 0 && 'text-ink-2')}>{failed ? '-' : bucket.count}</span>
            <span
              className={cx('mt-1 w-full', bucket.count === 0 ? 'bg-line' : 'bg-accent')}
              style={{ height: bucket.count === 0 ? 1 : (24 * bucket.count) / most }}
            />
            <span className="mt-1 text-[11px] whitespace-nowrap text-ink-2 sm:text-[12px]">{bucket.label}</span>
          </button>
        );
        return items.length === 0 ? (
          <div key={bucket.label} className="min-w-0">
            {bar()}
          </div>
        ) : (
          <Menu
            key={bucket.label}
            align={index < buckets.length / 2 ? 'left' : 'right'}
            className="min-w-0"
            items={items}
            trigger={(toggle) => bar(toggle)}
          />
        );
      })}
    </div>
  );
}

function DistributionHelp({ phone, onClose }: { phone: boolean; onClose: () => void }) {
  return (
    <Dialog title="About UTXO Distribution" onClose={onClose} onSubmit={onClose}>
      <div className="flex flex-col gap-3 text-[13px] leading-5">
        <p>
          UTXOs (Unspent Transaction Outputs) are the individual &quot;coins&quot; in your wallet. This chart shows how your
          balance is distributed across different UTXO sizes.
        </p>
        <p>
          Why it matters: Many small UTXOs can lead to higher transaction fees. Consider consolidating small UTXOs when fees
          are low.
        </p>
        <p>{phone ? 'Long-press any bar' : 'Right-click on any bar'} to see options for the UTXOs in that bucket.</p>
      </div>
    </Dialog>
  );
}

const desktopColumns = 'grid grid-cols-[minmax(160px,1fr)_156px_166px_110px_114px_30px] items-center';
const phoneColumns = 'grid grid-cols-[minmax(0,1fr)_auto_30px] items-center gap-x-2';

function SortHeader({
  label,
  column,
  sort,
  ascending,
  onSort,
  right,
}: {
  label: string;
  column: UtxoSort;
  sort: UtxoSort;
  ascending: boolean;
  onSort: (column: UtxoSort) => void;
  right?: boolean;
}) {
  return (
    <button
      type="button"
      onClick={() => onSort(column)}
      className={cx('flex items-center gap-1 text-left hover:text-ink', right && 'justify-end', sort === column && 'text-ink')}
    >
      {label}
      {sort === column && <CaretDownIcon size={10} className={ascending ? 'rotate-180' : undefined} />}
    </button>
  );
}

export function UtxoTable({
  utxos,
  holds,
  denials,
  ticker,
  loading,
  error,
  selected,
  onSelect,
  menu,
  labelOf,
}: {
  utxos: UnspentOutput[];
  holds: CoinHolds;
  denials: DenialTexts;
  ticker: Ticker;
  loading: boolean;
  error: string | null;
  selected: string | null;
  onSelect: (key: string | null) => void;
  menu: (utxo: UnspentOutput) => MenuItem[];
  labelOf: (utxo: UnspentOutput) => string;
}) {
  const phone = usePhone();
  const [search, setSearch] = useState('');
  const [period, setPeriod] = useState<Period>('all');
  const [hideFrozen, setHideFrozen] = useState(false);
  const [sort, setSort] = useState<UtxoSort>('date');
  const [ascending, setAscending] = useState(true);
  const [now] = useState(() => new Date());

  const frozenCount = utxos.filter((u) => isHeld(holds, utxoKey(u))).length;
  const query = search.trim().toLowerCase();
  const shown = useMemo(() => {
    const kept = utxos.filter((u) => {
      const time = utxoTime(u);
      if (period !== 'all' && (!time || !inPeriod(time, period, now))) {
        return false;
      }
      if (hideFrozen && isHeld(holds, utxoKey(u))) {
        return false;
      }
      return !query || utxoMatchesSearch(u, query, labelOf(u));
    });
    return sortUtxos(kept, sort, ascending, holds, labelOf);
  }, [utxos, period, now, hideFrozen, holds, query, sort, ascending, labelOf]);

  const onSort = (column: UtxoSort) => {
    if (column === sort) {
      setAscending(!ascending);
    } else {
      setSort(column);
      setAscending(true);
    }
  };
  const header = { sort, ascending, onSort };
  const columns = phone ? phoneColumns : desktopColumns;
  const emptyText = query ? 'No UTXOs match' : hideFrozen ? 'No unfrozen UTXOs' : 'No UTXOs in wallet';

  let body: ReactNode;
  if (loading) {
    body = <div className="px-[18px] py-4 text-ink-2">Waiting for enforcer to start and wallet to sync..</div>;
  } else if (shown.length === 0) {
    body = <div className="px-[18px] py-4 text-ink-2">{emptyText}</div>;
  } else {
    body = shown.map((utxo) => {
      const key = utxoKey(utxo);
      const time = utxoTime(utxo);
      const pending = utxo.confirmations === 0;
      const status = utxoStatus(utxo, holds);
      const label = labelOf(utxo);
      const toggle = () => onSelect(key === selected ? null : key);
      return (
        <div
          key={key}
          role="row"
          aria-selected={key === selected}
          tabIndex={0}
          onClick={toggle}
          onKeyDown={(e) => {
            if (e.key === 'Enter' || e.key === ' ') {
              e.preventDefault();
              toggle();
            }
          }}
          className={cx(
            columns,
            'mx-2 h-[55px] shrink-0 cursor-pointer border-b border-sunken px-[10px] outline-none',
            key === selected ? 'bg-sunken' : 'hover:bg-canvas focus-visible:bg-canvas',
          )}
        >
          <div className="flex min-w-0 flex-col pr-3">
            <span className="flex min-w-0 items-center gap-1.5">
              {phone && holds.frozen.has(key) && <SnowflakeIcon size={12} className="shrink-0 text-info" />}
              <span className={cx('truncate text-[13px] font-semibold', !label && 'text-ink-2')} title={label || undefined}>
                {label || 'No label'}
              </span>
            </span>
            <span className="truncate text-[12px] text-ink-2">{shortOutput(utxo)}</span>
          </div>
          {!phone && (
            <>
              <div className="flex min-w-0 items-start gap-1">
                <StatusCell tone={utxoTone(status)} label={status} detail={utxoStatusDetail(utxo, denials.get(key) ?? null)} />
                {holds.frozen.has(key) && <SnowflakeIcon size={12} className="mt-0.5 shrink-0 text-info" />}
              </div>
              <div className="flex min-w-0 flex-col pr-3" title={utxo.address}>
                <span className="truncate text-[13px]">{shortId(utxo.address)}</span>
                {utxo.derivationPath && <span className="truncate text-[12px] text-ink-2">{utxo.derivationPath}</span>}
              </div>
              <div className="flex flex-col">
                {pending ? (
                  <span className="text-[13px] text-accent">Pending</span>
                ) : time ? (
                  <>
                    <span className="text-[13px]">{formatDay(time)}</span>
                    <span className="text-[12px] text-ink-2">{formatClock(time)}</span>
                  </>
                ) : (
                  <span className="text-[13px]">—</span>
                )}
              </div>
            </>
          )}
          <div className="flex flex-col items-end">
            <span className="text-[13px] font-semibold whitespace-nowrap">{formatCoin(utxo.amountSats)}</span>
            <span className="text-[12px] text-ink-2">{ticker.symbol}</span>
          </div>
          <RowMenu label="UTXO menu" items={menu(utxo)} />
        </div>
      );
    });
  }

  return (
    <Card className="flex min-h-0 min-w-0 flex-1 flex-col max-sm:min-h-[440px]">
      <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
        <h2 className="flex-1 text-[16px] font-semibold">Your UTXOs</h2>
        <label className="order-last flex h-8 w-full items-center gap-2 rounded-control bg-sunken px-[10px] text-ink-2 sm:order-none sm:w-[240px]">
          <SearchIcon size={14} />
          <input
            aria-label="Search UTXOs"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Search output, address, label"
            spellCheck={false}
            className="min-w-0 flex-1 bg-transparent text-[16px] text-ink outline-none sm:text-[13px]"
          />
        </label>
        <Menu
          items={periods.map((p) => ({ label: p.label, checked: p.value === period, onSelect: () => setPeriod(p.value) }))}
          trigger={(toggle) => (
            <button
              type="button"
              onClick={toggle}
              className="flex h-8 items-center gap-1.5 rounded-control bg-sunken px-[10px] text-[13px] font-semibold"
            >
              {periods.find((p) => p.value === period)?.label}
              <CaretDownIcon size={12} className="text-ink-2" />
            </button>
          )}
        />
        <label className="flex h-8 cursor-pointer items-center gap-2 text-[13px] whitespace-nowrap">
          <input
            type="checkbox"
            className="peer sr-only"
            checked={hideFrozen}
            onChange={(e) => setHideFrozen(e.target.checked)}
          />
          <span
            className={cx(
              'flex h-5 w-5 items-center justify-center rounded-small border peer-focus-visible:outline-2 peer-focus-visible:outline-accent/60',
              hideFrozen ? 'border-accent bg-accent text-surface' : 'border-line bg-surface',
            )}
          >
            {hideFrozen && <CheckIcon size={12} />}
          </span>
          Hide frozen ({frozenCount})
        </label>
      </div>
      {error && (
        <div className="px-4 pb-2">
          <InlineError>{error}</InlineError>
        </div>
      )}
      <div role="table" className="flex min-h-0 flex-1 flex-col overflow-auto pb-2">
        <div
          role="row"
          className={cx(columns, 'sticky top-0 z-10 mx-2 h-[30px] shrink-0 border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2')}
        >
          <SortHeader label="Output" column="label" {...header} />
          {!phone && (
            <>
              <SortHeader label="Status" column="frozen" {...header} />
              <SortHeader label="Address" column="address" {...header} />
              <SortHeader label="Date" column="date" {...header} />
            </>
          )}
          <SortHeader label="Amount" column="value" right {...header} />
          <span />
        </div>
        {body}
      </div>
    </Card>
  );
}

export function UtxoPanel({
  utxo,
  holds,
  denial,
  ticker,
  label,
  lockedBy,
  menu,
  onSend,
  onClose,
}: {
  utxo: UnspentOutput;
  holds: CoinHolds;
  denial: string | null;
  ticker: Ticker;
  label: string;
  lockedBy: string | null;
  menu: MenuItem[];
  onSend: () => void;
  onClose: () => void;
}) {
  const status = utxoStatus(utxo, holds);
  const time = utxoTime(utxo);
  const split = utxoSplitText(utxo);
  return (
    <SidePanel title={label || 'No label'} onClose={onClose} actions={<DotsMenu label="UTXO menu" items={menu} />}>
      <div className="flex flex-col gap-3">
        <AmountBlock amount={formatCoin(utxo.amountSats, ticker.symbol)} subunits={formatSubunits(utxo.amountSats, ticker.subunit)} />
        <StatusChip tone={utxoTone(status)} label={`${status} · ${confirmationsText(utxo.confirmations)}`} />
      </div>
      <Button className="w-full" disabled={isHeld(holds, utxoKey(utxo))} onClick={onSend}>
        Send this UTXO
      </Button>
      <DetailGroup title="Details">
        <DetailLine label="Output" value={shortOutput(utxo)} title={utxoKey(utxo)} />
        <DetailLine label="Address" value={shortAddress(utxo.address, 10, 10)} title={utxo.address} />
        {utxo.derivationPath && <DetailLine label="Path" value={utxo.derivationPath} />}
        <DetailLine label="Date" value={time ? formatDateTime(time) : '—'} />
        {utxo.isChange && <DetailLine label="Change" value="Yes" />}
        {holdOf(holds, utxoKey(utxo)) === 'locked' && lockedBy && <DetailLine label="Locked by" value={lockedBy} />}
        {label && <DetailLine label="Label" value={label} />}
      </DetailGroup>
      {(denial !== null || split !== null) && (
        <DetailGroup title="Privacy">
          {denial !== null && <DetailLine label="Deniability" value={denial} />}
          {split !== null && <DetailLine label="Split" value={split} />}
        </DetailGroup>
      )}
    </SidePanel>
  );
}

/** Asks for the wallet password, then freezes or unfreezes one coin. */
export function FreezeDialog({
  utxo,
  reserved = false,
  freeze,
  ticker,
  onClose,
}: {
  utxo: UnspentOutput;
  reserved?: boolean;
  freeze: boolean;
  ticker: Ticker;
  onClose: () => void;
}) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('freeze-password', true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(
    reserved ? 'A consolidation holds this coin. Stop it from the Consolidate tab first.' : null,
  );
  const title = freeze ? 'Freeze UTXO' : 'Unfreeze UTXO';

  const submit = async () => {
    const passwordOptions = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      const current = await wallet.listFrozenCoins({});
      await wallet.setFrozenCoins({ outpoints: withFrozen(current.frozen, utxoKey(utxo), freeze) }, passwordOptions);
      await queryClient.invalidateQueries({ queryKey: keys.frozen });
      onClose();
    } catch (err) {
      setError(`BitWindow could not ${freeze ? 'freeze' : 'unfreeze'} the coin: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog title={title} onClose={onClose} onSubmit={() => void submit()}>
      <DetailGroup>
        <DetailLine label="Output" value={shortOutput(utxo)} title={utxoKey(utxo)} />
        <DetailLine label="Amount" value={formatCoin(utxo.amountSats, ticker.symbol)} />
      </DetailGroup>
      <div className="flex flex-col gap-2">
        {walletPassword.field}
        <InlineError>{error}</InlineError>
      </div>
      <Button type="submit" busy={busy} disabled={reserved} className="w-full">
        {title}
      </Button>
    </Dialog>
  );
}

/** Asks for a new label of a coin and the wallet password, then saves the label. */
export function UtxoLabelDialog({ utxo, label, onClose }: { utxo: UnspentOutput; label: string; onClose: () => void }) {
  const wallet = useBitwindowdClient(WalletService);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword(useId());
  const [value, setValue] = useState(label);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async () => {
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      await wallet.setUTXOMetadata({ outpoint: utxoKey(utxo), label: value }, options);
      await queryClient.invalidateQueries({ queryKey: labelKeys.allCoinLabels });
      onClose();
    } catch (err) {
      setError(`BitWindow could not save the label: ${errorText(err)}`);
      setBusy(false);
    }
  };

  return (
    <Dialog
      title="Edit UTXO Label"
      subtitle="Add a label to help identify this UTXO"
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[440px]"
    >
      <TextInput
        aria-label="Label"
        autoFocus
        value={value}
        onChange={(e) => setValue(e.target.value)}
        placeholder="e.g., Cold storage, Exchange deposit"
      />
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} className="w-full">
        Save
      </Button>
    </Dialog>
  );
}
