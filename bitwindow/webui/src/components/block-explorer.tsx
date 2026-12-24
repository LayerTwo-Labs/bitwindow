'use client';

import { useInfiniteQuery, useQuery, useQueryClient } from '@tanstack/react-query';
import { useSearchParams } from 'next/navigation';
import { useEffect, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { CaretDownIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { MerkleTreeDialog } from '@/components/merkle-tree-dialog';
import { TransactionDialog } from '@/components/transaction-dialog';
import { Button, Card, cx, DetailGroup, DetailLine, DotsMenu, InlineError, SidePanel, StackedDetail, TextInput } from '@/components/ui';
import { BitcoinService } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { BitwindowdService, type Block } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  blockDate,
  blockFromNode,
  blockQuery,
  blockSearchError,
  mergeBlocks,
  middleEllipsis,
  nextBlockHashText,
  txidTableEmptyText,
} from '@/lib/explorer';
import { formatTime } from '@/lib/format';
import { usePhone } from '@/lib/phone';
import { useSync } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';

export const explorerKeys = {
  blocks: ['l1', 'explorer', 'blocks'],
  block: (hash: string) => ['l1', 'explorer', 'block', hash],
};

const morePageSize = 51;

/** The blocks from the tip down. A new block reads every loaded page again. */
function useExplorerBlocks() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const query = useInfiniteQuery({
    queryKey: explorerKeys.blocks,
    initialPageParam: 0,
    queryFn: ({ pageParam }) =>
      bitwindowd.listBlocks(pageParam === 0 ? {} : { startHeight: pageParam, pageSize: morePageSize }),
    getNextPageParam: (last, _pages, param) => {
      const lowest = last.recentBlocks.at(-1)?.height;
      if (!last.hasMore || lowest === undefined || lowest === 0 || (param !== 0 && lowest >= param)) {
        return undefined;
      }
      return lowest;
    },
  });
  const blocks = mergeBlocks(query.data?.pages.map((p) => p.recentBlocks) ?? []);
  return { ...query, blocks };
}

type Shown = { kind: 'tx'; txid: string; blockHash: string } | { kind: 'load' } | { kind: 'merkle'; block: Block };

/** The blocks of the node, a search by height or hash, and the details of one block. */
export function BlockExplorer({ embedded = false, className }: { embedded?: boolean; className?: string }) {
  const params = useSearchParams();
  const phone = usePhone();
  const sync = useSync().data?.mainchain;
  const bitcoin = useClient(BitcoinService);
  const queryClient = useQueryClient();
  const list = useExplorerBlocks();
  const [selected, setSelected] = useState<string | null>(() => (embedded ? null : params.get('block')));
  const [search, setSearch] = useState('');
  const [searchError, setSearchError] = useState<string | null>(null);
  const [shown, setShown] = useState<Shown | null>(null);

  const loaded = selected ? list.blocks.find((b) => b.hash === selected) : undefined;
  const nodeRead = useQuery({
    queryKey: explorerKeys.block(selected ?? ''),
    queryFn: async () => blockFromNode(await bitcoin.getBlock({ hash: selected ?? '' })),
    enabled: selected !== null && list.isFetched && !loaded,
    staleTime: Number.POSITIVE_INFINITY,
    retry: false,
  });
  const block = loaded ?? (nodeRead.data?.hash === selected ? nodeRead.data : undefined);

  useEffect(() => {
    if (selected && nodeRead.error && !loaded) {
      setSearchError(blockSearchError(selected, errorText(nodeRead.error)));
      setSelected(null);
    }
  }, [selected, nodeRead.error, loaded]);

  const runSearch = async () => {
    const query = blockQuery(search);
    if (!query) {
      return;
    }
    try {
      const found = blockFromNode(await bitcoin.getBlock(query));
      queryClient.setQueryData(explorerKeys.block(found.hash), found);
      setSearchError(null);
      setSelected(found.hash);
    } catch (err) {
      setSearchError(blockSearchError(search, errorText(err)));
    }
  };

  const blocksError = list.error ? `Could not read the blocks: ${errorText(list.error)}` : null;
  const loadMore = () => {
    if (list.hasNextPage && !list.isFetchingNextPage) {
      void list.fetchNextPage();
    }
  };
  const lastBlockTime = sync && sync.time > 0n ? formatTime(new Date(Number(sync.time) * 1000)) : '—';
  const count = sync ? `${sync.blocks}` : '—';
  const openTx = (txid: string, blockHash: string) => setShown({ kind: 'tx', txid, blockHash });

  const searchField = (
    <TextInput
      aria-label="Block height or hash"
      placeholder="Enter a block height or hash"
      value={search}
      onChange={(e) => setSearch(e.target.value)}
      onKeyDown={(e) => {
        if (e.key === 'Enter') {
          e.preventDefault();
          void runSearch();
        }
      }}
      className={phone ? 'min-w-0 shrink-0' : 'min-w-0 flex-1'}
    />
  );
  const errors = [searchError, blocksError].filter((e): e is string => e !== null);

  const panel = block ? (
    <BlockPanel
      block={block}
      onClose={() => setSelected(null)}
      onMerkle={() => setShown({ kind: 'merkle', block })}
      onTx={(txid) => openTx(txid, block.hash)}
    />
  ) : null;

  const dialogs = (
    <>
      {shown?.kind === 'tx' && <TransactionDialog txid={shown.txid} blockHash={shown.blockHash} onClose={() => setShown(null)} />}
      {shown?.kind === 'load' && <TransactionDialog onClose={() => setShown(null)} />}
      {shown?.kind === 'merkle' && (
        <MerkleTreeDialog txids={shown.block.txids} expectedRoot={shown.block.merkleRoot} onClose={() => setShown(null)} />
      )}
    </>
  );

  if (phone) {
    return (
      <div className={cx('flex min-h-0 min-w-0 flex-col gap-3', className)}>
        {panel ?? (
          <Card className="flex min-h-0 flex-1 flex-col gap-2 p-4">
            <div className="flex flex-col">
              <h2 className="text-[15px] font-semibold">{`# Blocks: ${count}`}</h2>
              <span className="text-[12px] text-ink-2">{`Last block time: ${lastBlockTime}`}</span>
            </div>
            {searchField}
            <div className="flex gap-2">
              <Button onClick={() => void runSearch()}>Search</Button>
              <Button variant="secondary" onClick={() => setShown({ kind: 'load' })}>
                Load transaction
              </Button>
            </div>
            {errors.map((e) => (
              <InlineError key={e}>{e}</InlineError>
            ))}
            <div
              aria-label="Blocks"
              role="list"
              className="-mx-1 flex min-h-0 flex-1 flex-col overflow-y-auto px-1 pt-2"
              onScroll={(e) => {
                const el = e.currentTarget;
                if (el.scrollTop + el.clientHeight >= el.scrollHeight * 0.8) {
                  loadMore();
                }
              }}
            >
              {list.blocks.map((b, i) => (
                <div key={b.hash} role="listitem" className="flex shrink-0 flex-col">
                  {i > 0 && (
                    <div className="flex justify-center py-2 text-ink-2">
                      <CaretDownIcon size={16} />
                    </div>
                  )}
                  <BlockColumn block={b} onOpen={() => setSelected(b.hash)} />
                </div>
              ))}
              {list.isFetchingNextPage && <div className="py-4 text-center text-[13px] text-ink-2">Loading…</div>}
            </div>
          </Card>
        )}
        {dialogs}
      </div>
    );
  }

  const columns: Column<Block>[] = [
    {
      key: 'height',
      label: 'Height',
      width: '140px',
      cell: (b) => (
        <span className="flex flex-col">
          <span>{b.height}</span>
          <span className="text-[12px] text-ink-2">{formatTime(blockDate(b))}</span>
        </span>
      ),
    },
    { key: 'hash', label: 'Hash', width: 'minmax(210px,1fr)', cell: (b) => <span title={b.hash}>{middleEllipsis(b.hash, 12)}</span> },
    {
      key: 'prev',
      label: 'Prev Hash',
      width: 'minmax(210px,1fr)',
      cell: (b) => <span title={b.previousBlockHash}>{middleEllipsis(b.previousBlockHash, 12)}</span>,
    },
    {
      key: 'merkle',
      label: 'Merkle Root',
      width: 'minmax(180px,1fr)',
      cell: (b) => <span title={b.merkleRoot}>{middleEllipsis(b.merkleRoot, 10)}</span>,
    },
    { key: 'bits', label: 'Bits', width: '90px', right: true, cell: (b) => `0x${b.bits}` },
  ];

  return (
    <div className={cx('flex min-h-0 min-w-0 flex-col gap-3', className)}>
      <Card className="flex shrink-0 flex-wrap items-center gap-x-4 gap-y-2 px-4 py-3">
        <div className="flex flex-col">
          <span className="text-[13px] font-semibold">{`# Blocks: ${count}`}</span>
          <span className="text-[12px] text-ink-2">{`Last block time: ${lastBlockTime}`}</span>
        </div>
        {searchField}
        <Button onClick={() => void runSearch()}>Search</Button>
        <DotsMenu label="Explorer menu" items={[{ label: 'Load transaction', onSelect: () => setShown({ kind: 'load' }) }]} />
      </Card>
      {errors.map((e) => (
        <InlineError key={e}>{e}</InlineError>
      ))}
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        <Card className="flex min-h-0 min-w-0 flex-1 flex-col pb-2">
          <DataTable
            label="Blocks"
            columns={columns}
            rows={list.blocks}
            rowId={(b) => b.hash}
            empty={list.isPending ? 'Loading…' : 'No blocks yet'}
            selected={block?.hash ?? null}
            onSelect={(b) => setSelected(b.hash === selected ? null : b.hash)}
            onNearEnd={loadMore}
            footer={list.isFetchingNextPage && <div className="py-4 text-center text-[13px] text-ink-2">Loading…</div>}
            menu={(b) => [
              { label: 'Show Details', onSelect: () => setSelected(b.hash) },
              { label: 'View Merkle Tree', onSelect: () => setShown({ kind: 'merkle', block: b }) },
            ]}
            className="px-2"
          />
        </Card>
        {panel}
      </div>
      {dialogs}
    </div>
  );
}

function BlockColumn({ block, onOpen }: { block: Block; onOpen: () => void }) {
  const line = (label: string, value: string) => (
    <div className="flex min-w-0 flex-col pb-1">
      <span className="text-[12px] text-ink-2">{label}</span>
      <span className="text-[13px] break-all">{value}</span>
    </div>
  );
  return (
    <button
      type="button"
      onClick={onOpen}
      aria-label={`Block ${block.height}`}
      className="flex w-full flex-col rounded-card border border-line bg-chip p-4 text-left hover:bg-canvas"
    >
      <div className="mb-2 flex w-full flex-col border-b border-line pb-2">
        <span className="text-[13px] font-semibold text-info">{block.height}</span>
        <span className="text-[12px] text-ink-2">{formatTime(blockDate(block))}</span>
      </div>
      {line('Hash', block.hash)}
      {line('Prev Hash', block.previousBlockHash)}
      {line('Merkle Root', block.merkleRoot)}
      {line('Bits', `0x${block.bits}`)}
    </button>
  );
}

function BlockPanel({
  block,
  onClose,
  onMerkle,
  onTx,
}: {
  block: Block;
  onClose: () => void;
  onMerkle: () => void;
  onTx: (txid: string) => void;
}) {
  const rows = block.txids.map((txid, n) => ({ n, txid }));
  return (
    <SidePanel title="Block Details" onClose={onClose}>
      <div className="flex flex-col">
        <span className="text-[28px] leading-[36px] font-semibold">{block.height}</span>
        <span className="text-[14px] font-medium text-ink-2">{formatTime(blockDate(block))}</span>
      </div>
      <Button variant="secondary" className="w-full shrink-0" onClick={onMerkle}>
        View Merkle Tree
      </Button>
      <DetailGroup>
        <DetailLine label="Height" value={`${block.height}`} />
        <StackedDetail label="Hash" value={block.hash} />
        <DetailLine label="Confirmations" value={`${block.confirmations}`} />
        <DetailLine label="Block Version" value={`${block.version}`} />
      </DetailGroup>
      <DetailGroup title="Block Header">
        <DetailLine label="Version" value={`${block.version}`} />
        <StackedDetail label="Previous Block Hash" value={block.previousBlockHash} />
        <StackedDetail label="Merkle Root" value={block.merkleRoot} />
        <DetailLine label="Time" value={`${block.blockTime?.seconds ?? 0n}`} />
        <DetailLine label="Bits" value={`0x${block.bits}`} />
        <DetailLine label="Nonce" value={`${block.nonce}`} />
      </DetailGroup>
      <DetailGroup>
        <StackedDetail label="Next Block Hash" value={nextBlockHashText(block)} />
        <DetailLine label="Difficulty" value={`${block.difficulty}`} />
      </DetailGroup>
      <div className="flex h-[300px] shrink-0 flex-col rounded-card border border-info">
        <DataTable
          label="Block transactions"
          rows={rows}
          rowId={(r) => r.txid}
          empty={txidTableEmptyText(block.txCount)}
          onSelect={(r) => onTx(r.txid)}
          columns={[
            { key: 'n', label: 'n', width: '40px', sort: (r) => r.n, cell: (r) => `${r.n}` },
            { key: 'txid', label: 'txid', width: 'minmax(0,1fr)', sort: (r) => r.txid, cell: (r) => middleEllipsis(r.txid, 12) },
          ]}
          className="px-1"
        />
      </div>
    </SidePanel>
  );
}
