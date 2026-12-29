'use client';

import { useInfiniteQuery, useQuery, useQueryClient } from '@tanstack/react-query';
import { useSearchParams } from 'next/navigation';
import { useEffect, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { MerkleTree } from '@/components/merkle-tree';
import { ListCard, NearEnd, Panel, ToolPage } from '@/components/modern/page';
import { Amount, Button, Empty, GroupTitle, Link, Row, Spinner, ValueRow } from '@/components/modern/parts';
import { CoinAmount } from '@/components/modern/unit';
import { TransactionDialog } from '@/components/transaction-dialog';
import { copyText, Menu } from '@/components/ui';
import { BitcoinService } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { BitwindowdService, type Block, type ListBlocksResponse } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useAppRouter } from '@/lib/app-router';
import {
  ageText,
  blockDate,
  blockFromNode,
  blockPath,
  blockQuery,
  blockSearchError,
  blockTransactionOrder,
  mergeBlocks,
  nextBlockHashText,
  txidTableEmptyText,
} from '@/lib/explorer';
import { groupThousands, shortId } from '@/lib/format';
import { logTime } from '@/lib/logs';
import { formatDifficulty } from '@/lib/mining';
import { useNow } from '@/lib/network-queries';
import { overviewKeys } from '@/lib/overview-queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';

export const explorerKeys = {
  blocks: ['l1', 'explorer', 'blocks'],
  block: (hash: string) => ['l1', 'explorer', 'block', hash],
  transaction: (txid: string) => ['l1', 'explorer', 'transaction', txid],
};

const morePageSize = 51;
const shownTransactions = 5;

/** The blocks from the tip down, first the latest blocks of the home page. A new block reads every loaded page again. */
function useExplorerBlocks() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const query = useInfiniteQuery({
    queryKey: explorerKeys.blocks,
    initialPageParam: 0,
    initialData: () => {
      const latest = queryClient.getQueryData<ListBlocksResponse>(overviewKeys.blocks);
      return latest && { pages: [latest], pageParams: [0] };
    },
    initialDataUpdatedAt: () => queryClient.getQueryState(overviewKeys.blocks)?.dataUpdatedAt,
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

type Dialog = { kind: 'tx'; txid: string; blockHash: string } | { kind: 'load' } | { kind: 'merkle'; block: Block };

/** The blocks of the node, a search by height or hash, and the details of one block. */
export function BlockExplorer({ embedded = false }: { embedded?: boolean }) {
  const router = useAppRouter();
  const params = useSearchParams();
  const now = useNow(60_000);
  const bitcoin = useClient(BitcoinService);
  const queryClient = useQueryClient();
  const list = useExplorerBlocks();
  const [selected, setSelected] = useState<string | null>(() => (embedded ? null : params.get('block')));
  const [allTransactions, setAllTransactions] = useState(false);
  const [query, setQuery] = useState('');
  const [searchError, setSearchError] = useState<string | null>(null);
  const [dialog, setDialog] = useState<Dialog | null>(null);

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
    }
  }, [selected, nodeRead.error, loaded]);

  const open = (hash: string) => {
    if (embedded) {
      router.push(blockPath(hash));
      return;
    }
    setSearchError(null);
    setAllTransactions(false);
    setSelected(hash);
  };

  const find = async (text: string): Promise<boolean> => {
    const q = blockQuery(text);
    if (!q) {
      return false;
    }
    try {
      const found = blockFromNode(await bitcoin.getBlock(q));
      queryClient.setQueryData(explorerKeys.block(found.hash), found);
      open(found.hash);
      return true;
    } catch (err) {
      setSearchError(blockSearchError(text, errorText(err)));
      return false;
    }
  };

  const loadMore = () => {
    if (list.hasNextPage && !list.isFetchingNextPage) {
      void list.fetchNextPage();
    }
  };
  const errors = [searchError, list.error ? `Could not read the blocks: ${errorText(list.error)}` : null].filter(
    (e): e is string => e !== null,
  );
  const openTx = (txid: string, blockHash: string) => setDialog({ kind: 'tx', txid, blockHash });

  const blocks = (
    <ListCard
      title="Blocks"
      error={errors.length === 0 ? null : errors.join('\n')}
      loading={list.isPending ? 'Waiting for the blocks' : null}
      empty="No blocks"
      note={list.isFetchingNextPage ? <Spinner /> : undefined}
    >
      {list.blocks.map((b) => (
        <Menu
          key={b.hash}
          align="right"
          items={[
            { label: 'Show Details', onSelect: () => open(b.hash) },
            { label: 'View Merkle Tree', onSelect: () => setDialog({ kind: 'merkle', block: b }) },
          ]}
          trigger={(toggle) => (
            <div
              onContextMenu={(e) => {
                e.preventDefault();
                toggle();
              }}
            >
              <Row
                icon="layers"
                label={`Block ${b.height}`}
                title={groupThousands(b.height)}
                subtitle={ageText(blockDate(b), new Date(now))}
                trailing={<Amount value={groupThousands(b.txCount)} detail={b.txCount === 1 ? 'transaction' : 'transactions'} />}
                chevron
                onClick={() => open(b.hash)}
              />
            </div>
          )}
        />
      ))}
    </ListCard>
  );

  const dialogs = (
    <>
      {dialog?.kind === 'tx' && <TransactionDialog txid={dialog.txid} blockHash={dialog.blockHash} onClose={() => setDialog(null)} />}
      {dialog?.kind === 'load' && <TransactionDialog onClose={() => setDialog(null)} />}
    </>
  );

  if (dialog?.kind === 'merkle') {
    return <MerkleTree txids={dialog.block.txids} expectedRoot={dialog.block.merkleRoot} onBack={() => setDialog(null)} />;
  }

  if (embedded) {
    return (
      <>
        {blocks}
        {dialogs}
      </>
    );
  }

  const close = () => setSelected(null);
  const panel =
    selected === null ? undefined : !block ? (
      <Panel title="Block" onClose={close}>
        {nodeRead.error || !list.isFetched ? <Empty>{searchError ?? 'No block with this hash.'}</Empty> : <Spinner />}
      </Panel>
    ) : allTransactions ? (
      <BlockTransactions block={block} onBack={() => setAllTransactions(false)} onTx={(txid) => openTx(txid, block.hash)} />
    ) : (
      <BlockPanel
        key={block.hash}
        block={block}
        onClose={close}
        onNext={() => void find(block.nextBlockHash)}
        onSeeAll={() => setAllTransactions(true)}
        onMerkle={() => setDialog({ kind: 'merkle', block })}
        onTx={(txid) => openTx(txid, block.hash)}
      />
    );

  return (
    <ToolPage
      title="Block Explorer"
      search={{ query, onQuery: setQuery, placeholder: 'Enter a block height or hash', onSubmit: () => void find(query) }}
      filter={[{ label: 'Load Transaction', onSelect: () => setDialog({ kind: 'load' }) }]}
      panel={panel}
      phonePage
    >
      {blocks}
      <NearEnd onNearEnd={loadMore} />
      {dialogs}
    </ToolPage>
  );
}

/** The selected block: its header, its first transactions and the way to the next block. */
function BlockPanel({
  block,
  onClose,
  onNext,
  onSeeAll,
  onMerkle,
  onTx,
}: {
  block: Block;
  onClose: () => void;
  onNext: () => void;
  onSeeAll: () => void;
  onMerkle: () => void;
  onTx: (txid: string) => void;
}) {
  const copied = (label: string, value: string, shown?: string) => (
    <ValueRow label={label} value={shown ?? shortId(value)} title={value} onClick={() => void copyText(value)} />
  );
  const time = blockDate(block);
  return (
    <Panel
      title={`Block ${groupThousands(block.height)}`}
      onClose={onClose}
      footer={<Button label="Next Block" secondary onClick={block.nextBlockHash === '' ? null : onNext} />}
    >
      {copied('Hash', block.hash)}
      {copied('Previous Block', block.previousBlockHash)}
      {block.nextBlockHash === '' ? (
        <ValueRow label="Next Block" value={nextBlockHashText(block)} />
      ) : (
        copied('Next Block', block.nextBlockHash)
      )}
      {copied('Merkle Root', block.merkleRoot)}
      {copied('Time', `${block.blockTime?.seconds ?? 0n}`, logTime(time))}
      <ValueRow label="Confirmations" value={groupThousands(block.confirmations)} />
      {copied('Difficulty', `${block.difficulty}`, formatDifficulty(block.difficulty))}
      <ValueRow label="Bits" value={`0x${block.bits}`} />
      <ValueRow label="Nonce" value={groupThousands(block.nonce)} />
      {copied('Version', `${block.version}`, `0x${(block.version >>> 0).toString(16).padStart(8, '0')}`)}
      <GroupTitle>Transactions</GroupTitle>
      {block.txids.length === 0 ? (
        <Empty>{txidTableEmptyText(block.txCount)}</Empty>
      ) : (
        <>
          {block.txids.slice(0, shownTransactions).map((txid) => (
            <TransactionRow key={txid} txid={txid} blockHash={block.hash} onClick={() => onTx(txid)} />
          ))}
          {block.txids.length > shownTransactions && (
            <div className="flex justify-end">
              <Link label="See All ›" onClick={onSeeAll} />
            </div>
          )}
        </>
      )}
      <GroupTitle>Other Actions</GroupTitle>
      <Row icon="split" title="View Merkle Tree" onClick={onMerkle} />
    </Panel>
  );
}

const count = (n: number, unit: string) => `${n} ${unit}${n === 1 ? '' : 's'}`;

/** A transaction of a block, with its counts and its value once the node gives them. */
function TransactionRow({ txid, blockHash, onClick }: { txid: string; blockHash: string; onClick: () => void }) {
  const wallet = useClient(WalletManagerService);
  const decoded = useQuery({
    queryKey: explorerKeys.transaction(txid),
    queryFn: () => wallet.decodeTransaction({ input: txid, blockHash }),
    staleTime: Number.POSITIVE_INFINITY,
    retry: false,
  });
  const tx = decoded.data;
  const total = tx?.outputs.reduce((sum, o) => sum + o.valueSats, 0n) ?? 0n;
  return (
    <Row
      icon="arrowRightLeft"
      title={shortId(txid)}
      subtitle={tx ? `${count(tx.inputs.length, 'input')} · ${count(tx.outputs.length, 'output')}` : decoded.error ? 'Not read' : ' '}
      trailing={tx ? <CoinAmount sats={total} /> : undefined}
      chevron={tx !== undefined}
      onClick={onClick}
    />
  );
}

const sortLabels = [
  { byId: false, label: 'Position' },
  { byId: true, label: 'TXID' },
];

/** Every transaction of block, in the order of the block or of the ids. */
function BlockTransactions({ block, onBack, onTx }: { block: Block; onBack: () => void; onTx: (txid: string) => void }) {
  const [byId, setById] = useState(false);
  const [ascending, setAscending] = useState(true);
  const order = blockTransactionOrder(block.txids, byId, ascending);
  return (
    <Panel
      title="Transactions"
      onClose={null}
      onBack={onBack}
      menu={sortLabels.map((s) => ({
        label: s.byId === byId ? `Sort by ${s.label} ${ascending ? '↑' : '↓'}` : `Sort by ${s.label}`,
        checked: s.byId === byId,
        onSelect: () => {
          setAscending(s.byId !== byId || !ascending);
          setById(s.byId);
        },
      }))}
    >
      {order.map((i) => (
        <Row
          key={block.txids[i]}
          icon="arrowRightLeft"
          title={shortId(block.txids[i], 8)}
          subtitle={`${i}`}
          onClick={() => onTx(block.txids[i])}
        />
      ))}
    </Panel>
  );
}
