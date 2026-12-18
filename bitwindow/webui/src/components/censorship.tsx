'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useEffect, useMemo, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CaretDownIcon, QuestionIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { useMoney } from '@/components/news-parts';
import { TransactionDialog } from '@/components/transaction-dialog';
import { Button, Card, cx, DotsMenu, InlineError, StatusDot, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { BitwindowdService, type MempoolTransaction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { NodeMode } from '@/gen/walletmanager/v1/walletmanager_pb';
import { formatTime } from '@/lib/format';
import {
  alarmScore,
  alarmText,
  type BlockStatsByHeight,
  blockStatsWindow,
  blocksEligible,
  blocksWaited,
  compactDuration,
  compareMempoolTx,
  isAlarmed,
  maxPendingRows,
  referenceBlocks,
  referenceFeeRateAt,
  scoreOf,
  type WatchSort,
  waitedMs,
  watchEmptyText,
  watchStatusText,
} from '@/lib/mempool-watch';
import { usePhone } from '@/lib/phone';
import { useNodeMode } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';

const pollInterval = 5000;
const searchDelay = 300;
export const watchKey = ['mempoolWatch'];

/** What the watcher of bitwindowd recorded, read every 5 seconds. */
function useMempoolWatch(search: string) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  return useQuery({
    queryKey: [...watchKey, search],
    queryFn: async () => {
      const status = await bitwindowd.getMempoolWatchStatus({});
      const tip = status.tipHeight;
      const from = tip > blockStatsWindow ? tip - blockStatsWindow : 0;
      const stats = await bitwindowd.listBlockStats({ fromHeight: from, toHeight: tip });
      const pending = await bitwindowd.listMempoolTransactions({ limit: maxPendingRows, txid: search });
      const byHeight: BlockStatsByHeight = new Map(stats.blocks.map((b) => [b.height, b]));
      const eligible = new Map(pending.transactions.map((tx) => [tx.txid, blocksEligible(tx, byHeight, tip)]));
      return {
        status,
        tip,
        fstar: referenceFeeRateAt(byHeight, tip),
        rows: pending.transactions,
        total: Number(pending.total),
        eligible,
      };
    },
    refetchInterval: pollInterval,
    placeholderData: (previous) => previous,
  });
}

type Column = { label: string; sort: WatchSort | null; width: string; right?: boolean };

const columns: Column[] = [
  { label: 'Txid', sort: null, width: '130px' },
  { label: 'Fee rate', sort: 'feeRate', width: '90px', right: true },
  { label: 'Fee', sort: 'fee', width: '170px', right: true },
  { label: 'vSize', sort: 'vsize', width: '70px', right: true },
  { label: 'First seen', sort: 'firstSeen', width: '120px' },
  { label: 'Blocks waited', sort: 'blocksWaited', width: '110px', right: true },
  { label: 'Blocks eligible', sort: 'blocksEligible', width: '120px', right: true },
  { label: 'Score', sort: 'score', width: '110px', right: true },
  { label: 'Time waited', sort: 'timeWaited', width: '100px', right: true },
];

const tracks = columns.map((c) => c.width).join(' ');

/** Every transaction in the mempool, how long it waited, and a score that shows censorship. */
export function CensorshipPage() {
  const phone = usePhone();
  const nodeMode = useNodeMode();
  const [search, setSearch] = useState('');
  const [query, setQuery] = useState('');
  const [sort, setSort] = useState<{ by: WatchSort; descending: boolean }>({ by: 'score', descending: true });
  const [action, setAction] = useState<'enable' | 'disable' | 'reset' | null>(null);
  const [txid, setTxid] = useState<string | null>(null);
  const [info, setInfo] = useState(false);
  const watch = useMempoolWatch(query);
  const { coin } = useMoney();

  useEffect(() => {
    const timer = setTimeout(() => setQuery(search.trim()), searchDelay);
    return () => clearTimeout(timer);
  }, [search]);

  const data = watch.data;
  const status = data?.status;
  const loading = data === undefined;
  const readError = watch.error ? errorText(watch.error) : null;
  const ctx = useMemo(
    () => ({ fstar: data?.fstar ?? null, eligible: data?.eligible ?? new Map<string, number>(), tip: data?.tip ?? 0, now: new Date() }),
    [data],
  );
  const rows = useMemo(
    () => [...(data?.rows ?? [])].sort((a, b) => compareMempoolTx(sort.by, sort.descending, ctx, a, b)),
    [data, sort, ctx],
  );
  const alarmCount = (data?.rows ?? []).filter((tx) => isAlarmed(tx, ctx.fstar, ctx.tip)).length;
  const truncated = data !== undefined && data.total > data.rows.length;
  const light = nodeMode.data?.mode === NodeMode.LIGHT;
  const onSort = (by: WatchSort) => setSort(by === sort.by ? { by, descending: !sort.descending } : { by, descending: true });

  const searchField = (
    <TextInput
      aria-label="Search txid"
      placeholder="Search txid"
      value={search}
      onChange={(e) => setSearch(e.target.value)}
      className="w-full sm:w-[280px]"
    />
  );
  const truncatedLine = truncated && (
    <span className="text-[12px] text-ink-2">{`Showing the first ${maxPendingRows} of ${data.total} candidates`}</span>
  );
  const alarm = alarmCount > 0 && (
    <div role="alert" className="flex items-center gap-2 rounded-control bg-negative px-3 py-[10px] text-[13px] font-semibold text-surface">
      <span className="h-[7px] w-[7px] shrink-0 rounded-full bg-surface" />
      {alarmText(alarmCount)}
    </div>
  );
  const scoreInfo = info && (
    <div className="rounded-control bg-chip px-3 py-2 text-[12px]">
      <div className="font-semibold">Score = (fee rate − F*) / F* × blocks waited</div>
      <div className="text-ink-2">
        {`F* is the mean fees of the last ${referenceBlocks} blocks spread over a full block, in sat/vB. A well-paying transaction that keeps waiting scores higher; above ${alarmScore} counts as censored.`}
      </div>
    </div>
  );

  const table = (
    <div role="table" aria-label="Mempool transactions" className="flex min-h-0 flex-1 flex-col overflow-auto">
      <div className="flex min-w-max flex-col">
        <div
          role="row"
          style={{ gridTemplateColumns: tracks }}
          className="sticky top-0 z-10 grid h-[30px] items-center gap-x-3 border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2"
        >
          {columns.map((c) =>
            c.sort ? (
              <span key={c.label} className={cx('flex items-center gap-1', c.right && 'justify-end')}>
                <button
                  type="button"
                  role="columnheader"
                  aria-sort={sort.by === c.sort ? (sort.descending ? 'descending' : 'ascending') : 'none'}
                  onClick={() => onSort(c.sort as WatchSort)}
                  className={cx('flex items-center gap-1 hover:text-ink', sort.by === c.sort && 'text-ink')}
                >
                  {c.label}
                  {sort.by === c.sort && <CaretDownIcon size={10} className={sort.descending ? undefined : 'rotate-180'} />}
                </button>
                {c.sort === 'score' && (
                  <button
                    type="button"
                    aria-label="About the score"
                    aria-expanded={info}
                    className="flex hover:text-ink"
                    onClick={() => setInfo(!info)}
                  >
                    <QuestionIcon size={14} />
                  </button>
                )}
              </span>
            ) : (
              <span key={c.label} role="columnheader">
                {c.label}
              </span>
            ),
          )}
        </div>
        {rows.length === 0 ? (
          <div className="px-[10px] py-4 text-[13px] text-ink-2">{watchEmptyText(status, query)}</div>
        ) : (
          rows.map((tx) => (
            <WatchRow key={tx.txid} tx={tx} ctx={ctx} coin={coin} onOpen={() => setTxid(tx.txid)} />
          ))
        )}
      </div>
    </div>
  );

  let body: ReactNode;
  if (light) {
    body = <Card className="p-4 text-[13px] text-ink-2">Transaction Censorship needs a full node.</Card>;
  } else if (phone) {
    body = (
      <Card className="flex min-h-0 flex-1 flex-col gap-4 p-4">
        <div className="flex flex-col gap-2">
          <div className="flex gap-2">
            <Button
              variant={status?.enabled ? 'secondary' : 'primary'}
              disabled={loading}
              onClick={() => setAction(status?.enabled ? 'disable' : 'enable')}
            >
              {status?.enabled ? 'Stop watching' : 'Start watching'}
            </Button>
            <Button variant="secondary" disabled={loading} onClick={() => setAction('reset')}>
              Reset tracker
            </Button>
          </div>
          <span className="text-[13px] text-ink-2">{watchStatusText(status)}</span>
          {searchField}
        </div>
        {alarm}
        {truncatedLine}
        {scoreInfo}
        {table}
      </Card>
    );
  } else {
    body = (
      <>
        <Card className="flex shrink-0 items-center gap-3 px-4 py-3">
          <StatusDot tone={status?.enabled ? 'success' : 'neutral'} />
          <span className="min-w-0 flex-1 truncate text-[13px]">{watchStatusText(status)}</span>
          <Button variant="secondary" disabled={loading} onClick={() => setAction(status?.enabled ? 'disable' : 'enable')}>
            {status?.enabled ? 'Stop watching' : 'Start watching'}
          </Button>
          {!loading && <DotsMenu label="Watch menu" items={[{ label: 'Reset tracker', onSelect: () => setAction('reset') }]} />}
        </Card>
        {alarm}
        <Card className="flex min-h-0 flex-1 flex-col gap-3 p-4 pb-2">
          <div className="flex items-center gap-3">
            {searchField}
            <div className="flex-1" />
            {truncatedLine}
          </div>
          {scoreInfo}
          {table}
        </Card>
      </>
    );
  }

  return (
    <div className="flex min-h-0 flex-1 flex-col gap-3">
      <div className="flex flex-col gap-0.5">
        <h1 className="text-[20px] font-semibold">Transaction Censorship</h1>
        <p className="text-[13px] text-ink-2">Every transaction in the mempool and how long it has waited to be mined.</p>
        <InlineError>{readError}</InlineError>
      </div>
      {body}
      {action && <WatchDialog action={action} onClose={() => setAction(null)} />}
      {txid && <TransactionDialog txid={txid} onClose={() => setTxid(null)} />}
    </div>
  );
}

function WatchRow({
  tx,
  ctx,
  coin,
  onOpen,
}: {
  tx: MempoolTransaction;
  ctx: { fstar: number | null; eligible: Map<string, number>; tip: number; now: Date };
  coin: (sats: bigint) => string;
  onOpen: () => void;
}) {
  const score = scoreOf(tx, ctx.fstar, ctx.tip);
  const alarmed = isAlarmed(tx, ctx.fstar, ctx.tip);
  const cells: [string, boolean?][] = [
    [`${tx.txid.slice(0, 10)}…`],
    [tx.feeRate.toFixed(1), true],
    [coin(tx.feeSats), true],
    [`${tx.vsize}`, true],
    [formatTime(new Date(Number(tx.firstSeen?.seconds ?? 0n) * 1000))],
    [`${blocksWaited(tx, ctx.tip)}`, true],
    [`${ctx.eligible.get(tx.txid) ?? 0}`, true],
    [score === null ? '…' : score.toFixed(1), true],
    [compactDuration(waitedMs(tx, ctx.now)), true],
  ];
  return (
    <button
      type="button"
      role="row"
      title={tx.txid}
      onClick={onOpen}
      style={{ gridTemplateColumns: tracks }}
      className={cx(
        'grid h-9 shrink-0 items-center gap-x-3 border-b border-sunken px-[10px] text-left text-[13px] hover:bg-canvas',
        alarmed && 'bg-negative/10',
      )}
    >
      {cells.map(([text, right], i) => (
        <span
          key={columns[i].label}
          role="cell"
          className={cx('truncate', right && 'text-right', i === 7 && alarmed && 'text-negative')}
        >
          {text}
        </span>
      ))}
    </button>
  );
}

const actionText = {
  enable: { title: 'Start watching', button: 'Start watching', failed: 'Could not start the watcher' },
  disable: { title: 'Stop watching', button: 'Stop watching', failed: 'Could not stop the watcher' },
  reset: { title: 'Reset tracker', button: 'Reset tracker', failed: 'Could not reset the tracker' },
};

/** Sends one change of the watcher with the wallet password. */
function WatchDialog({ action, onClose }: { action: 'enable' | 'disable' | 'reset'; onClose: () => void }) {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('watch-password', true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const text = actionText[action];
  const submit = async () => {
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      if (action === 'reset') {
        await bitwindowd.resetMempoolWatch({}, options);
      } else {
        await bitwindowd.setMempoolWatch({ enabled: action === 'enable' }, options);
      }
      await queryClient.invalidateQueries({ queryKey: watchKey });
      onClose();
    } catch (err) {
      setError(`${text.failed}: ${errorText(err)}`);
      setBusy(false);
    }
  };
  return (
    <Dialog title={text.title} onClose={onClose} onSubmit={() => void submit()} closable={!busy} className="w-[420px]">
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} className="w-full">
        {text.button}
      </Button>
    </Dialog>
  );
}
