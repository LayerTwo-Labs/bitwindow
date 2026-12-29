'use client';

import { useQueries, useQuery } from '@tanstack/react-query';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { keys, useSync } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { binaryTypeOf, sidechainName } from '@/lib/sidechains';
import {
  type AddressPosition,
  type Market,
  marketPositions,
  parseBuyQuote,
  parseHoldings,
  parseMarket,
  parseMarketList,
  parsePeriod,
  parsePriceHistory,
  parseSellQuote,
  parseSlotStatus,
  parseSlots,
  parseVoter,
  parseVoterAddresses,
  parseVotes,
} from '@/lib/truthcoin';
import { parseChannels } from '@/lib/truthcoin-channels';

/** The query key of a Truthcoin read. A new Truthcoin block refreshes every one. */
export const truthcoinKey = (...rest: unknown[]) => [...keys.chain('truthcoin'), ...rest];

export function useTruthcoin() {
  return useClient(TruthcoinService);
}

export function useMarkets() {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('markets'),
    queryFn: async () => parseMarketList((await client.marketList({})).marketsJson),
  });
}

export function useMarket(marketId: string) {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('market', marketId),
    queryFn: async () => parseMarket((await client.marketGet({ marketId })).marketJson),
    enabled: marketId !== '',
  });
}

/** The full data of each market. market_list carries no prices. */
export function useMarketDetails(ids: string[]) {
  const client = useTruthcoin();
  return useQueries({
    queries: ids.map((marketId) => ({
      queryKey: truthcoinKey('market', marketId),
      queryFn: async () => parseMarket((await client.marketGet({ marketId })).marketJson),
    })),
    combine: (results) => {
      const details = new Map<string, Market>();
      for (const r of results) {
        if (r.data) {
          details.set(r.data.marketId, r.data);
        }
      }
      return {
        details,
        error: results.find((r) => r.error)?.error ?? null,
        loading: results.some((r) => r.isPending),
      };
    },
  });
}

export function usePriceHistory(marketId: string, enabled = true) {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('history', marketId),
    queryFn: async () => parsePriceHistory((await client.marketPriceHistory({ marketId })).pointsJson),
    enabled: enabled && marketId !== '',
  });
}

export function usePriceHistories(ids: string[]) {
  const client = useTruthcoin();
  return useQueries({
    queries: ids.map((marketId) => ({
      queryKey: truthcoinKey('history', marketId),
      queryFn: async () => parsePriceHistory((await client.marketPriceHistory({ marketId })).pointsJson),
    })),
  });
}

export function useWalletAddresses() {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('addresses'),
    queryFn: async () => (await client.getWalletAddresses({})).addresses,
  });
}

/** The positions of every wallet address, in one market when marketId is set. Every market reads the same query. */
export function usePositions(addresses: string[] | undefined, marketId?: string) {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('positions', addresses ?? []),
    enabled: addresses !== undefined,
    queryFn: async () => {
      const all = await Promise.all(
        (addresses ?? []).map(async (address) => parseHoldings((await client.marketPositions({ address })).positionsJson)),
      );
      const positions: AddressPosition[] = [];
      let totalValue = 0;
      all.forEach((holdings, i) => {
        for (const position of holdings.positions) {
          positions.push({ address: (addresses ?? [])[i], position });
        }
        totalValue += Math.round(holdings.totalValue);
      });
      return { positions, totalValue };
    },
    select: marketId === undefined ? undefined : (data) => marketPositions(data.positions, marketId),
  });
}

export function useBuyQuote(marketId: string, outcomeIndex: number | null, shares: number) {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('buyQuote', marketId, outcomeIndex, shares),
    enabled: outcomeIndex !== null && shares > 0,
    retry: false,
    queryFn: async () =>
      parseBuyQuote(
        (
          await client.marketBuyPreview({
            marketId,
            outcomeIndex: outcomeIndex ?? 0,
            sharesAmount: BigInt(shares),
          })
        ).resultJson,
        shares,
      ),
  });
}

export function useSellQuote(marketId: string, outcomeIndex: number | null, shares: number, sellerAddress: string) {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('sellQuote', marketId, outcomeIndex, shares, sellerAddress),
    enabled: outcomeIndex !== null && shares > 0 && sellerAddress !== '',
    retry: false,
    queryFn: async () =>
      parseSellQuote(
        (
          await client.marketSellPreview({
            marketId,
            outcomeIndex: outcomeIndex ?? 0,
            sharesAmount: BigInt(shares),
            sellerAddress,
          })
        ).resultJson,
      ),
  });
}

/** The confirmed Truthcoin balance of the wallet, in sats. */
export function useTruthcoinBalance() {
  const orchestrator = useClient(OrchestratorService);
  const type = binaryTypeOf('truthcoin');
  return useQuery({
    queryKey: truthcoinKey('balance'),
    queryFn: () => orchestrator.getSidechainBalance({ sidechain: type ?? undefined }),
    enabled: type !== null,
  });
}

/** The Truthcoin tip height from the sync stream. */
export function useTruthcoinTip(): number | null {
  const sync = useSync().data?.sidechains.find((s) => sidechainName(s.type) === 'truthcoin')?.sync;
  return sync && !sync.error ? Number(sync.blocks) : null;
}

export function useVotecoinHolders() {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('voterAddresses'),
    queryFn: async () => parseVoterAddresses((await client.voterAddresses({})).votersJson),
  });
}

/** The voter of the dashboard: the largest Votecoin holder, else the voter address of the node. */
export function useVoterAddress(largestHolder: string | undefined, holdersLoaded: boolean) {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('voterAddress', largestHolder ?? ''),
    enabled: holdersLoaded,
    queryFn: async () => largestHolder ?? (await client.getVoterAddress({})).address,
  });
}

export function useVoter(address: string | undefined) {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('voter', address ?? ''),
    enabled: !!address,
    queryFn: async () => parseVoter((await client.voteVoter({ address: address ?? '' })).voterJson),
  });
}

export function useSlotStatus() {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('slotStatus'),
    queryFn: async () => parseSlotStatus((await client.slotStatus({})).statusJson),
  });
}

export function usePeriod(periodId: number | undefined) {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('period', periodId ?? -1),
    enabled: periodId !== undefined,
    queryFn: async () => parsePeriod((await client.votePeriod({ periodId })).periodJson),
  });
}

/** Every decision slot the node lists. */
export function useSlots() {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('slots'),
    queryFn: async () => parseSlots((await client.slotList({})).slotsJson),
  });
}

/** The votes of one voter, with the period of each vote. */
export function useVotesOf(voter: string | undefined) {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('votes', voter ?? ''),
    enabled: !!voter,
    queryFn: async () => {
      const votes = parseVotes((await client.voteList({ voter })).votesJson);
      const ids = [...new Set(votes.map((v) => v.periodId))];
      const periods = await Promise.all(ids.map(async (periodId) => parsePeriod((await client.votePeriod({ periodId })).periodJson)));
      return { votes, periods: new Map(ids.map((id, i) => [id, periods[i]])) };
    },
  });
}

/** True when the votes of the voter in the period are on chain. */
export function useRevealed(voter: string | undefined, periodId: number | undefined, enabled: boolean) {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('revealed', voter ?? '', periodId ?? -1),
    enabled: enabled && !!voter && periodId !== undefined,
    queryFn: async () => parseVotes((await client.voteList({ voter, periodId })).votesJson).length > 0,
  });
}

/** The auto reveal switch of the backend. */
export function useAutoReveal() {
  const orchestrator = useClient(OrchestratorService);
  return useQuery({
    queryKey: truthcoinKey('autoReveal'),
    queryFn: async () => (await orchestrator.getBallotAutoReveal({})).enabled,
  });
}

/** The channels of this wallet. */
export function useChannelList() {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('channels'),
    queryFn: async () => parseChannels((await client.channelListMine({})).resultJson),
  });
}
