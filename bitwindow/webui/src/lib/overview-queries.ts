'use client';

import { type Client, ConnectError } from '@connectrpc/connect';
import { queryOptions, useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useState } from 'react';
import {
  BitwindowdService,
  type GetFireplaceStatsResponse,
  type ListBlocksResponse,
  type RecentTransaction,
} from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import { averageBlockSeconds } from '@/lib/deposit-maturity';
import { useNetwork } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { useStream } from '@/lib/stream';

export const overviewKeys = {
  news: ['l1', 'news'],
  topics: ['l1', 'topics'],
  comments: ['l1', 'comments'],
  blocks: ['l1', 'blocks'],
  drivechain: ['l1', 'drivechain'],
};

function capitalized(text: string): string {
  return text.charAt(0).toUpperCase() + text.slice(1);
}

function rawError(err: unknown): string {
  return capitalized(ConnectError.from(err).rawMessage);
}

function newsQuery(misc: Client<typeof MiscService>) {
  return queryOptions({ queryKey: overviewKeys.news, queryFn: () => misc.listCoinNews({}) });
}

function topicsQuery(misc: Client<typeof MiscService>) {
  return queryOptions({
    queryKey: overviewKeys.topics,
    queryFn: async () => {
      const [subscribed, chain] = await Promise.all([misc.listTopics({}), misc.listChainTopics({})]);
      return { topics: subscribed.topics, chainTopics: chain.topics };
    },
  });
}

/** The stories, the subscribed topics and each topic on the chain. A new block reads them again. */
export function useNews() {
  const misc = useBitwindowdClient(MiscService);
  const news = useQuery(newsQuery(misc));
  const topics = useQuery(topicsQuery(misc));
  const indexerError = news.data?.indexerError;
  const newsError = news.error ? rawError(news.error) : indexerError ? `Could not list coin news: ${indexerError}` : null;
  const topicReadError = topics.error ? `Could not read the topics. ${rawError(topics.error)}` : null;
  const readError = newsError ? `Could not read the news. ${newsError}` : topicReadError;
  const read = news.data !== undefined && topics.data !== undefined;
  return {
    news: news.data?.coinNews ?? [],
    topics: topics.data?.topics ?? [],
    chainTopics: topics.data?.chainTopics ?? [],
    read,
    loading: !read && readError === null,
    noTopics: topics.data !== undefined && topics.data.topics.length === 0,
    readError,
    topicReadError,
    refetch: async () => {
      await Promise.all([news.refetch(), topics.refetch()]);
    },
  };
}

export function useFireplaceStats() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const [stats, setStats] = useState<GetFireplaceStatsResponse | null>(null);
  const error = useStream(
    (signal) => bitwindowd.watchFireplaceStats({}, { signal }),
    (frame) => {
      if (!frame.heartbeat && frame.stats) {
        setStats(frame.stats);
      }
    },
  );
  return { stats: error ? null : stats, failed: error !== null };
}

/** The read of the comments of the story itemId. */
export function commentsQuery(misc: Client<typeof MiscService>, itemId: string) {
  return queryOptions({ queryKey: [...overviewKeys.comments, itemId], queryFn: () => misc.listComments({ itemId }) });
}

/** Reads the comments of the stories with itemIds ahead, so a story opens with its comments. */
export function usePrefetchComments(itemIds: readonly string[]) {
  const misc = useBitwindowdClient(MiscService);
  const queryClient = useQueryClient();
  const ids = itemIds.filter((id) => id !== '').join(' ');
  useEffect(() => {
    for (const id of ids === '' ? [] : ids.split(' ')) {
      void queryClient.prefetchQuery({ ...commentsQuery(misc, id), staleTime: Number.POSITIVE_INFINITY });
    }
  }, [ids, misc, queryClient]);
}

/** The mean seconds between recent L1 blocks, from the latest blocks. Null while they are not read. */
export function useL1BlockSeconds(): number | null {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const blocks = useQuery({
    queryKey: overviewKeys.blocks,
    queryFn: () => bitwindowd.listBlocks({}),
    select: (res: ListBlocksResponse) =>
      averageBlockSeconds(res.recentBlocks.map((b) => ({ height: b.height, time: Number(b.blockTime?.seconds ?? 0n) }))),
  });
  return blocks.data ?? null;
}

/** The latest blocks and the recent transactions. A changed transaction list reads the news again. */
export function useChainActivity() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const queryClient = useQueryClient();
  const blocks = useQuery({
    queryKey: overviewKeys.blocks,
    queryFn: () => bitwindowd.listBlocks({}),
    select: (res: ListBlocksResponse) => res.recentBlocks,
  });
  const [txs, setTxs] = useState<RecentTransaction[] | null>(null);
  const txError = useStream(
    (signal) => bitwindowd.watchRecentTransactions({}, { signal }),
    (frame) => {
      if (frame.heartbeat) {
        return;
      }
      setTxs(frame.transactions);
      void queryClient.invalidateQueries({ queryKey: overviewKeys.news });
    },
  );
  const blocksError = blocks.error ? `Could not read the latest blocks: ${rawError(blocks.error)}` : null;
  const recentError = txError ? `Could not read the latest transactions: ${txError}` : null;
  return { blocks: blocks.data ?? [], txs: txs ?? [], error: blocksError ?? recentError, blocksError, txError: recentError };
}

const drivechainRefresh = 30_000;

function drivechainActivityQuery(drivechain: Client<typeof DrivechainService>) {
  return queryOptions({
    queryKey: overviewKeys.drivechain,
    queryFn: () => drivechain.listDrivechainActivity({}),
    staleTime: drivechainRefresh,
  });
}

/** Reads the news, the topics and the drivechain events ahead, so Home and the Drivechain page open with them from any page. */
export function usePrefetchHomeReads() {
  const misc = useBitwindowdClient(MiscService);
  const drivechain = useBitwindowdClient(DrivechainService);
  const queryClient = useQueryClient();
  useEffect(() => {
    void queryClient.prefetchQuery(newsQuery(misc));
    void queryClient.prefetchQuery(topicsQuery(misc));
    void queryClient.prefetchQuery(drivechainActivityQuery(drivechain));
  }, [misc, drivechain, queryClient]);
}

/** The drivechain events of the last blocks. A new block and a 30 second timer read them again. */
export function useDrivechainActivity() {
  const drivechain = useBitwindowdClient(DrivechainService);
  const query = useQuery({ ...drivechainActivityQuery(drivechain), refetchInterval: drivechainRefresh });
  const bmmError = query.data?.bmmFeeError;
  const error = query.error ? rawError(query.error) : bmmError ? `Could not read the BMM fees: ${bmmError}` : null;
  return { events: query.data?.events ?? [], loading: query.isPending, error };
}

export const pricePollMs = 10_000;

/** The USD price of the coin of the network, read every 10 seconds. */
export function usePrice() {
  const bitwindowd = useBitwindowdClient(BitwindowdService);
  const network = useNetwork();
  const query = useQuery({
    queryKey: ['coin-price', network.id],
    queryFn: () => bitwindowd.getPrice({}),
    enabled: network.id !== '',
    refetchInterval: pricePollMs,
    retry: false,
  });
  return { price: query.data, error: query.error ? rawError(query.error) : null, symbol: network.ticker.symbol };
}
