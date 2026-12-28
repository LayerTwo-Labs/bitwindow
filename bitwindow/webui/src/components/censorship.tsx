'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useMemo, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { useCopy } from '@/components/modern/copy';
import { ListCard, type MenuItem, Panel, ToolPage } from '@/components/modern/page';
import { Amount, BigValue, Button, Card, CardError, Empty, Link, Row, ValueRow } from '@/components/modern/parts';
import { useMoney } from '@/components/news-parts';
import { TransactionDialog } from '@/components/transaction-dialog';
import { BitwindowdService, type MempoolTransaction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { NodeMode } from '@/gen/walletmanager/v1/walletmanager_pb';
import { formatTime, groupThousands, shortId } from '@/lib/format';
import {
  alarmScore,
  alarmText,
  type BlockStatsByHeight,
  blockStatsWindow,
  blocksEligible,
  blocksWaited,
  compareMempoolTx,
  isAlarmed,
  maxPendingRows,
  referenceBlocks,
  referenceFeeRateAt,
  scoreOf,
  type WatchContext,
  type WatchSort,
  waitedMs,
  watchEmptyText,
  watchStatusText,
} from '@/lib/mempool-watch';
import { compactDuration } from '@/lib/network';
import { usePhone } from '@/lib/phone';
import { useNodeMode } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';

const title = 'Transaction Censorship';
const subtitle = 'Every transaction in the mempool and how long it has waited to be mined.';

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

const sorts: { by: WatchSort; label: string }[] = [
  { by: 'feeRate', label: 'Fee Rate' },
  { by: 'fee', label: 'Fee' },
  { by: 'vsize', label: 'vSize' },
  { by: 'firstSeen', label: 'First Seen' },
  { by: 'blocksWaited', label: 'Blocks Waited' },
  { by: 'blocksEligible', label: 'Blocks Eligible' },
  { by: 'score', label: 'Score' },
  { by: 'timeWaited', label: 'Time Waited' },
];

const feeRateText = (tx: MempoolTransaction) => `${tx.feeRate.toFixed(1)} sat/vB`;
const scoreText = (tx: MempoolTransaction, ctx: WatchContext) => scoreOf(tx, ctx.fstar, ctx.tip)?.toFixed(1) ?? '…';

/** Every transaction in the mempool, how long it waited, and a score that shows censorship. */
export function CensorshipPage() {
  const phone = usePhone();
  const nodeMode = useNodeMode();
  const [search, setSearch] = useState('');
  const [query, setQuery] = useState('');
  const [sort, setSort] = useState<{ by: WatchSort; descending: boolean }>({ by: 'score', descending: true });
  const [txid, setTxid] = useState<string | null>(null);
  const [shown, setShown] = useState<string | null>(null);
  const watch = useMempoolWatch(query);
  const change = useWatchChange();
  const { coin } = useMoney();

  useEffect(() => {
    const timer = setTimeout(() => setQuery(search.trim()), searchDelay);
    return () => clearTimeout(timer);
  }, [search]);

  const data = watch.data;
  const status = data?.status;
  const loading = data === undefined || change.busy;
  const ctx = useMemo<WatchContext>(
    () => ({ fstar: data?.fstar ?? null, eligible: data?.eligible ?? new Map<string, number>(), tip: data?.tip ?? 0, now: new Date() }),
    [data],
  );
  const rows = useMemo(
    () => [...(data?.rows ?? [])].sort((a, b) => compareMempoolTx(sort.by, sort.descending, ctx, a, b)),
    [data, sort, ctx],
  );
  const alarmCount = (data?.rows ?? []).filter((tx) => isAlarmed(tx, ctx.fstar, ctx.tip)).length;
  const truncated = data !== undefined && data.total > data.rows.length;
  const watchError = status?.enabled && status.error !== '' ? status.error : null;
  const shortStatus =
    !status || !status.enabled || (!status.running && watchError === null)
      ? watchStatusText(status)
      : watchError !== null
        ? 'Error'
        : `Watching at Height ${groupThousands(status.tipHeight)}`;
  const readError = watch.error ? errorText(watch.error) : (change.error ?? watchError);

  if (nodeMode.data?.mode === NodeMode.LIGHT) {
    return (
      <ToolPage title={title}>
        <Card>
          <Empty>Transaction Censorship needs a full node.</Empty>
        </Card>
      </ToolPage>
    );
  }

  const menu: MenuItem[] = [
    ...sorts.map(({ by, label }) => ({
      label: by === sort.by ? `Sort by ${label} ${sort.descending ? '↓' : '↑'}` : `Sort by ${label}`,
      checked: by === sort.by,
      onSelect: () => setSort(by === sort.by ? { by, descending: !sort.descending } : { by, descending: true }),
    })),
    { label: 'About the Score', onSelect: () => setShown('score') },
    ...(loading ? [] : [{ label: 'Reset Tracker', onSelect: () => void change.run('reset') }]),
  ];

  const open = shown !== null && shown !== 'score' ? (rows.find((tx) => tx.txid === shown) ?? null) : null;
  const panel =
    shown === 'score' ? (
      <Panel title="Score" onClose={() => setShown(null)}>
        <p className="line-clamp-3 text-[16px] leading-[1.25] font-medium">Score = (fee rate − F*) / F* × blocks waited</p>
        <p className="pt-2 text-[16px] leading-[1.25]">
          {`F* is the mean fees of the last ${referenceBlocks} blocks spread over a full block, in sat/vB. A well-paying transaction that keeps waiting scores higher; above ${alarmScore} counts as censored.`}
        </p>
      </Panel>
    ) : open ? (
      <TxPanel key={open.txid} tx={open} ctx={ctx} coin={coin} onShow={() => setTxid(open.txid)} onClose={() => setShown(null)} />
    ) : undefined;

  return (
    <ToolPage title={title} search={{ query: search, onQuery: setSearch, placeholder: 'Search txid' }} filter={menu} panel={panel}>
      <ListCard
        title={shortStatus}
        trailing={
          <Link
            label={`${status?.enabled ? 'Stop' : 'Start'}${phone ? '' : ' Watching'}`}
            onClick={loading ? null : () => void change.run(status?.enabled ? 'disable' : 'enable')}
          />
        }
        top={
          <div className="flex flex-col gap-1.5 pb-2 text-[14px] leading-[1.25]">
            <p className="line-clamp-4 text-ink-2">
              {[subtitle, ...(status?.enabled && status.running ? [`${groupThousands(status.pendingCount)} in the mempool.`] : [])].join(' ')}
            </p>
            {truncated && <p className="line-clamp-2 text-ink-2">{`Showing the first ${maxPendingRows} of ${data.total} candidates`}</p>}
            {alarmCount > 0 && (
              <p role="alert" className="line-clamp-3 font-medium text-negative">
                {alarmText(alarmCount)}
              </p>
            )}
          </div>
        }
        error={readError}
        loading={loading ? watchEmptyText(status, query) : null}
        empty={watchEmptyText(status, query)}
      >
        {rows.map((tx) => {
          const alarmed = isAlarmed(tx, ctx.fstar, ctx.tip);
          const waited = blocksWaited(tx, ctx.tip);
          return (
            <Row
              key={tx.txid}
              icon={alarmed ? 'triangleAlert' : 'clock'}
              accent={alarmed}
              title={shortId(tx.txid)}
              subtitle={`${feeRateText(tx)} · ${waited} block${waited === 1 ? '' : 's'} waited`}
              trailing={<Amount value={scoreText(tx, ctx)} detail="score" className={alarmed ? 'text-negative' : undefined} />}
              chevron
              onClick={() => setShown(shown === tx.txid ? null : tx.txid)}
            />
          );
        })}
      </ListCard>
      {txid && <TransactionDialog txid={txid} onClose={() => setTxid(null)} />}
    </ToolPage>
  );
}

function TxPanel({
  tx,
  ctx,
  coin,
  onShow,
  onClose,
}: {
  tx: MempoolTransaction;
  ctx: WatchContext;
  coin: (sats: bigint) => string;
  onShow: () => void;
  onClose: () => void;
}) {
  const { copy, error } = useCopy();
  return (
    <Panel
      title={shortId(tx.txid)}
      onClose={onClose}
      menu={[{ label: 'Copy Txid', onSelect: () => copy(tx.txid) }]}
      footer={<Button label="Show Transaction" secondary onClick={onShow} />}
    >
      <BigValue value={scoreText(tx, ctx)} detail={`Score · above ${alarmScore} counts as censored`} />
      <ValueRow label="Fee Rate" value={feeRateText(tx)} />
      <ValueRow label="Fee" value={coin(tx.feeSats)} />
      <ValueRow label="Size" value={`${groupThousands(tx.vsize)} vB`} />
      <ValueRow label="First Seen" value={formatTime(new Date(Number(tx.firstSeen?.seconds ?? 0n) * 1000))} />
      <ValueRow label="Blocks Waited" value={`${blocksWaited(tx, ctx.tip)}`} />
      <ValueRow label="Blocks Eligible" value={`${ctx.eligible.get(tx.txid) ?? 0}`} />
      <ValueRow label="Time Waited" value={compactDuration(waitedMs(tx, ctx.now) / 1000)} />
      <CardError error={error} />
    </Panel>
  );
}

const failedText = {
  enable: 'Could not start the watcher',
  disable: 'Could not stop the watcher',
  reset: 'Could not reset the tracker',
};

/** Sends one change of the watcher. */
function useWatchChange() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const run = async (action: 'enable' | 'disable' | 'reset') => {
    setBusy(true);
    setError(null);
    try {
      if (action === 'reset') {
        await bitwindowd.resetMempoolWatch({});
      } else {
        await bitwindowd.setMempoolWatch({ enabled: action === 'enable' });
      }
      await queryClient.invalidateQueries({ queryKey: watchKey });
    } catch (err) {
      setError(`${failedText[action]}: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };
  return { run, busy, error };
}
