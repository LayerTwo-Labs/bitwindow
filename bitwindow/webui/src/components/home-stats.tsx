'use client';

import { useState } from 'react';
import { BidPanel, BidRow, useBids } from '@/components/bmm-bid';
import { useMempool } from '@/components/mempool-card';
import { Panel } from '@/components/modern/page';
import { Amount, Button, CardError, CardGrid, Empty, GroupTitle, Row, StatCard, ValueRow } from '@/components/modern/parts';
import { useSoftForkStatuses } from '@/components/settings-soft-forks';
import { TransactionPanel } from '@/components/transaction-panel';
import type { RecentTransaction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { NodeMode } from '@/gen/walletmanager/v1/walletmanager_pb';
import { eventTime } from '@/lib/activity';
import { useAppRouter } from '@/lib/app-router';
import type { ShownBid } from '@/lib/bmm';
import { hasScheduledNext } from '@/lib/deniability';
import { useDenials } from '@/lib/deniability-queries';
import { blockPath, explorerPath } from '@/lib/explorer';
import { groupThousands, timeAgo } from '@/lib/format';
import { formatVsize } from '@/lib/mempool';
import { pageInMode } from '@/lib/mode';
import { feeText, shortHash, softForks } from '@/lib/overview';
import { useChainActivity } from '@/lib/overview-queries';
import { settingsPath } from '@/lib/settings';
import { useMoney } from '@/lib/unit';

const unread = '—';

const timeOf = (time: { seconds: bigint } | undefined) => new Date(Number(time?.seconds ?? 0n) * 1000);

/** The time until a later moment, such as "3 hours". */
function timeUntil(later: Date, now: Date): string {
  return timeAgo(now, later).replace(/ ago$/, '');
}

/** Latest Block, Mempool, Deniability and Soft Forks. */
export function HomeStatCards({ onBlocks, onMempool }: { onBlocks: () => void; onMempool: () => void }) {
  const router = useAppRouter();
  const chain = useChainActivity();
  const mempool = useMempool();
  const denials = useDenials();
  const forks = useSoftForkStatuses();
  const now = new Date();
  const tip = chain.blocks[0];
  const transactions = mempool.stats?.txCount;
  const next = denials.data
    ? [...denials.data.values()]
        .filter((info) => !info.isChange && !info.cancelTime && !info.pausedAt && hasScheduledNext(info))
        .map((info) => timeOf(info.nextExecutionTime))
        .sort((a, b) => a.getTime() - b.getTime())
    : null;
  const enforced = softForks.filter((fork) => forks.status(fork).label === 'Enforcing').length;
  return (
    <CardGrid minCardWidth={160}>
      <StatCard
        title="Latest Block"
        icon="layers"
        value={tip ? groupThousands(tip.height) : unread}
        detail={tip ? timeAgo(timeOf(tip.blockTime), now) : chain.blocksError ? 'Not read' : ''}
        onClick={onBlocks}
      />
      <StatCard
        title="Mempool"
        icon="clock"
        value={transactions === undefined ? unread : groupThousands(transactions)}
        detail={mempool.statsError && transactions === undefined ? 'Not read' : `transaction${transactions === 1 ? '' : 's'}`}
        onClick={onMempool}
      />
      {pageInMode('/deniability') && (
        <StatCard
          title="Deniability"
          icon="eyeOff"
          value={next ? `${next.length} active` : unread}
          detail={
            !next
              ? 'Not read'
              : next.length === 0
                ? 'No coins'
                : next[0] > now
                  ? `Next in ${timeUntil(next[0], now)}`
                  : 'Next hop now'
          }
          onClick={() => router.push('/deniability')}
        />
      )}
      <StatCard
        title="Soft Forks"
        icon="badgeCheck"
        value={`${enforced} enforced`}
        detail={forks.nodeMode.data && forks.nodeMode.data.mode !== NodeMode.FULL ? 'Remote Enforcer' : 'by your node'}
        onClick={() => router.push(settingsPath('soft-forks'))}
      />
    </CardGrid>
  );
}

/** The latest blocks. A row opens its block. */
export function LatestBlocksPanel({ onClose }: { onClose: () => void }) {
  const router = useAppRouter();
  const { blocks, blocksError } = useChainActivity();
  const now = new Date();
  return (
    <Panel title="Latest Blocks" onClose={onClose} footer={<Button label="Block Explorer" onClick={() => router.push(explorerPath)} />}>
      <CardError error={blocksError} />
      {blocks.length === 0 && !blocksError && <Empty>No blocks yet</Empty>}
      {blocks.map((block) => (
        <Row
          key={block.hash}
          icon="layers"
          title={groupThousands(block.height)}
          subtitle={eventTime(timeOf(block.blockTime), now)}
          trailing={
            <Amount
              value={`${groupThousands(block.txCount)} tx${block.txCount === 1 ? '' : 's'}`}
              detail={block.pool ? block.pool.name : shortHash(block.hash)}
            />
          }
          onClick={() => router.push(blockPath(block.hash))}
        />
      ))}
    </Panel>
  );
}

/** The state of the mempool and the latest transactions. A row opens its transaction. */
export function MempoolPanel({ onClose }: { onClose: () => void }) {
  const { txs, txError } = useChainActivity();
  const mempool = useMempool();
  const { coin, ticker } = useMoney();
  const [shown, setShown] = useState<RecentTransaction | null>(null);
  const [shownBid, setShownBid] = useState<ShownBid | null>(null);
  const bids = useBids(txs.map((tx) => tx.txid));
  const now = new Date();
  const stats = mempool.stats;
  const unit = `${ticker.subunitSingular}/vB`;
  if (shownBid) {
    return <BidPanel bid={shownBid} onBack={() => setShownBid(null)} onClose={onClose} onOpen={setShownBid} />;
  }
  if (shown) {
    return <TransactionPanel txid={shown.txid} blockHash={shown.blockHash} onBack={() => setShown(null)} onClose={onClose} />;
  }
  return (
    <Panel title="Mempool" onClose={onClose}>
      <CardError error={mempool.statsError ?? mempool.estimatesError} />
      {stats && (
        <>
          <ValueRow label="Transactions" value={groupThousands(stats.txCount)} />
          <ValueRow label="Size" value={formatVsize(stats.totalVsize)} />
          <ValueRow label="Fees" value={coin(Math.round(stats.totalFees))} />
          <ValueRow label="Median Fee" value={`${stats.medianFeeRate.toFixed(1)} ${unit}`} />
          {(mempool.estimates ?? []).map((estimate) => (
            <ValueRow key={estimate.blocks} label={`Next ${estimate.blocks} Blocks`} value={`${estimate.feeRate.toFixed(1)} ${unit}`} />
          ))}
        </>
      )}
      <GroupTitle>Latest Transactions</GroupTitle>
      <CardError error={txError ?? bids.error} />
      {txs.length === 0 && !txError && <Empty>No transactions yet</Empty>}
      {txs.map((tx) => {
        const waits = !tx.confirmedInBlock;
        const blockText = waits ? 'Waits' : `Block ${groupThousands(tx.confirmedInBlock ?? 0)}`;
        const bid = bids.bids.get(tx.txid);
        if (bid) {
          return <BidRow key={tx.txid} bid={bid} time={timeOf(tx.time)} now={now} blockText={blockText} onClick={() => setShownBid(bid)} />;
        }
        return (
          <Row
            key={tx.txid}
            icon="arrowRightLeft"
            accent={waits}
            title={shortHash(tx.txid)}
            subtitle={eventTime(timeOf(tx.time), now)}
            trailing={<Amount value={feeText(tx)} detail={blockText} />}
            onClick={() => setShown(tx)}
          />
        );
      })}
    </Panel>
  );
}
