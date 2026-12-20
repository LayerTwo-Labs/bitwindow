'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useEffect, useMemo, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { SmallButton } from '@/components/settings-ui';
import {
  AmountBlock,
  Button,
  Card,
  cx,
  DetailGroup,
  DetailLine,
  DotsMenu,
  InlineError,
  SidePanel,
  StackedDetail,
  StatusChip,
  StatusDot,
  TextInput,
} from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  coinsWithoutDenial,
  type DenialAction,
  type DenialCoin,
  type DenialFields,
  type DenialSort,
  delaySeconds,
  denialActionLabel,
  denialCanControl,
  denialDetailStatus,
  denialHopsLabel,
  denialHopTxids,
  denialInputError,
  denialNextLabel,
  denialNextTime,
  denialPrimaryAction,
  denialSortValue,
  denialStatus,
  denialStatusLabel,
  denialStatusTone,
  denyAllState,
  feePerHopSats,
  hopsOf,
  hopWord,
  normalDefaults,
  paranoidDefaults,
  payingCoins,
  spreadTargetSizes,
  targetSizes,
} from '@/lib/deniability';
import { useDenialCoins } from '@/lib/deniability-queries';
import { formatCoin, formatDateTime, formatTime, shortId } from '@/lib/format';
import { walletPath } from '@/lib/l1';
import { usePhone } from '@/lib/phone';
import { keys, useNetwork } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';

type MenuItem = { label: string; onSelect: () => void };

const clockMs = 30_000;

function useNow(): Date {
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    const timer = setInterval(() => setNow(new Date()), clockMs);
    return () => clearInterval(timer);
  }, []);
  return now;
}

/** The Deniability page: the Deny All strip, the UTXOs with their denials and the panel of one UTXO. */
export function DeniabilityPage({ className }: { className?: string }) {
  const phone = usePhone();
  const ticker = useNetwork().ticker;
  const now = useNow();
  const { coins, coinsRead, readError } = useDenialCoins();
  const [selected, setSelected] = useState<string | null>(null);
  const [denying, setDenying] = useState<{ coins: DenialCoin[]; batch: boolean } | null>(null);
  const [acting, setActing] = useState<{ action: Exclude<DenialAction, 'deny'>; coin: DenialCoin } | null>(null);
  const without = useMemo(() => coinsWithoutDenial(coins), [coins]);
  const state = denyAllState({ coinsRead, readError, utxoCount: coins.length, withoutDenial: without.length });
  const selectedCoin = phone ? null : (coins.find((c) => c.output === selected) ?? null);

  const run = (action: DenialAction, coin: DenialCoin) => {
    if (action === 'deny') {
      setDenying({ coins: [coin], batch: false });
    } else {
      setActing({ action, coin });
    }
  };
  const denyAll = () => setDenying({ coins: without, batch: true });
  const menu = (coin: DenialCoin): MenuItem[] => {
    const primary = denialPrimaryAction(coin);
    return [
      { label: denialActionLabel[primary], onSelect: () => run(primary, coin) },
      ...(denialCanControl(coin) ? [{ label: 'Cancel', onSelect: () => run('cancel', coin) }] : []),
      { label: 'Show Details', onSelect: () => setSelected(coin.output) },
    ];
  };

  return (
    <div className={cx('flex min-h-0 flex-1 flex-col gap-3', className)}>
      {!phone && <DenyAllStrip text={state.text} canDeny={state.canDeny} onDenyAll={denyAll} />}
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        <Card className="flex min-h-0 min-w-0 flex-1 flex-col">
          <div className="flex items-start gap-2 px-4 pt-[14px] pb-[10px]">
            <div className="flex min-w-0 flex-1 flex-col gap-0.5">
              <h2 className="text-[16px] font-semibold">Your UTXOs with denial info</h2>
              <p className="text-[13px] text-ink-2">
                List of your UTXOs with information about their deniability status.
              </p>
            </div>
            {phone && (
              <SmallButton disabled={!state.canDeny} onClick={denyAll}>
                Deny All
              </SmallButton>
            )}
          </div>
          {readError && (
            <div className="px-4 pb-2">
              <InlineError>{readError}</InlineError>
            </div>
          )}
          {phone ? (
            <PhoneDenialList coins={coins} coinsRead={coinsRead} ticker={ticker} onAction={run} />
          ) : (
            <DenialTable
              coins={coins}
              coinsRead={coinsRead}
              ticker={ticker}
              now={now}
              selected={selectedCoin ? selected : null}
              onSelect={(coin) => setSelected(coin.output === selected ? null : coin.output)}
              menu={menu}
            />
          )}
        </Card>
        {selectedCoin && (
          <DenialPanel
            coin={selectedCoin}
            ticker={ticker}
            onAction={(action) => run(action, selectedCoin)}
            onClose={() => setSelected(null)}
          />
        )}
      </div>
      {denying && (
        <DenialDialog coins={denying.coins} batch={denying.batch} ticker={ticker} onClose={() => setDenying(null)} />
      )}
      {acting && (
        <DenialActionDialog action={acting.action} coin={acting.coin} ticker={ticker} onClose={() => setActing(null)} />
      )}
    </div>
  );
}

function DenyAllStrip({ text, canDeny, onDenyAll }: { text: string; canDeny: boolean; onDenyAll: () => void }) {
  return (
    <Card className="flex shrink-0 items-center gap-4 px-4 py-[14px]">
      <div className="min-w-0 flex-1 text-[13px] font-semibold">{text}</div>
      <Button disabled={!canDeny} onClick={onDenyAll}>
        Deny All
      </Button>
    </Card>
  );
}

/** "024cd6..:0". */
function shortOutput(coin: DenialCoin): string {
  return `${coin.output.slice(0, 6)}..:${coin.vout}`;
}

function DenialTable({
  coins,
  coinsRead,
  ticker,
  now,
  selected,
  onSelect,
  menu,
}: {
  coins: DenialCoin[];
  coinsRead: boolean;
  ticker: Ticker;
  now: Date;
  selected: string | null;
  onSelect: (coin: DenialCoin) => void;
  menu: (coin: DenialCoin) => MenuItem[];
}) {
  const sortBy = (column: DenialSort) => (coin: DenialCoin) => denialSortValue(coin, column);
  const columns: Column<DenialCoin>[] = [
    {
      key: 'txid',
      label: 'UTXO',
      width: '110px',
      sort: sortBy('txid'),
      cell: (c) => <span title={c.output}>{shortOutput(c)}</span>,
    },
    {
      key: 'id',
      label: 'Denial ID',
      width: '80px',
      sort: sortBy('id'),
      cell: (c) => (c.denial && c.denial.id !== 0n ? `${c.denial.id}` : '-'),
    },
    {
      key: 'status',
      label: 'Status',
      width: '110px',
      sort: sortBy('status'),
      cell: (c) => {
        const status = denialStatus(c);
        return (
          <span className="flex items-center gap-1.5" title={c.denial?.cancelReason || undefined}>
            <StatusDot tone={denialStatusTone[status]} />
            <span className="truncate">{denialStatusLabel[status]}</span>
          </span>
        );
      },
    },
    { key: 'hops', label: 'Hops', width: '60px', sort: sortBy('hops'), cell: denialHopsLabel },
    {
      key: 'next',
      label: 'Next Execution',
      width: '120px',
      sort: sortBy('next'),
      cell: (c) => {
        const next = c.denial ? denialNextTime(c.denial) : null;
        return (
          <span title={next ? formatTime(next) : undefined}>{c.denial ? denialNextLabel(c.denial, now) : '-'}</span>
        );
      },
    },
    {
      key: 'timestamp',
      label: 'Timestamp',
      width: '110px',
      sort: sortBy('timestamp'),
      cell: (c) => (c.receivedAt ? formatTime(c.receivedAt) : '—'),
    },
    {
      key: 'amount',
      label: 'Amount',
      width: 'minmax(150px,1fr)',
      right: true,
      sort: sortBy('amount'),
      cell: (c) => (
        <span className="whitespace-nowrap">
          <span className="font-semibold">{formatCoin(c.valueSats)}</span>{' '}
          <span className="text-ink-2">{ticker.symbol}</span>
        </span>
      ),
    },
  ];
  return (
    <DataTable
      label="UTXOs with denial info"
      columns={columns}
      rows={coins}
      rowId={(c) => c.output}
      empty={coinsRead ? 'No UTXOs available' : ''}
      initialSort={{ column: 'txid', ascending: true }}
      selected={selected}
      onSelect={onSelect}
      menu={menu}
      className="mx-2 pb-2"
    />
  );
}

function PhoneDenialList({
  coins,
  coinsRead,
  ticker,
  onAction,
}: {
  coins: DenialCoin[];
  coinsRead: boolean;
  ticker: Ticker;
  onAction: (action: DenialAction, coin: DenialCoin) => void;
}) {
  if (coins.length === 0) {
    return coinsRead ? <div className="px-4 py-4 text-center text-[13px] text-ink-2">No UTXOs available</div> : null;
  }
  const sorted = [...coins].sort((a, b) => (a.output < b.output ? -1 : a.output > b.output ? 1 : 0));
  return (
    <ul aria-label="UTXOs with denial info" className="flex min-h-0 flex-1 flex-col overflow-y-auto px-2 pb-2">
      {sorted.map((coin) => {
        const paused = denialStatus(coin) === 'paused';
        const id = coin.denial && coin.denial.id !== 0n ? `${coin.denial.id}` : '-';
        return (
          <li
            key={coin.output}
            className="flex min-h-[56px] shrink-0 items-center gap-2 border-b border-sunken px-2 py-2"
          >
            <div className="flex min-w-0 flex-1 flex-col">
              <span className="truncate text-[13px] font-semibold">{formatCoin(coin.valueSats, ticker.symbol)}</span>
              <span className="truncate text-[12px] text-ink-2">Denial ID {id}</span>
            </div>
            {denialCanControl(coin) ? (
              <div className="flex shrink-0 gap-1">
                <SmallButton variant="secondary" onClick={() => onAction(paused ? 'resume' : 'pause', coin)}>
                  {paused ? 'Resume' : 'Pause'}
                </SmallButton>
                <SmallButton variant="secondary" onClick={() => onAction('cancel', coin)}>
                  Cancel
                </SmallButton>
              </div>
            ) : (
              <SmallButton variant="secondary" className="shrink-0" onClick={() => onAction('deny', coin)}>
                Deny
              </SmallButton>
            )}
          </li>
        );
      })}
    </ul>
  );
}

function DenialPanel({
  coin,
  ticker,
  onAction,
  onClose,
}: {
  coin: DenialCoin;
  ticker: Ticker;
  onAction: (action: DenialAction) => void;
  onClose: () => void;
}) {
  const router = useRouter();
  const primary = denialPrimaryAction(coin);
  const info = coin.denial;
  const txids = info ? denialHopTxids(info) : [];
  const next = info ? denialNextTime(info) : null;
  return (
    <SidePanel
      title="UTXO Details"
      onClose={onClose}
      actions={
        denialCanControl(coin) ? (
          <DotsMenu label="Denial menu" items={[{ label: 'Cancel', onSelect: () => onAction('cancel') }]} />
        ) : undefined
      }
    >
      <div className="flex flex-col gap-3">
        <p className="text-[13px] text-ink-2">UTXO and Deniability Information</p>
        <AmountBlock amount={formatCoin(coin.valueSats, ticker.symbol)} />
        <StatusChip tone={denialStatusTone[denialStatus(coin)]} label={denialDetailStatus(coin)} />
      </div>
      <Button className="w-full" onClick={() => onAction(primary)}>
        {denialActionLabel[primary]}
      </Button>
      <DetailGroup>
        <StackedDetail label="TxID" value={coin.txid} />
        <DetailLine label="Output Index" value={`${coin.vout}`} />
        <DetailLine label="Amount" value={formatCoin(coin.valueSats, ticker.symbol)} />
      </DetailGroup>
      {info && (
        <DetailGroup title="Deniability Info">
          <DetailLine label="Status" value={denialDetailStatus(coin)} />
          <DetailLine label="Completed Hops" value={`${info.hopsCompleted}`} />
          <DetailLine label="Total Hops" value={`${info.numHops}`} />
          {next && <DetailLine label="Next Execution" value={formatDateTime(next)} />}
          {info.cancelTime && <DetailLine label="Cancel Reason" value={info.cancelReason ?? ''} />}
        </DetailGroup>
      )}
      {txids.length > 0 && (
        <DetailGroup title="Deniability Transactions:">
          {txids.map((txid) => (
            <button
              key={txid}
              type="button"
              title={txid}
              onClick={() => router.push(`${walletPath}?tx=${txid}`)}
              className="text-left text-[13px] text-ink-2 underline hover:text-ink"
            >
              {shortId(txid, 8)}
            </button>
          ))}
        </DetailGroup>
      )}
    </SidePanel>
  );
}

function NumberField({
  label,
  value,
  onChange,
  placeholder,
  disabled,
  className,
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  placeholder: string;
  disabled: boolean;
  className: string;
}) {
  return (
    <TextInput
      aria-label={label}
      inputMode="numeric"
      className={className}
      value={value}
      placeholder={placeholder}
      disabled={disabled}
      onChange={(e) => onChange(e.target.value)}
    />
  );
}

/** Starts a denial on one UTXO, or on each UTXO of a batch that pays for the hops. */
export function DenialDialog({
  coins,
  batch,
  ticker,
  onClose,
}: {
  coins: DenialCoin[];
  batch: boolean;
  ticker: Ticker;
  onClose: () => void;
}) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('denial-password');
  const [fields, setFields] = useState<DenialFields>(normalDefaults);
  const [sizeTexts, setSizeTexts] = useState<string[]>([]);
  const [processing, setProcessing] = useState(false);
  const [processed, setProcessed] = useState(0);
  const [started, setStarted] = useState<Set<string>>(new Set());
  const [error, setError] = useState<string | null>(null);

  const hops = hopsOf(fields.hops);
  const maxSizes = Math.max(hops, 0);
  const activeSizes = sizeTexts.slice(0, maxSizes);
  const paying = batch ? payingCoins(coins, hops) : coins;
  const utxoCount = batch ? paying.length : 1;
  const set = (key: keyof DenialFields) => (value: string) => setFields({ ...fields, [key]: value });
  const addSize = () => {
    if (sizeTexts.length < maxSizes) {
      setSizeTexts([...sizeTexts, '']);
    }
  };

  const start = async () => {
    const sizes = targetSizes(sizeTexts, hops);
    const delay = delaySeconds(fields);
    const blocked = denialInputError({
      hops,
      delaySeconds: delay,
      batch: batch ? coins : null,
      valueSats: batch ? null : coins[0].valueSats,
      sizes,
      symbol: ticker.symbol,
    });
    if (blocked) {
      setError(blocked);
      return;
    }
    const options = walletPassword.take();
    const targetUtxoSizes = spreadTargetSizes(sizes, hops) ?? [];
    setProcessing(true);
    setProcessed(started.size);
    setError(null);
    let failed: string | null = null;
    // A retry after a failed batch skips the coins whose denial runs already.
    for (const coin of paying.filter((c) => !started.has(c.output))) {
      try {
        await bitwindowd.createDenial(
          { txid: coin.txid, vout: coin.vout, numHops: hops, delaySeconds: delay, targetUtxoSizes },
          options,
        );
        setStarted((done) => new Set(done).add(coin.output));
        setProcessed((n) => n + 1);
      } catch (err) {
        failed = batch ? `Failed on UTXO ${coin.output}: ${errorText(err)}` : `Failed: ${errorText(err)}`;
        break;
      }
    }
    await queryClient.invalidateQueries({ queryKey: keys.l1 });
    setProcessing(false);
    if (failed) {
      setError(failed);
      return;
    }
    onClose();
  };

  const label = processing
    ? batch
      ? `Processing (${processed}/${utxoCount})...`
      : 'Starting...'
    : batch
      ? 'Deny All'
      : 'Start';

  return (
    <Dialog
      title={batch ? 'Deny All UTXOs' : 'Start Automatic Denial'}
      onClose={onClose}
      onSubmit={() => void start()}
      closable={!processing}
      className="w-[700px]"
    >
      <div className="flex flex-col gap-3 text-[14px]">
        {batch && (
          <p className="pb-2">
            {utxoCount === coins.length
              ? `Starting deniability on ${utxoCount} UTXOs`
              : `Starting deniability on ${utxoCount} of ${coins.length} UTXOs. The others are too small for ${hops} ${hopWord(hops)}.`}
          </p>
        )}
        <p>Send coins to yourself...</p>
        <div className="flex flex-wrap items-center gap-2">
          <span>...with random delays of up to</span>
          <NumberField
            label="Minutes"
            value={fields.minutes}
            onChange={set('minutes')}
            placeholder="0"
            disabled={processing}
            className="w-[72px]"
          />
          <span>min</span>
          <NumberField
            label="Hours"
            value={fields.hours}
            onChange={set('hours')}
            placeholder="0"
            disabled={processing}
            className="w-[72px]"
          />
          <span>hr</span>
          <NumberField
            label="Days"
            value={fields.days}
            onChange={set('days')}
            placeholder="0"
            disabled={processing}
            className="w-[72px]"
          />
          <span>day(s)...</span>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <span>...and stop after</span>
          <NumberField
            label="Hops"
            value={fields.hops}
            onChange={set('hops')}
            placeholder="3 hops"
            disabled={processing}
            className="w-[90px]"
          />
          <span>hops.</span>
        </div>
        <p className="text-[13px] text-ink-2">
          Fee: {formatCoin(feePerHopSats, ticker.symbol)} per hop,{' '}
          {formatCoin(maxSizes * feePerHopSats * utxoCount, ticker.symbol)} in total.
        </p>
        <p className="text-[13px] text-ink-2">With at least one UTXO of size:</p>
        {activeSizes.map((text, i) => (
          // biome-ignore lint/suspicious/noArrayIndexKey: the fields have no other identity.
          <div key={i} className="flex items-center gap-2">
            <TextInput
              aria-label={`Target size ${i + 1}`}
              inputMode="decimal"
              className="w-[150px]"
              value={text}
              placeholder={ticker.symbol}
              disabled={processing}
              onChange={(e) => setSizeTexts(sizeTexts.map((t, j) => (j === i ? e.target.value : t)))}
            />
            {i === activeSizes.length - 1 && sizeTexts.length < maxSizes && (
              <Button variant="ghost" aria-label="Add target size" disabled={processing} onClick={addSize}>
                +
              </Button>
            )}
          </div>
        ))}
        {sizeTexts.length === 0 && (
          <Button variant="ghost" className="self-start" disabled={processing} onClick={addSize}>
            + Add target size
          </Button>
        )}
        <div className="flex flex-wrap items-center gap-2">
          <span>Defaults:</span>
          <Button variant="secondary" disabled={processing} onClick={() => setFields(normalDefaults)}>
            Normal
          </Button>
          <Button variant="secondary" disabled={processing} onClick={() => setFields(paranoidDefaults)}>
            Paranoid
          </Button>
        </div>
      </div>
      <div className="flex flex-col gap-2">
        {walletPassword.field}
        <InlineError>{error}</InlineError>
      </div>
      <Button type="submit" disabled={processing} className="w-full">
        {label}
      </Button>
    </Dialog>
  );
}

const actionVerb: Record<Exclude<DenialAction, 'deny'>, string> = {
  pause: 'pause',
  resume: 'resume',
  cancel: 'cancel',
};

/** Asks for the wallet password, then pauses, resumes or cancels a denial. */
export function DenialActionDialog({
  action,
  coin,
  ticker,
  onClose,
}: {
  action: Exclude<DenialAction, 'deny'>;
  coin: DenialCoin;
  ticker: Ticker;
  onClose: () => void;
}) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('denial-action-password', true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const title = `${denialActionLabel[action]} Denial`;
  const id = coin.denial?.id ?? 0n;

  const submit = async () => {
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      if (action === 'pause') {
        await bitwindowd.pauseDenial({ id }, options);
      } else if (action === 'resume') {
        await bitwindowd.resumeDenial({ id }, options);
      } else {
        await bitwindowd.cancelDenial({ id }, options);
      }
      await queryClient.invalidateQueries({ queryKey: keys.l1 });
      onClose();
    } catch (err) {
      setError(`BitWindow could not ${actionVerb[action]} the denial: ${errorText(err)}`);
      await queryClient.invalidateQueries({ queryKey: keys.l1 });
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog title={title} onClose={onClose} onSubmit={() => void submit()}>
      <DetailGroup>
        <DetailLine label="Denial ID" value={`${id}`} />
        <DetailLine label="UTXO" value={shortOutput(coin)} title={coin.output} />
        <DetailLine label="Amount" value={formatCoin(coin.valueSats, ticker.symbol)} />
      </DetailGroup>
      <div className="flex flex-col gap-2">
        {walletPassword.field}
        <InlineError>{error}</InlineError>
      </div>
      <Button type="submit" busy={busy} className="w-full">
        {title}
      </Button>
    </Dialog>
  );
}
