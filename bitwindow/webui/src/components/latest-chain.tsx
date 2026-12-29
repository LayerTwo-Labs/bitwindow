'use client';

import { useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { TransactionDialog } from '@/components/transaction-dialog';
import { Card, cx, InlineError } from '@/components/ui';
import type { Block, RecentTransaction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { useAppRouter } from '@/lib/app-router';
import { blockDate, blockPath } from '@/lib/explorer';
import { formatTime } from '@/lib/format';
import { shortHash } from '@/lib/overview';
import { useChainActivity } from '@/lib/overview-queries';
import { usePhone } from '@/lib/phone';

function txDate(tx: RecentTransaction): Date {
  return new Date(Number(tx.time?.seconds ?? 0n) * 1000);
}

/** A mempool transaction is newer than each confirmed one. */
function txHeight(tx: RecentTransaction): number {
  return tx.confirmedInBlock ? tx.confirmedInBlock : 2 ** 32;
}

function phoneColumns<T>(columns: Column<T>[], phone: boolean, keep: string[]): Column<T>[] {
  return phone ? columns.filter((c) => keep.includes(c.key)) : columns;
}

/** The latest blocks. A click on a row opens the block in the explorer. */
export function LatestBlocksCard({ className }: { className?: string }) {
  const router = useAppRouter();
  const phone = usePhone();
  const { blocks, blocksError } = useChainActivity();
  const columns: Column<Block>[] = [
    { key: 'time', label: 'Time', width: '110px', sort: (b) => blockDate(b).getTime(), cell: (b) => formatTime(blockDate(b)) },
    { key: 'height', label: 'Height', width: '70px', sort: (b) => b.height, cell: (b) => `${b.height}` },
    { key: 'hash', label: 'Block Hash', width: 'minmax(150px,1fr)', sort: (b) => b.hash, cell: (b) => shortHash(b.hash) },
    { key: 'txs', label: 'Txs', width: '50px', sort: (b) => b.txCount, cell: (b) => `${b.txCount}` },
    { key: 'pool', label: 'Pool', width: 'minmax(80px,1fr)', sort: (b) => b.pool?.name ?? '', cell: (b) => b.pool?.name ?? '' },
  ];
  return (
    <Card className={cx('flex min-h-0 min-w-0 flex-col', className)}>
      <div className="flex h-[52px] shrink-0 items-center px-4">
        <h2 className="text-[15px] font-semibold">Latest Blocks</h2>
      </div>
      {blocksError && (
        <div className="px-4 pb-2">
          <InlineError>{blocksError}</InlineError>
        </div>
      )}
      <DataTable
        label="Latest Blocks"
        columns={phoneColumns(columns, phone, ['time', 'height', 'pool'])}
        rows={blocks}
        rowId={(b) => b.hash}
        empty={blocksError ? null : 'No blocks yet'}
        initialSort={{ column: 'height', ascending: false }}
        onSelect={(b) => router.push(blockPath(b.hash))}
        className="h-[300px] flex-none px-2 pb-2"
      />
    </Card>
  );
}

/** The latest transactions. A click on a row opens the transaction. */
export function LatestTransactionsCard({ className }: { className?: string }) {
  const phone = usePhone();
  const { txs, txError } = useChainActivity();
  const [shown, setShown] = useState<RecentTransaction | null>(null);
  const columns: Column<RecentTransaction>[] = [
    { key: 'time', label: 'Time', width: '110px', sort: (tx) => txDate(tx).getTime(), cell: (tx) => formatTime(txDate(tx)) },
    { key: 'fee', label: 'Fee', width: '70px', sort: (tx) => Number(tx.feeSats), cell: (tx) => `${tx.feeSats}` },
    { key: 'txid', label: 'TxID', width: 'minmax(150px,1fr)', sort: (tx) => tx.txid, cell: (tx) => shortHash(tx.txid) },
    { key: 'size', label: 'Size', width: '60px', sort: (tx) => tx.virtualSize, cell: (tx) => `${tx.virtualSize}` },
    {
      key: 'height',
      label: 'Height',
      width: '70px',
      sort: txHeight,
      cell: (tx) => (tx.confirmedInBlock ? `${tx.confirmedInBlock}` : '-'),
    },
  ];
  return (
    <Card className={cx('flex min-h-0 min-w-0 flex-col', className)}>
      <div className="flex h-[52px] shrink-0 items-center px-4">
        <h2 className="text-[15px] font-semibold">Latest Transactions</h2>
      </div>
      {txError && (
        <div className="px-4 pb-2">
          <InlineError>{txError}</InlineError>
        </div>
      )}
      <DataTable
        label="Latest Transactions"
        columns={phoneColumns(columns, phone, ['time', 'fee', 'height'])}
        rows={txs}
        rowId={(tx) => tx.txid}
        empty={txError ? null : 'No transactions yet'}
        initialSort={{ column: 'height', ascending: false }}
        onSelect={setShown}
        className="h-[300px] flex-none px-2 pb-2"
      />
      {shown && <TransactionDialog txid={shown.txid} blockHash={shown.blockHash} onClose={() => setShown(null)} />}
    </Card>
  );
}
