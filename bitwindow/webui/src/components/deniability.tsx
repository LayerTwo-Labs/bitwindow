'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { type ReactNode, useEffect, useMemo, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field, FieldButton, Fields } from '@/components/modern/field';
import { ListCard, type MenuItem, Panel, ToolPage } from '@/components/modern/page';
import {
  Amount,
  BigValue,
  Button,
  Card,
  CardError,
  ChoiceRow,
  Empty,
  FactRow,
  FormError,
  GroupTitle,
  Link,
  Note,
  Row,
  SkeletonRows,
  SumRow,
  shortOutput,
  ValueRow,
} from '@/components/modern/parts';
import { copyText } from '@/components/ui';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  coinsWithoutDenial,
  type DenialAction,
  type DenialCoin,
  type DenialFields,
  type DenialSort,
  defaultsText,
  delaySeconds,
  delayText,
  denialActionLabel,
  denialCanControl,
  denialHopTxids,
  denialInputError,
  denialMatches,
  denialNextLabel,
  denialNextTime,
  denialPrimaryAction,
  denialRuns,
  denialSortValue,
  denialStateText,
  denialStatus,
  denyAllState,
  feePerHopSats,
  hasScheduledNext,
  hopsOf,
  hopsText,
  normalDefaults,
  paranoidDefaults,
  payingCoins,
  spreadTargetSizes,
  targetSizes,
  usesDefaults,
} from '@/lib/deniability';
import { useDenialCoins } from '@/lib/deniability-queries';
import { formatCoin, formatDay, formatTime, shortId } from '@/lib/format';
import { walletPath } from '@/lib/l1';
import { keys, useNetwork } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';

const clockMs = 30_000;

const sortLabels: { column: DenialSort; label: string }[] = [
  { column: 'timestamp', label: 'Date' },
  { column: 'amount', label: 'Amount' },
  { column: 'status', label: 'Status' },
  { column: 'hops', label: 'Hops' },
  { column: 'next', label: 'Next Execution' },
  { column: 'id', label: 'Denial ID' },
  { column: 'txid', label: 'UTXO' },
];

type Sort = { column: DenialSort; ascending: boolean };

function useNow(): Date {
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    const timer = setInterval(() => setNow(new Date()), clockMs);
    return () => clearInterval(timer);
  }, []);
  return now;
}

function compare(a: DenialCoin, b: DenialCoin, column: DenialSort): number {
  const x = denialSortValue(a, column);
  const y = denialSortValue(b, column);
  return x < y ? -1 : x > y ? 1 : 0;
}

/** The time to the next hop of a denial that runs, such as "in 4m". */
function nextHop(coin: DenialCoin, now: Date): string | null {
  return coin.denial && denialStatus(coin) === 'ongoing' ? denialNextLabel(coin.denial, now) : null;
}

type ControlAction = Exclude<DenialAction, 'deny'>;

const actionVerb: Record<ControlAction, string> = { pause: 'pause', resume: 'resume', cancel: 'cancel' };

/** Pauses, resumes or cancels a denial, and keeps the error of the last try. */
function useDenialControl(): { run: (action: ControlAction, coin: DenialCoin) => void; error: string | null } {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const [error, setError] = useState<string | null>(null);
  const go = async (action: ControlAction, coin: DenialCoin) => {
    const id = coin.denial?.id ?? 0n;
    setError(null);
    try {
      if (action === 'pause') {
        await bitwindowd.pauseDenial({ id });
      } else if (action === 'resume') {
        await bitwindowd.resumeDenial({ id });
      } else {
        await bitwindowd.cancelDenial({ id });
      }
    } catch (err) {
      setError(`BitWindow could not ${actionVerb[action]} the denial: ${errorText(err)}`);
    } finally {
      await queryClient.invalidateQueries({ queryKey: keys.l1 });
    }
  };
  return { run: (action, coin) => void go(action, coin), error };
}

type PanelState = { kind: 'deny'; outputs: string[] | null; batch: boolean } | { kind: 'coin'; output: string };

/** The Deniability page of the L1 wallet. */
export function DeniabilityPage() {
  const ticker = useNetwork().ticker;
  const now = useNow();
  const { coins, coinsRead, readError } = useDenialCoins();
  const control = useDenialControl();
  const [query, setQuery] = useState('');
  const [sort, setSort] = useState<Sort>({ column: 'timestamp', ascending: false });
  const [panel, setPanel] = useState<PanelState | null>(null);
  const without = useMemo(() => coinsWithoutDenial(coins), [coins]);
  const state = denyAllState({ coinsRead, readError, utxoCount: coins.length, withoutDenial: without.length });
  const search = query.trim().toLowerCase();
  const shown = useMemo(
    () =>
      coins
        .filter((c) => search === '' || denialMatches(c, search))
        .sort((a, b) => (sort.ascending ? compare(a, b, sort.column) : compare(b, a, sort.column))),
    [coins, search, sort],
  );
  const running = shown.filter(denialRuns);
  const rest = shown.filter((c) => !denialRuns(c));
  const filter: MenuItem[] = sortLabels.map(({ column, label }) => ({
    label: column === sort.column ? `Sort by ${label} ${sort.ascending ? '↑' : '↓'}` : `Sort by ${label}`,
    checked: column === sort.column,
    onSelect: () => setSort({ column, ascending: column !== sort.column || !sort.ascending }),
  }));
  const close = () => setPanel(null);
  const open = (coin: DenialCoin) =>
    setPanel(
      denialStatus(coin) === 'none'
        ? { kind: 'deny', outputs: [coin.output], batch: false }
        : panel?.kind === 'coin' && panel.output === coin.output
          ? null
          : { kind: 'coin', output: coin.output },
    );
  const row = (coin: DenialCoin) => <CoinRow key={coin.output} coin={coin} ticker={ticker} now={now} onClick={() => open(coin)} />;

  const shownPanel =
    panel?.kind === 'coin' ? (
      <DenialPanel
        key={panel.output}
        coin={coins.find((c) => c.output === panel.output) ?? null}
        ticker={ticker}
        now={now}
        control={control}
        onClose={close}
      />
    ) : panel?.kind === 'deny' ? (
      <DenyPanel
        key={panel.outputs?.join(',') ?? 'all'}
        coins={panel.outputs ? coins.filter((c) => panel.outputs?.includes(c.output)) : without}
        batch={panel.batch}
        ticker={ticker}
        onClose={close}
      />
    ) : undefined;

  return (
    <ToolPage
      title="Deniability"
      search={{ query, onQuery: setQuery, placeholder: 'Search output, status, denial ID' }}
      filter={filter}
      panel={shownPanel}
      phonePage
    >
      {control.error && (
        <Card>
          <CardError error={control.error} />
        </Card>
      )}
      {running.length > 0 && (
        <ListCard title="In Progress" empty="">
          {running.map(row)}
        </ListCard>
      )}
      <ListCard
        title="Your UTXOs"
        trailing={
          <Link
            label="Deny All"
            onClick={state.canDeny ? () => setPanel({ kind: 'deny', outputs: null, batch: true }) : null}
          />
        }
        error={readError}
        loading={!coinsRead && readError === null ? state.text : null}
        empty={search ? 'No UTXOs match' : coinsRead && coins.length > 0 && without.length === 0 ? state.text : 'No UTXOs available'}
      >
        {rest.map(row)}
      </ListCard>
    </ToolPage>
  );
}

/** The coins that deniability moves next, for the Home page. */
export function DeniabilityCard({ className }: { className?: string }) {
  const router = useRouter();
  const ticker = useNetwork().ticker;
  const now = useNow();
  const { coins, coinsRead, readError } = useDenialCoins();
  const shown = [...coins.filter(denialRuns), ...coins.filter((c) => !denialRuns(c))].slice(0, 4);
  return (
    <Card
      title="Deniability"
      className={className}
      trailing={<Link label="See All ›" onClick={() => router.push('/deniability')} />}
    >
      <CardError error={readError} />
      {!coinsRead && readError === null ? (
        <SkeletonRows label="Reading the UTXOs" />
      ) : shown.length === 0 ? (
        !readError && <Empty>No UTXOs available</Empty>
      ) : (
        shown.map((coin) => (
          <CoinRow
            key={coin.output}
            coin={coin}
            ticker={ticker}
            now={now}
            onClick={() => router.push('/deniability')}
          />
        ))
      )}
    </Card>
  );
}

function CoinRow({ coin, ticker, now, onClick }: { coin: DenialCoin; ticker: Ticker; now: Date; onClick: () => void }) {
  const info = coin.denial;
  const status = denialStatus(coin);
  const running = denialRuns(coin);
  const next = nextHop(coin, now);
  const done = info?.hopsCompleted ?? 0;
  const total = info?.numHops ?? 0;
  const subtitle = running
    ? [`${done} of ${hopsText(total)}`, ...(next ? [`Next ${next}`] : [])].join(' · ')
    : [shortOutput(coin.output), ...(coin.receivedAt ? [formatDay(coin.receivedAt)] : [])].join(' · ');
  const trailing =
    status === 'none' ? (
      <Amount value="Deny" />
    ) : running ? (
      <Amount value={denialStateText(coin)} detail={`${hopsText(total - done)} left`} />
    ) : (
      <Amount value={denialStateText(coin)} detail={hopsText(done)} />
    );
  return (
    <Row
      icon={running ? 'eyeOff' : 'coins'}
      title={formatCoin(coin.valueSats, ticker.symbol)}
      subtitle={subtitle}
      trailing={trailing}
      chevron
      onClick={onClick}
    />
  );
}

/** One coin with a denial: its state, its hops, and the buttons that control it. */
function DenialPanel({
  coin,
  ticker,
  now,
  control,
  onClose,
}: {
  coin: DenialCoin | null;
  ticker: Ticker;
  now: Date;
  control: { run: (action: ControlAction, coin: DenialCoin) => void; error: string | null };
  onClose: () => void;
}) {
  const router = useRouter();
  const [denying, setDenying] = useState(false);
  if (!coin) {
    return (
      <Panel title="UTXO" onClose={onClose}>
        <Empty>Not in this wallet</Empty>
      </Panel>
    );
  }
  if (denying) {
    return <DenyPanel coins={[coin]} batch={false} ticker={ticker} onClose={onClose} onBack={() => setDenying(false)} />;
  }
  const info = coin.denial;
  const txids = info ? denialHopTxids(info) : [];
  const next = nextHop(coin, now);
  const nextTime = info ? denialNextTime(info) : null;
  const primary = denialPrimaryAction(coin);
  return (
    <Panel
      title="Deniability"
      onClose={onClose}
      footer={
        <>
          <FormError error={control.error} />
          <Button
            label={denialActionLabel[primary]}
            onClick={primary === 'deny' ? () => setDenying(true) : () => control.run(primary, coin)}
          />
        </>
      }
    >
      <BigValue value={formatCoin(coin.valueSats, ticker.symbol)} detail={denialStateText(coin)} />
      <ValueRow label="Output" value={shortOutput(coin.output)} title={coin.output} onClick={() => void copyText(coin.output)} />
      {coin.receivedAt && <ValueRow label="Date" value={formatTime(coin.receivedAt)} />}
      {info && info.id !== 0n && <ValueRow label="Denial ID" value={`${info.id}`} />}
      <ValueRow label="Completed Hops" value={`${info?.hopsCompleted ?? 0}`} />
      <ValueRow label="Total Hops" value={`${info?.numHops ?? 0}`} />
      {info && hasScheduledNext(info) && nextTime && (
        <ValueRow label="Next Execution" value={[formatTime(nextTime), ...(next ? [next] : [])].join(' · ')} />
      )}
      {info?.cancelTime && info.cancelReason && <ValueRow label="Cancel Reason" value={info.cancelReason} />}
      {txids.length > 0 && (
        <>
          <GroupTitle>Deniability Transactions</GroupTitle>
          {txids.map((txid) => (
            <Row
              key={txid}
              icon="arrowRightLeft"
              title={shortId(txid)}
              label={txid}
              onClick={() => router.push(`${walletPath}?tx=${txid}`)}
            />
          ))}
        </>
      )}
      {denialCanControl(coin) && (
        <>
          <GroupTitle>Other Actions</GroupTitle>
          <Row icon="circleX" title="Cancel" onClick={() => control.run('cancel', coin)} />
        </>
      )}
    </Panel>
  );
}

type Step = 'delay' | 'hops' | 'sizes';
type SizeText = { id: number; text: string };

/** A whole number of up to six digits, as the user types it. */
function digits(text: string): string {
  return text.replace(/\D/g, '').slice(0, 6);
}

/** Starts deniability on one UTXO, or on each UTXO of a batch that pays for the hops. */
export function DenyPanel({
  coins,
  batch,
  ticker,
  onClose,
  onBack,
}: {
  coins: DenialCoin[];
  batch: boolean;
  ticker: Ticker;
  onClose: () => void;
  /** Shows a back arrow, and goes back after the start. */
  onBack?: () => void;
}) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const [fields, setFields] = useState<DenialFields>(normalDefaults);
  const [sizes, setSizes] = useState<SizeText[]>([]);
  const nextSize = useRef(0);
  const [step, setStep] = useState<Step | null>(null);
  const [processing, setProcessing] = useState(false);
  const [processed, setProcessed] = useState(0);
  const [started, setStarted] = useState<Set<string>>(new Set());
  const [error, setError] = useState<string | null>(null);

  const hops = hopsOf(fields.hops);
  const maxSizes = Math.max(hops, 0);
  const activeSizes = sizes.slice(0, maxSizes);
  const paying = batch ? payingCoins(coins, hops) : coins;
  const utxoCount = batch ? paying.length : 1;
  const set = (key: keyof DenialFields) => (value: string) => setFields({ ...fields, [key]: digits(value) });
  const coin = coins[0];

  const start = async () => {
    const sizeSats = targetSizes(
      sizes.map((s) => s.text),
      hops,
    );
    const delay = delaySeconds(fields);
    const blocked = denialInputError({
      hops,
      delaySeconds: delay,
      batch: batch ? coins : null,
      valueSats: batch ? null : (coin?.valueSats ?? 0),
      sizes: sizeSats,
      symbol: ticker.symbol,
    });
    if (blocked) {
      setError(blocked);
      return;
    }
    const targetUtxoSizes = spreadTargetSizes(sizeSats, hops) ?? [];
    setProcessing(true);
    setProcessed(started.size);
    setError(null);
    let failed: string | null = null;
    // A retry after a failed batch skips the coins whose denial runs already.
    for (const c of paying.filter((p) => !started.has(p.output))) {
      try {
        await bitwindowd.createDenial({ txid: c.txid, vout: c.vout, numHops: hops, delaySeconds: delay, targetUtxoSizes });
        setStarted((done) => new Set(done).add(c.output));
        setProcessed((n) => n + 1);
      } catch (err) {
        failed = batch ? `Failed on UTXO ${c.output}: ${errorText(err)}` : `Failed: ${errorText(err)}`;
        break;
      }
    }
    await queryClient.invalidateQueries({ queryKey: keys.l1 });
    setProcessing(false);
    if (failed) {
      setError(failed);
      return;
    }
    (onBack ?? onClose)();
  };

  const stepPanel = (title: string, children: ReactNode) => (
    <Panel
      title={title}
      onClose={onClose}
      onBack={() => setStep(null)}
      footer={<Button label="Done" onClick={() => setStep(null)} />}
    >
      <Fields>{children}</Fields>
    </Panel>
  );
  const numberField = (label: string, key: keyof DenialFields) => (
    <Field label={label} value={fields[key]} onChange={set(key)} placeholder="0" inputMode="numeric" />
  );

  if (step === 'delay') {
    return stepPanel(
      'Random Delay Up To',
      <>
        {numberField('Days', 'days')}
        {numberField('Hours', 'hours')}
        {numberField('Minutes', 'minutes')}
      </>,
    );
  }
  if (step === 'hops') {
    return stepPanel('Stop After', numberField('Hops', 'hops'));
  }
  if (step === 'sizes') {
    return stepPanel(
      'Target Sizes',
      <>
        <Note>With at least one UTXO of size:</Note>
        {activeSizes.map((size, i) => (
          <Field
            key={size.id}
            label={`Size ${i + 1}, ${ticker.symbol}`}
            value={size.text}
            placeholder="0"
            inputMode="decimal"
            onChange={(text) => setSizes(sizes.map((s) => (s.id === size.id ? { ...s, text } : s)))}
            trailing={
              <FieldButton icon="x" label="Remove" onClick={() => setSizes(sizes.filter((s) => s.id !== size.id))} />
            }
          />
        ))}
        {sizes.length < maxSizes && (
          <Row
            icon="plus"
            title="Add Target Size"
            onClick={() => setSizes([...sizes, { id: nextSize.current++, text: '' }])}
          />
        )}
      </>,
    );
  }

  const entered = targetSizes(
    activeSizes.map((s) => s.text),
    hops,
  );
  const sizesText =
    entered.length === 0 ? 'Add' : entered.length === 1 ? formatCoin(entered[0], ticker.symbol) : `${entered.length} sizes`;
  const label = processing
    ? batch
      ? `Processing (${processed}/${utxoCount})...`
      : 'Starting...'
    : batch
      ? 'Deny All'
      : 'Start';

  return (
    <Panel
      title={batch ? 'Deny All UTXOs' : 'Deny'}
      onClose={onClose}
      onBack={onBack}
      busy={processing}
      footer={
        <>
          <FormError error={error} />
          <Button label={label} onClick={processing ? null : () => void start()} />
        </>
      }
    >
      {batch ? (
        <Note>
          {utxoCount === coins.length
            ? `Starting deniability on ${utxoCount} UTXOs`
            : `Starting deniability on ${utxoCount} of ${coins.length} UTXOs. The others are too small for ${hopsText(hops)}.`}
        </Note>
      ) : (
        coin && (
          <FactRow icon="coins" title={formatCoin(coin.valueSats, ticker.symbol)} subtitle={shortOutput(coin.output)} />
        )
      )}
      <GroupTitle>Send Coins to Yourself</GroupTitle>
      <SumRow label="Random Delay Up To" value={delayText(fields)} onClick={() => setStep('delay')} />
      <SumRow label="Stop After" value={hopsText(hops)} onClick={() => setStep('hops')} />
      <SumRow label="Target Sizes" value={sizesText} onClick={() => setStep('sizes')} />
      <SumRow label="Fee per Hop" value={formatCoin(feePerHopSats, ticker.symbol)} />
      <SumRow label="Total Fee" value={formatCoin(maxSizes * feePerHopSats * utxoCount, ticker.symbol)} />
      <GroupTitle>Defaults</GroupTitle>
      <ChoiceRow
        icon="clock"
        title="Normal"
        subtitle={defaultsText(normalDefaults)}
        selected={usesDefaults(fields, normalDefaults)}
        onClick={() => setFields(normalDefaults)}
      />
      <ChoiceRow
        icon="shield"
        title="Paranoid"
        subtitle={defaultsText(paranoidDefaults)}
        selected={usesDefaults(fields, paranoidDefaults)}
        onClick={() => setFields(paranoidDefaults)}
      />
    </Panel>
  );
}
