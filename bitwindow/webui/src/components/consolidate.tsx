'use client';

import { useRouter } from 'next/navigation';
import { type ReactNode, useMemo, useState } from 'react';
import { useConsolidationRuns, useTransactionEntries } from '@/components/consolidation-store';
import { type Column, DataTable } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import { CaretDownIcon, CheckIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Button, Card, cx, DetailGroup, DetailLine, DotsMenu, InlineError, Menu, StatusCell } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { RunStatus } from '@/gen/consolidation/v1/consolidation_pb';
import type { UnspentOutput } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  coinCountText,
  consolidationBlockReason,
  destinationKindFor,
  feeRates,
  isSelected,
  limitSteps,
  planConsolidation,
  planNotes,
  type SelectionBase,
  transactionCountText,
} from '@/lib/consolidation';
import type { CallOptions, ConsolidationRun, ConsolidationRuns } from '@/lib/consolidation-runs';
import { formatCoin, formatTime, shortId } from '@/lib/format';
import { type Tone, walletPath } from '@/lib/l1';
import { usePhone } from '@/lib/phone';
import { useFrozenCoins, useNetwork, useUtxos, useWallets } from '@/lib/queries';
import { coinHolds, holdOf, isHeld, utxoKey, utxoTime } from '@/lib/utxos';

function Checkbox({
  checked,
  disabled,
  label,
  text,
  onChange,
}: {
  checked: boolean;
  disabled?: boolean;
  label: string;
  text?: string;
  onChange: (value: boolean) => void;
}) {
  return (
    <label
      className={cx(
        'flex h-8 items-center gap-2 text-[13px] whitespace-nowrap',
        disabled ? 'opacity-50' : 'cursor-pointer',
      )}
    >
      <input
        type="checkbox"
        aria-label={label}
        className="peer sr-only"
        checked={checked}
        disabled={disabled}
        onChange={(e) => onChange(e.target.checked)}
      />
      <span
        className={cx(
          'flex h-5 w-5 shrink-0 items-center justify-center rounded-small border peer-focus-visible:outline-2 peer-focus-visible:outline-accent/60',
          checked ? 'border-accent bg-accent text-surface' : 'border-line bg-surface',
        )}
      >
        {checked && <CheckIcon size={12} />}
      </span>
      {text}
    </label>
  );
}

function CardHeader({ title, subtitle, end }: { title: string; subtitle?: string; end?: ReactNode }) {
  return (
    <div className="flex items-start gap-3">
      <div className="flex min-w-0 flex-1 flex-col gap-0.5">
        <h2 className="text-[16px] font-semibold">{title}</h2>
        {subtitle && <p className="text-[13px] text-ink-2">{subtitle}</p>}
      </div>
      {end}
    </div>
  );
}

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

function statusTone(status: RunStatus): Tone {
  switch (status) {
    case RunStatus.SENDING:
    case RunStatus.PENDING:
      return 'warning';
    case RunStatus.CONFIRMED:
      return 'success';
    case RunStatus.FAILED:
      return 'error';
    default:
      return 'neutral';
  }
}

type RunAction = { label: 'Unfreeze' | 'Send again' | 'Clear'; run: ConsolidationRun | null };

/** Merges many small coins into one, in transactions the standard size limit caps. */
export function ConsolidatePage() {
  const store = useConsolidationRuns();
  const wallets = useWallets();
  const network = useNetwork();
  const utxos = useUtxos();
  const frozen = useFrozenCoins();
  const phone = usePhone();
  const router = useRouter();
  useTransactionEntries(true);
  const password = useWalletPassword('consolidate-password');
  const ticker = network.ticker;
  const coin = (sats: number) => formatCoin(sats, ticker.symbol);

  const [limitIndex, setLimitIndex] = useState(4);
  const [feeRate, setFeeRate] = useState(1);
  const [hideFrozen, setHideFrozen] = useState(false);
  const [base, setBase] = useState<SelectionBase>('limit');
  const [overrides, setOverrides] = useState(new Map<string, boolean>());
  const [error, setError] = useState<string | null>(null);
  const [action, setAction] = useState<RunAction | null>(null);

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

  const chooseBase = (next: SelectionBase) => {
    setBase(next);
    setOverrides(new Map());
  };

  const start = async () => {
    const reason = consolidationBlockReason(wallet);
    if (reason !== null || walletId === null) {
      setError(reason ?? 'No wallet is active.');
      return;
    }
    const options = password.take();
    setError(null);
    try {
      await store.start(walletId, plan, options);
    } catch (err) {
      setError(errorText(err));
    }
  };

  if (blocked !== null) {
    return (
      <Card className="flex shrink-0 flex-col gap-3 p-4">
        <CardHeader title="Consolidate" subtitle="Merge many small coins into one coin." />
        <p className="text-[13px] text-ink-2">{blocked}</p>
      </Card>
    );
  }

  const belowLimit = coins.filter((c) => !held.has(utxoKey(c)) && Number(c.amountSats) <= limitSats);
  const belowSats = belowLimit.reduce((sum, c) => sum + Number(c.amountSats), 0);
  const belowText = `${coinCountText(belowLimit.length)} ${belowLimit.length === 1 ? 'is' : 'are'} below the limit`;
  const limitCard = (
    <Card className="flex shrink-0 flex-col gap-2 p-4">
      <CardHeader
        title="Coin size limit"
        subtitle="Select every coin below this value."
        end={phone ? undefined : <span className="text-[15px] font-semibold whitespace-nowrap">{coin(limitSats)}</span>}
      />
      <input
        type="range"
        aria-label="Coin size limit"
        min={0}
        max={limitSteps.length - 1}
        step={1}
        value={limitIndex}
        onChange={(e) => {
          setLimitIndex(Number(e.target.value));
          chooseBase('limit');
        }}
        className="h-6 w-full accent-[var(--color-accent)]"
      />
      {phone && <span className="text-[15px] font-semibold">{coin(limitSats)}</span>}
      <div className="flex flex-col gap-1 text-[12px] text-ink-2 sm:flex-row sm:gap-3">
        <span className="flex-1">{belowText}</span>
        <span>{coin(belowSats)}</span>
      </div>
    </Card>
  );

  const frozenCount = coins.filter((c) => held.has(utxoKey(c))).length;
  const columns: Column<UnspentOutput>[] = [
    {
      key: 'pick',
      label: '',
      width: '32px',
      cell: (c) => {
        const key = utxoKey(c);
        return (
          <Checkbox
            label={`Select ${key}`}
            checked={isSelected(c, selection)}
            disabled={held.has(key)}
            onChange={(value) => setOverrides(new Map(overrides).set(key, value))}
          />
        );
      },
    },
    {
      key: 'date',
      label: 'Date',
      width: phone ? 'minmax(0,1fr)' : '130px',
      cell: (c) => {
        const time = utxoTime(c);
        return time ? formatTime(time) : '—';
      },
    },
    {
      key: 'amount',
      label: 'Amount',
      width: phone ? '150px' : '150px',
      right: true,
      cell: (c) => coin(Number(c.amountSats)),
    },
    ...(phone
      ? []
      : [
          {
            key: 'label',
            label: 'Label',
            width: '110px',
            cell: (c: UnspentOutput) => {
              const hold = holdOf(holds, utxoKey(c));
              return hold === 'locked' ? 'Locked' : hold === 'frozen' ? 'Frozen' : c.label;
            },
          },
          {
            key: 'coin',
            label: 'Coin',
            width: '110px',
            cell: (c: UnspentOutput) => <span title={utxoKey(c)}>{`${c.txid.slice(0, 6)}..:${c.vout}`}</span>,
          },
          {
            key: 'address',
            label: 'Address',
            width: 'minmax(140px,1fr)',
            cell: (c: UnspentOutput) => (
              <span className="font-mono" title={c.address}>
                {shortId(c.address, 8)}
              </span>
            ),
          },
        ]),
  ];
  const coinsCard = (
    <Card className={cx('flex min-w-0 flex-col', phone ? 'shrink-0' : 'min-h-[240px] flex-1')}>
      <div className="flex flex-col gap-2 px-4 pt-4 pb-2">
        <CardHeader
          title="Coins"
          subtitle={`${selected.length} of ${coinCountText(coins.length)} selected`}
          end={
            phone ? undefined : (
              <div className="flex items-center gap-2">
                <Checkbox
                  label="Hide frozen"
                  text={`Hide frozen (${frozenCount})`}
                  checked={hideFrozen}
                  onChange={setHideFrozen}
                />
                <DotsMenu
                  label="Coins menu"
                  items={[
                    { label: 'Select all', onSelect: () => chooseBase('all') },
                    { label: 'Clear', onSelect: () => chooseBase('none') },
                  ]}
                />
              </div>
            )
          }
        />
        {phone && (
          <div className="flex flex-wrap justify-between gap-1">
            <Button variant="ghost" className="px-2" onClick={() => setHideFrozen(!hideFrozen)}>
              {hideFrozen ? `Show frozen (${frozenCount})` : `Hide frozen (${frozenCount})`}
            </Button>
            <Button variant="ghost" className="px-2" onClick={() => chooseBase('all')}>
              Select all
            </Button>
            <Button variant="ghost" className="px-2" onClick={() => chooseBase('none')}>
              Clear
            </Button>
          </div>
        )}
        <InlineError>{readError}</InlineError>
      </div>
      <DataTable
        label="Coins"
        columns={columns}
        rows={loading ? [] : visible}
        rowId={utxoKey}
        empty={loading ? 'Waiting for enforcer to start and wallet to sync..' : 'This wallet holds no coins'}
        fit={phone}
        className={phone ? 'max-h-[480px] px-2 pb-2' : 'px-2 pb-2'}
      />
    </Card>
  );

  const waits = store.running ? null : store.startBlockReason;
  const notes = planNotes(plan, coins.length - plan.coinCount + plan.transactionCount);
  const planBody = (
    <div className="flex flex-col gap-3">
      <InlineError>{error}</InlineError>
      <div className="flex items-center gap-3 text-[13px]">
        <span className="flex-1 text-ink-2">Fee rate</span>
        <Menu
          items={feeRates.map((rate) => ({
            label: `${rate} ${ticker.subunitSingular}/vB`,
            checked: rate === feeRate,
            onSelect: () => setFeeRate(rate),
          }))}
          trigger={(toggle) => (
            <button
              type="button"
              aria-label="Fee rate"
              onClick={toggle}
              className="flex h-8 w-[130px] items-center justify-between gap-1.5 rounded-control bg-sunken px-[10px] text-[13px] font-semibold"
            >
              {`${feeRate} ${ticker.subunitSingular}/vB`}
              <CaretDownIcon size={12} className="text-ink-2" />
            </button>
          )}
        />
      </div>
      <DetailGroup>
        <DetailLine label="Coins" value={`${plan.coinCount}`} />
        <DetailLine label="Transactions" value={`${plan.transactionCount}`} />
        <DetailLine label="Largest transaction" value={`${plan.largestVbytes} vB`} />
        <DetailLine label="Total fee" value={coin(plan.totalFeeSats)} />
        <DetailLine label="You get" value={coin(plan.totalOutputSats)} />
      </DetailGroup>
      {password.field}
      <Button
        className="w-full"
        busy={store.running}
        disabled={plan.isEmpty || waits !== null || loading || readError !== null}
        onClick={() => void start()}
      >
        {`Consolidate ${plan.coinCount} coins`}
      </Button>
      {waits !== null && <p className="text-[12px] text-ink-2">{waits}</p>}
      {notes.map((note) => (
        <p key={note} className={cx('text-[12px] text-ink-2', !phone && 'rounded-small bg-canvas p-3')}>
          {note}
        </p>
      ))}
    </div>
  );

  const runsCard = store.runs.length > 0 && (
    <RunsCard
      store={store}
      phone={phone}
      coin={coin}
      onShow={(txid) => router.push(`${walletPath}?tx=${txid}`)}
      onAction={setAction}
    />
  );

  return (
    <>
      {phone ? (
        <div className="flex flex-col gap-3">
          {limitCard}
          {coinsCard}
          {runsCard}
          <Card className="flex shrink-0 flex-col gap-3 p-4">
            <CardHeader title="Plan" />
            {planBody}
          </Card>
        </div>
      ) : (
        <div className="flex min-h-0 flex-1 gap-3">
          <div className="flex min-w-0 flex-1 flex-col gap-3">
            {limitCard}
            {coinsCard}
            {runsCard && <div className="flex max-h-[280px] shrink-0 flex-col">{runsCard}</div>}
          </div>
          <Card className="flex w-[380px] shrink-0 flex-col overflow-hidden">
            <h2 className="px-4 pt-4 pb-3 text-[16px] font-semibold">Plan</h2>
            <div className="min-h-0 flex-1 overflow-y-auto px-4 pb-4">{planBody}</div>
          </Card>
        </div>
      )}
      {action && <RunActionDialog store={store} action={action} onClose={() => setAction(null)} />}
    </>
  );
}

function RunsCard({
  store,
  phone,
  coin,
  onShow,
  onAction,
}: {
  store: ConsolidationRuns;
  phone: boolean;
  coin: (sats: number) => string;
  onShow: (txid: string) => void;
  onAction: (action: RunAction) => void;
}) {
  const runs = store.runs;
  const runMenu = (run: ConsolidationRun) => [
    ...(run.txid !== null ? [{ label: 'Show', onSelect: () => onShow(run.txid as string) }] : []),
    ...(store.isDropped(run) ? [{ label: 'Send again', onSelect: () => onAction({ label: 'Send again', run }) }] : []),
    ...(run.canUnfreeze ? [{ label: 'Unfreeze', onSelect: () => onAction({ label: 'Unfreeze', run }) }] : []),
  ];
  const headerItems = [
    ...(store.running ? [{ label: 'Stop', onSelect: () => store.requestStop() }] : []),
    ...(store.canClear ? [{ label: 'Clear', onSelect: () => onAction({ label: 'Clear', run: null }) }] : []),
  ];
  return (
    <Card className="flex min-h-0 flex-col">
      <div className="px-4 pt-4 pb-2">
        <CardHeader
          title="Consolidation runs"
          subtitle={`BitWindow sent ${store.sentCount} of ${transactionCountText(runs.length)}. ${transactionCountText(store.confirmedCount)} confirmed.`}
          end={
            phone ? (
              <div className="flex gap-2">
                {store.running && (
                  <Button variant="secondary" onClick={() => store.requestStop()}>
                    Stop
                  </Button>
                )}
                {store.canClear && (
                  <Button variant="ghost" onClick={() => onAction({ label: 'Clear', run: null })}>
                    Clear
                  </Button>
                )}
              </div>
            ) : headerItems.length > 0 ? (
              <DotsMenu label="Runs menu" items={headerItems} />
            ) : undefined
          }
        />
      </div>
      <div className="flex min-h-0 flex-col overflow-y-auto px-4 pb-4">
        {runs.map((run) =>
          phone ? (
            <div key={run.index} className="flex flex-col gap-1 border-b border-sunken py-2 last:border-b-0">
              <span className="text-[13px] font-semibold">{`${run.index + 1} of ${runs.length} · ${run.coinCount} coins`}</span>
              <span className="text-[12px] text-ink-2">{`${coin(run.outputSats)} · ${statusLabel(store, run)}`}</span>
              <div className="flex flex-wrap gap-1">
                {runMenu(run).map((item) => (
                  <Button key={item.label} variant="ghost" className="px-2" onClick={item.onSelect}>
                    {item.label}
                  </Button>
                ))}
              </div>
            </div>
          ) : (
            <div key={run.index} className="flex items-center gap-3 py-1 text-[13px]">
              <div className="flex w-[110px] shrink-0 flex-col">
                <span>{`${run.index + 1} of ${runs.length}`}</span>
                <span className="text-[12px] text-ink-2">{`${run.coinCount} coins`}</span>
              </div>
              <span className="w-[110px] shrink-0 text-ink-2">{`${run.vbytes} vB`}</span>
              <span className="min-w-0 flex-1 truncate">{coin(run.outputSats)}</span>
              <div className="shrink-0">
                <StatusCell tone={statusTone(run.status)} label={statusLabel(store, run)} />
              </div>
              <div className="w-[28px] shrink-0">
                {runMenu(run).length > 0 && <DotsMenu label="Run menu" items={runMenu(run)} />}
              </div>
            </div>
          ),
        )}
        {runs
          .filter((r) => r.error !== null)
          .map((r) => (
            <p key={`error-${r.index}`} className="pt-1 text-[12px] whitespace-pre-line text-ink-2">
              {`Transaction ${r.index + 1}: ${r.error}`}
            </p>
          ))}
      </div>
    </Card>
  );
}

/** Asks for the wallet password, then unfreezes a run, sends it again, or clears the runs. */
function RunActionDialog({
  store,
  action,
  onClose,
}: {
  store: ConsolidationRuns;
  action: RunAction;
  onClose: () => void;
}) {
  const password = useWalletPassword('run-action-password', true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const run = action.run;

  const submit = async () => {
    const options: CallOptions = password.take();
    setBusy(true);
    setError(null);
    let failure: string | null;
    if (action.label === 'Unfreeze' && run) {
      failure = await store.unfreeze(run, options);
    } else if (action.label === 'Send again' && run) {
      failure = await store.sendAgain(run, options);
    } else {
      failure = await store.clear(options);
    }
    if (failure !== null) {
      setError(failure);
      setBusy(false);
      return;
    }
    onClose();
  };

  return (
    <Dialog title={action.label} onClose={onClose} onSubmit={() => void submit()} closable={!busy}>
      {run && (
        <DetailGroup>
          <DetailLine label="Transaction" value={`${run.index + 1} of ${store.runs.length}`} />
          <DetailLine label="Coins" value={`${run.coinCount}`} />
        </DetailGroup>
      )}
      <div className="flex flex-col gap-2">
        {password.field}
        <InlineError>{error}</InlineError>
      </div>
      <Button type="submit" busy={busy} className="w-full">
        {action.label}
      </Button>
    </Dialog>
  );
}
