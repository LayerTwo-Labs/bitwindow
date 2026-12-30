'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { ListCard, type MenuItem, type Pill, ToolPage } from '@/components/modern/page';
import { Amount, Card, Row } from '@/components/modern/parts';
import { MessageCard, plural } from '@/components/modern/trade';
import { CoinAmount } from '@/components/modern/unit';
import { marketScale } from '@/components/truthcoin-parts';
import { Menu } from '@/components/ui';
import { useAppRouter } from '@/lib/app-router';
import { truthcoinFeatureInMode } from '@/lib/mode';
import { useNow } from '@/lib/network-queries';
import {
  availableTags,
  dayChangePoints,
  filterMarkets,
  formatChance,
  formatChange,
  formatCount,
  formatScaleValue,
  leadOutcome,
  type Market,
  type MarketFilter,
  type MarketSort,
  type MarketSummary,
  marketMenuItems,
  marketStates,
  readSealedBallots,
  reputationText,
  scaleValue,
  sortedOutcomes,
  stateNames,
  truthcoinPath,
} from '@/lib/truthcoin';
import {
  truthcoinKey,
  useChannelList,
  useMarketDetails,
  useMarkets,
  usePeriod,
  usePositions,
  usePriceHistories,
  useSlotStatus,
  useVotecoinHolders,
  useWalletAddresses,
} from '@/lib/truthcoin-queries';
import { useMoney } from '@/lib/unit';

/** The page reads the chain price series of this many markets. */
const maxCharts = 24;

const sortLabels: { value: MarketSort; label: string }[] = [
  { value: 'volume', label: 'Top Volume' },
  { value: 'created', label: 'Newest' },
  { value: 'title', label: 'A to Z' },
];

/** The Markets page: the open markets, the closed ones, and the other pages of the chain. */
export function MarketExplorer() {
  const router = useAppRouter();
  const queryClient = useQueryClient();
  const { coin } = useMoney();
  const markets = useMarkets();
  const all = markets.data ?? [];
  const { details, error: priceError, loading: pricesLoading } = useMarketDetails(all.map((m) => m.marketId));
  const [filter, setFilter] = useState<MarketFilter>({ state: null, tag: null, search: '' });
  const [sort, setSort] = useState<MarketSort>('volume');
  const shown = filterMarkets(all, details, filter, sort, sort === 'title');
  const charted = shown.filter((m) => m.state === 'trading').slice(0, maxCharts);
  const histories = usePriceHistories(charted.map((m) => m.marketId));
  const now = useNow(60_000);
  const failed = histories.filter((h) => h.error);
  const historyError =
    failed.length > 0
      ? `Failed to load the price history of ${plural(failed.length, 'market')}: ${errorText(failed[0].error)}`
      : null;
  const dayChange = (m: MarketSummary): number | null => {
    const i = charted.findIndex((c) => c.marketId === m.marketId);
    const lead = leadOutcome(sortedOutcomes(details.get(m.marketId)));
    const series = i >= 0 && lead ? histories[i]?.data?.series.get(lead.index) : undefined;
    return series ? dayChangePoints(series, now) : null;
  };
  const tags = availableTags(details.values());
  const hasFilter = filter.state !== null || filter.tag !== null || filter.search !== '';
  const traded = all.reduce((sum, m) => sum + m.volumeSats, 0);
  const open = (id: string, outcome?: number) => router.push(truthcoinPath('markets', { id, outcome }));
  const refresh = () => void queryClient.invalidateQueries({ queryKey: truthcoinKey() });
  const create = () => router.push(truthcoinPath('create'));
  const countOf = (state: string) => all.filter((m) => m.state === state).length;

  const menu: MenuItem[] = [
    { label: 'Refresh', onSelect: refresh },
    { label: `All ${all.length}`, checked: filter.state === null, onSelect: () => setFilter({ ...filter, state: null }) },
    ...marketStates
      .filter((state) => countOf(state) > 0)
      .map((state) => ({
        label: `${stateNames[state]} ${countOf(state)}`,
        checked: filter.state === state,
        onSelect: () => setFilter({ ...filter, state }),
      })),
    ...tags.map((tag) => ({
      label: tag,
      checked: filter.tag === tag,
      onSelect: () => setFilter({ ...filter, tag: filter.tag === tag ? null : tag }),
    })),
    ...sortLabels.map((s) => ({ label: s.label, checked: sort === s.value, onSelect: () => setSort(s.value) })),
  ];
  const pills: Pill[] = [
    ...(filter.state ? [{ label: stateNames[filter.state], onClear: () => setFilter({ ...filter, state: null }) }] : []),
    ...(filter.tag ? [{ label: filter.tag, onClear: () => setFilter({ ...filter, tag: null }) }] : []),
  ];

  const row = (m: MarketSummary) => <MarketRow key={m.marketId} market={m} detail={details.get(m.marketId)} dayChange={dayChange(m)} onOpen={open} />;
  const listError = [priceError ? errorText(priceError) : null, historyError].filter(Boolean).join('\n') || null;
  const openMarkets = shown.filter((m) => m.state === 'trading');
  const closedMarkets = shown.filter((m) => m.state !== 'trading');
  let lists: React.ReactNode;
  if (markets.error) {
    lists = <MessageCard text={`Failed to load markets: ${errorText(markets.error)}`} error action="Try Again" onAction={refresh} />;
  } else if (shown.length === 0 && !markets.isPending) {
    lists = hasFilter ? (
      <MessageCard text="No market matches the filter" action="Clear Filters" onAction={() => setFilter({ state: null, tag: null, search: '' })} />
    ) : (
      <MessageCard
        text="No market yet"
        action={truthcoinFeatureInMode('createMarket') ? 'Create the First Market' : undefined}
        onAction={create}
      />
    );
  } else {
    lists = (
      <>
        {(openMarkets.length > 0 || shown.length === 0) && (
          <ListCard
            title="Open Markets"
            trailing={
              shown.length === 0 ? undefined : (
                <span className="text-[14px] text-ink-2">{pricesLoading ? 'Prices load' : `Traded ${coin(traded)}`}</span>
              )
            }
            error={listError}
            loading={shown.length === 0 ? 'Markets load' : null}
            empty=""
          >
            {openMarkets.map(row)}
          </ListCard>
        )}
        {closedMarkets.length > 0 && (
          <ListCard title="Closed Markets" error={openMarkets.length > 0 ? null : listError} empty="">
            {closedMarkets.map(row)}
          </ListCard>
        )}
      </>
    );
  }

  return (
    <ToolPage
      title="Markets"
      onBack={() => router.push(truthcoinPath('more'))}
      search={{ query: filter.search, onQuery: (search) => setFilter({ ...filter, search }), placeholder: 'Search markets' }}
      filter={menu}
      pills={pills}
    >
      {lists}
      <OtherActions onCreate={create} />
    </ToolPage>
  );
}

function MarketRow({
  market,
  detail,
  dayChange,
  onOpen,
}: {
  market: MarketSummary;
  detail: Market | undefined;
  dayChange: number | null;
  onOpen: (id: string, outcome?: number) => void;
}) {
  const { coin } = useMoney();
  const live = market.state === 'trading';
  return (
    <Menu
      align="right"
      items={marketMenuItems(market, detail, (outcome) => onOpen(market.marketId, outcome))}
      trigger={(toggle) => (
        <div
          onContextMenu={(e) => {
            e.preventDefault();
            toggle();
          }}
        >
          <Row
            icon="scale"
            title={market.title}
            subtitle={[
              ...(live ? [] : [stateNames[market.state]]),
              `Volume ${coin(market.volumeSats)}`,
              ...(dayChange !== null && Math.abs(dayChange) >= 1 ? [`${formatChange(dayChange)} today`] : []),
              `${market.outcomeCount} outcomes`,
              ...(detail?.tags.slice(0, 2) ?? []),
            ].join(' · ')}
            trailing={<MarketLead detail={detail} />}
            chevron
            onClick={() => onOpen(market.marketId)}
          />
        </div>
      )}
    />
  );
}

/** The chance of the lead outcome of a market, or the expected value of a scaled market. */
export function MarketLead({ detail }: { detail: Market | undefined }) {
  const lead = leadOutcome(sortedOutcomes(detail));
  if (!lead) {
    return null;
  }
  const scale = marketScale(detail);
  const expected = scale ? scaleValue(scale, lead.price) : null;
  return expected !== null ? (
    <Amount value={formatScaleValue(expected)} detail="expected" />
  ) : (
    <Amount value={formatChance(lead.price)} detail={lead.label} />
  );
}

/** The rows to Create Market, Portfolio or Votecoin, Voting and Channels, with what waits in each. */
export function OtherActions({ onCreate, votecoin = false }: { onCreate: () => void; votecoin?: boolean }) {
  const router = useAppRouter();
  const addresses = useWalletAddresses();
  const positions = usePositions(addresses.data);
  const channels = useChannelList();
  const slot = useSlotStatus();
  const period = usePeriod(slot.data?.currentPeriod);
  const [sealed] = useState(readSealedBallots);
  const holders = useVotecoinHolders();
  const ownVotecoin = (holders.data ?? []).reduce((sum, h) => sum + h.votecoin, 0);

  const held = positions.data?.positions ?? [];
  const positionsText = addresses.error
    ? `Failed to read the wallet addresses: ${errorText(addresses.error)}`
    : positions.error
      ? `Failed to load the positions: ${errorText(positions.error)}`
      : !positions.data
        ? 'Positions load'
        : held.length === 0
          ? 'You hold no share yet'
          : plural(held.length, 'open position');

  const p = period.data ?? null;
  const sealedNow = p !== null && [...sealed].some((ballot) => ballot.startsWith(`${p.periodId}:`));
  const waiting = p && p.status.toLowerCase() === 'active' && !sealedNow ? p.decisions.length : 0;
  const votingError = slot.error ?? period.error;
  const votingText = votingError
    ? errorText(votingError)
    : waiting === 0
      ? 'No decision waits for your answer'
      : `${plural(waiting, 'decision')} wait${waiting === 1 ? 's' : ''} for your answer`;

  const list = channels.data;
  const openCount = (list ?? []).filter((c) => c.status === 'open').length;
  const closing = (list ?? []).filter((c) => c.status === 'closing').length;
  const channelsText = channels.error
    ? `Failed to load the channels: ${errorText(channels.error)}`
    : !list
      ? 'Channels load'
      : list.length === 0
        ? 'No channel yet'
        : [`${openCount} open`, ...(closing > 0 ? [`${closing} closing`] : [])].join(' · ');

  return (
    <Card title="Other Actions">
      {truthcoinFeatureInMode('createMarket') && (
        <Row icon="plus" title="Create Market" subtitle="Ask a question that voters can settle" onClick={onCreate} />
      )}
      {!votecoin && (
        <Row
          icon="coins"
          title="Portfolio"
          subtitle={positionsText}
          trailing={held.length > 0 ? <CoinAmount sats={positions.data?.totalValue ?? 0} /> : undefined}
          chevron
          onClick={() => router.push(truthcoinPath('portfolio'))}
        />
      )}
      <Row
        icon="badgeCheck"
        accent={waiting > 0}
        title="Voting"
        subtitle={votingText}
        onClick={() => router.push(truthcoinPath('voting'))}
      />
      {votecoin && (
        <Row
          icon="scale"
          title="Votecoin"
          subtitle={holders.error ? `Failed to read the Votecoin addresses: ${errorText(holders.error)}` : `Reputation · ${reputationText(ownVotecoin)}`}
          trailing={holders.data ? <Amount value={formatCount(ownVotecoin)} detail="Votecoin" /> : undefined}
          chevron
          onClick={() => router.push(truthcoinPath('voting'))}
        />
      )}
      {truthcoinFeatureInMode('channels') && (
        <Row icon="arrowRightLeft" title="Channels" subtitle={channelsText} onClick={() => router.push(truthcoinPath('channels'))} />
      )}
    </Card>
  );
}
