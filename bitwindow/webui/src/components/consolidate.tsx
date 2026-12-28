'use client';

import { useRouter } from 'next/navigation';
import { useMemo, useState } from 'react';
import { useConsolidationRuns, useTransactionEntries } from '@/components/consolidation-store';
import { errorText } from '@/components/l1-overview';
import { Fields } from '@/components/modern/field';
import { ListCard, type MenuItem, Panel, type Pill, ToolPage } from '@/components/modern/page';
import {
  BigValue,
  Button,
  Card,
  CardError,
  CardHead,
  ChoiceRow,
  FormError,
  GroupTitle,
  Link,
  Note,
  Row,
  SumRow,
  shortOutput,
  ValueRow,
} from '@/components/modern/parts';
import { Slider } from '@/components/modern/slider';
import { copyText, Menu } from '@/components/ui';
import { RunStatus } from '@/gen/consolidation/v1/consolidation_pb';
import {
  aboutPlanNotes,
  type ConsolidationPlan,
  coinCountText,
  consolidationBlockReason,
  consolidationSkipNotes,
  destinationKindFor,
  feeRates,
  isSelected,
  limitSteps,
  planConsolidation,
  type SelectionBase,
  transactionCountText,
} from '@/lib/consolidation';
import type { ConsolidationRun, ConsolidationRuns } from '@/lib/consolidation-runs';
import { formatCoin, formatDay, shortId } from '@/lib/format';
import { walletPath } from '@/lib/l1';
import { useFrozenCoins, useNetwork, useUtxos, useWallets } from '@/lib/queries';
import type { Ticker } from '@/lib/ticker';
import { coinHolds, holdOf, isHeld, utxoKey, utxoTime } from '@/lib/utxos';

function statusLabel(store: ConsolidationRuns, run: ConsolidationRun): string {
  if (store.isDropped(run)) {
    return 'Not in mempool';
  }
  switch (run.status) {
    case RunStatus.QUEUED:
      return 'Waits';
    case RunStatus.SENDING:
      return 'Sends';
    case RunStatus.PENDING:
      return 'In the mempool';
    case RunStatus.CONFIRMED:
      return 'Confirmed';
    case RunStatus.FAILED:
      return 'Failed';
    default:
      return 'Stopped';
  }
}

function runTitle(store: ConsolidationRuns, run: ConsolidationRun): string {
  return `${run.index + 1} of ${store.runs.length}`;
}

type PanelState = { kind: 'plan' } | { kind: 'run'; index: number };

/** Merges many small coins into one, in transactions the standard size limit caps. */
export function ConsolidatePage() {
  const store = useConsolidationRuns();
  const wallets = useWallets();
  const network = useNetwork();
  const utxos = useUtxos();
  const frozen = useFrozenCoins();
  const router = useRouter();
  useTransactionEntries(true);
  const ticker = network.ticker;
  const coin = (sats: number) => formatCoin(sats, ticker.symbol);

  const [limitIndex, setLimitIndex] = useState(4);
  const [feeRate, setFeeRate] = useState(feeRates[0]);
  const [hideFrozen, setHideFrozen] = useState(false);
  const [base, setBase] = useState<SelectionBase>('limit');
  const [overrides, setOverrides] = useState(new Map<string, boolean>());
  const [failure, setFailure] = useState<string | null>(null);
  const [planShown, setPlanShown] = useState(true);
  const [panel, setPanel] = useState<PanelState | null>(null);

  const wallet = wallets.data?.wallets.find((w) => w.id === wallets.data?.activeWalletId);
  const walletId = wallets.data?.activeWalletId || null;
  const coins = utxos.data ?? [];
  const holds = useMemo(() => coinHolds(frozen.data?.frozen ?? [], frozen.data?.drafts ?? []), [frozen.data]);
  const held = useMemo(() => new Set(coins.map(utxoKey).filter((k) => isHeld(holds, k))), [coins, holds]);
  const readError = utxos.error ? errorText(utxos.error) : frozen.error ? errorText(frozen.error) : null;
  const loading = (utxos.isPending && !utxos.error) || (frozen.isPending && !frozen.error);
  const limitSats = limitSteps[limitIndex];
  const selection = { held, overrides, base, limitSats };
  const selected = coins.filter((c) => isSelected(c, selection));
  const plan = planConsolidation({
    coins: selected,
    feeRateSatPerVbyte: feeRate,
    frozenOutpoints: held,
    destinationKind: destinationKindFor(wallet?.receiveAddressTypes[0]),
  });
  const visible = coins
    .filter((c) => !hideFrozen || !held.has(utxoKey(c)))
    .sort((a, b) => (a.amountSats < b.amountSats ? -1 : a.amountSats > b.amountSats ? 1 : 0));
  const blocked = wallets.data ? consolidationBlockReason(wallet) : null;
  const frozenCount = coins.filter((c) => held.has(utxoKey(c))).length;
  const waitReason = store.running ? null : store.startBlockReason;
  const canStart = !plan.isEmpty && !store.running && waitReason === null && !loading && readError === null;

  const select = (next: SelectionBase) => {
    setBase(next);
    setOverrides(new Map());
  };

  const start = async () => {
    const reason = consolidationBlockReason(wallet);
    if (reason !== null || walletId === null) {
      setFailure(reason ?? 'No wallet is active.');
      return;
    }
    setFailure(null);
    try {
      await store.start(walletId, plan);
    } catch (err) {
      setFailure(errorText(err));
    }
  };

  if (blocked !== null) {
    return (
      <ToolPage title="Consolidate">
        <Card>
          <Note>{blocked}</Note>
        </Card>
      </ToolPage>
    );
  }

  const filter: MenuItem[] = [
    { label: `Hide Frozen (${frozenCount})`, checked: hideFrozen, onSelect: () => setHideFrozen(!hideFrozen) },
    { label: 'Select All', onSelect: () => select('all') },
    { label: 'Clear', onSelect: () => select('none') },
  ];
  const pills: Pill[] = hideFrozen ? [{ label: 'No Frozen', onClear: () => setHideFrozen(false) }] : [];
  const planPanel = (onClose: () => void) => (
    <PlanPanel
      plan={plan}
      coinsAfter={coins.length - plan.coinCount + plan.transactionCount}
      ticker={ticker}
      feeRate={feeRate}
      onFeeRate={setFeeRate}
      running={store.running}
      waitReason={waitReason}
      failure={failure}
      onStart={canStart ? () => void start() : null}
      onClose={onClose}
    />
  );
  const openRun = panel?.kind === 'run' ? store.runs.find((r) => r.index === panel.index) : undefined;
  const shownPanel =
    panel?.kind === 'plan' ? (
      planPanel(() => {
        setPanel(null);
        setPlanShown(false);
      })
    ) : openRun ? (
      <RunPanel
        key={openRun.index}
        run={openRun}
        store={store}
        ticker={ticker}
        onShow={(txid) => router.push(`${walletPath}?tx=${txid}`)}
        onClose={() => setPanel(null)}
      />
    ) : undefined;
  const all = selected.length > 0 && selected.length === coins.length - frozenCount;
  const below = coins.filter((c) => !held.has(utxoKey(c)) && Number(c.amountSats) <= limitSats);
  const belowSats = below.reduce((sum, c) => sum + Number(c.amountSats), 0);

  return (
    <ToolPage
      title="Consolidate"
      filter={filter}
      pills={pills}
      side={planShown ? planPanel(() => setPlanShown(false)) : undefined}
      panel={shownPanel}
    >
      <Card>
        <CardHead title="Coin Size Limit" trailing={<span className="text-[16px]">{coin(limitSats)}</span>} />
        <p className="mt-1 text-[14px] leading-[1.25] text-ink-2">Select every coin below this value.</p>
        <div className="mt-3">
          <Slider
            label="Coin Size Limit"
            value={limitIndex}
            max={limitSteps.length - 1}
            onChange={(index) => {
              setLimitIndex(index);
              select('limit');
            }}
          />
        </div>
        <div className="mt-3 flex gap-3 text-[14px] leading-[1.25] text-ink-2">
          <span className="min-w-0 flex-1">{`${coinCountText(below.length)} ${below.length === 1 ? 'is' : 'are'} below the limit`}</span>
          <span>{coin(belowSats)}</span>
        </div>
      </Card>
      <div className={planShown ? '@min-[820px]:hidden' : undefined}>
        <Card className="py-2.5">
          <Row
            icon="layers"
            title="Plan"
            subtitle={`${coinCountText(plan.coinCount)} · ${transactionCountText(plan.transactionCount)}`}
            onClick={() => setPanel({ kind: 'plan' })}
          />
        </Card>
      </div>
      <ListCard
        title="Coins"
        trailing={
          coins.length > 0 && (
            <span className="flex items-center gap-2.5">
              <span className="text-[14px] text-ink-2">{`${selected.length} of ${coins.length} selected`}</span>
              <Link label={all ? 'Clear' : 'Select All'} onClick={() => select(all ? 'none' : 'all')} />
            </span>
          )
        }
        error={readError}
        loading={loading ? 'Waiting for enforcer to start and wallet to sync..' : null}
        empty={hideFrozen && coins.length > 0 ? 'No unfrozen coins' : 'This wallet holds no coins'}
      >
        {visible.map((c) => {
          const key = utxoKey(c);
          const hold = holdOf(holds, key);
          const on = isSelected(c, selection);
          const label = hold === 'locked' ? 'Locked' : hold === 'frozen' ? 'Frozen' : c.label;
          const time = utxoTime(c);
          return (
            <ChoiceRow
              key={key}
              icon={hold === 'none' ? 'coins' : 'snowflake'}
              title={coin(Number(c.amountSats))}
              subtitle={[label, shortOutput(key), ...(time ? [formatDay(time)] : [])].filter(Boolean).join(' · ')}
              selected={on}
              onClick={hold === 'none' ? () => setOverrides(new Map(overrides).set(key, !on)) : null}
            />
          );
        })}
      </ListCard>
      {store.runs.length > 0 && (
        <RunsCard store={store} ticker={ticker} onOpen={(run) => setPanel({ kind: 'run', index: run.index })} />
      )}
    </ToolPage>
  );
}

/** What the selected coins become, the cost, and the start. */
function PlanPanel({
  plan,
  coinsAfter,
  ticker,
  feeRate,
  onFeeRate,
  running,
  waitReason,
  failure,
  onStart,
  onClose,
}: {
  plan: ConsolidationPlan;
  coinsAfter: number;
  ticker: Ticker;
  feeRate: number;
  onFeeRate: (rate: number) => void;
  running: boolean;
  waitReason: string | null;
  failure: string | null;
  /** Null dims the button. */
  onStart: (() => void) | null;
  onClose: () => void;
}) {
  const [about, setAbout] = useState(false);
  const unit = `${ticker.subunitSingular}/vB`;
  if (about) {
    return (
      <Panel title="About This Plan" onClose={onClose} onBack={() => setAbout(false)}>
        <Fields>
          {aboutPlanNotes(coinsAfter).map((note) => (
            <p key={note} className="text-[16px] leading-[1.25]">
              {note}
            </p>
          ))}
        </Fields>
      </Panel>
    );
  }
  return (
    <Panel
      title="Plan"
      onClose={onClose}
      menu={[{ label: 'About This Plan', onSelect: () => setAbout(true) }]}
      footer={
        <>
          <FormError error={failure} />
          <Button
            label={plan.coinCount === 1 ? 'Consolidate 1 Coin' : `Consolidate ${plan.coinCount} Coins`}
            loading={running}
            onClick={onStart}
          />
        </>
      }
    >
      <BigValue value={formatCoin(plan.totalOutputSats, ticker.symbol)} detail="You Get" />
      <SumRow label="Coins" value={`${plan.coinCount}`} />
      <SumRow label="Transactions" value={`${plan.transactionCount}`} />
      <SumRow label="Largest Transaction" value={`${plan.largestVbytes} vB`} />
      <Menu
        items={feeRates.map((rate) => ({ label: `${rate} ${unit}`, checked: rate === feeRate, onSelect: () => onFeeRate(rate) }))}
        trigger={(toggle) => <SumRow label="Fee Rate" value={`${feeRate} ${unit}`} onClick={toggle} />}
      />
      <SumRow label="Total Fee" value={formatCoin(plan.totalFeeSats, ticker.symbol)} />
      <Note>BitWindow freezes each coin until its transaction confirms.</Note>
      {waitReason && <Note>{waitReason}</Note>}
      {consolidationSkipNotes(plan).map((note) => (
        <Note key={note}>{note}</Note>
      ))}
    </Panel>
  );
}

function RunsCard({
  store,
  ticker,
  onOpen,
}: {
  store: ConsolidationRuns;
  ticker: Ticker;
  onOpen: (run: ConsolidationRun) => void;
}) {
  const [error, setError] = useState<string | null>(null);
  const clear = async () => {
    setError(null);
    setError(await store.clear());
  };
  return (
    <Card
      title="Consolidation Runs"
      trailing={
        store.running ? (
          <Link label="Stop" onClick={() => store.requestStop()} />
        ) : store.canClear ? (
          <Link label="Clear" onClick={() => void clear()} />
        ) : undefined
      }
    >
      <p className="line-clamp-2 pb-1 text-[14px] leading-[1.25] text-ink-2">
        {`BitWindow sent ${store.sentCount} of ${transactionCountText(store.runs.length)}. ${transactionCountText(store.confirmedCount)} confirmed.`}
      </p>
      <CardError error={error} />
      {store.runs.map((run) => (
        <div key={run.index}>
          <Row
            icon="layers"
            accent={run.status === RunStatus.QUEUED || run.status === RunStatus.SENDING || run.status === RunStatus.PENDING}
            title={`${runTitle(store, run)} · ${coinCountText(run.coinCount)}`}
            subtitle={`${formatCoin(run.outputSats, ticker.symbol)} · ${statusLabel(store, run)}`}
            onClick={() => onOpen(run)}
          />
          {run.error && (
            <div className="line-clamp-6 pb-2.5 pl-14 text-[14px] leading-[1.25] break-words text-negative">
              {`Transaction ${run.index + 1}: ${run.error}`}
            </div>
          )}
        </div>
      ))}
    </Card>
  );
}

/** One transaction of a consolidation, and what the user can do with it. */
function RunPanel({
  run,
  store,
  ticker,
  onShow,
  onClose,
}: {
  run: ConsolidationRun;
  store: ConsolidationRuns;
  ticker: Ticker;
  onShow: (txid: string) => void;
  onClose: () => void;
}) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const act = async (action: () => Promise<string | null>) => {
    setBusy(true);
    setError(null);
    setError(await action());
    setBusy(false);
  };
  const txid = run.txid;
  return (
    <Panel
      title={runTitle(store, run)}
      onClose={onClose}
      busy={busy}
      footer={
        store.isDropped(run) ? (
          <>
            <FormError error={error} />
            <Button label="Send Again" loading={busy} onClick={() => void act(() => store.sendAgain(run))} />
          </>
        ) : undefined
      }
    >
      <BigValue value={formatCoin(run.outputSats, ticker.symbol)} detail={statusLabel(store, run)} />
      <ValueRow label="Coins" value={`${run.coinCount}`} />
      <ValueRow label="Size" value={`${run.vbytes} vB`} />
      {txid && <ValueRow label="Transaction" value={shortId(txid)} title={txid} onClick={() => void copyText(txid)} />}
      {(txid || run.canUnfreeze) && <GroupTitle>Other Actions</GroupTitle>}
      {txid && <Row icon="arrowRightLeft" title="Show Transaction" onClick={() => onShow(txid)} />}
      {run.canUnfreeze && <Row icon="snowflake" title="Unfreeze" onClick={() => void act(() => store.unfreeze(run))} />}
      {!store.isDropped(run) && <CardError error={error} />}
    </Panel>
  );
}
