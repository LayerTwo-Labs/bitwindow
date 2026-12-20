'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { RestartIcon, SearchIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Select } from '@/components/settings-ui';
import { Sparkline } from '@/components/truthcoin-chart';
import { ListMessage, MarketAvatar, negative, positive, Segments, StatusPill } from '@/components/truthcoin-parts';
import { Button, Card, cx, DetailGroup, DetailLine, IconButton, InlineError, SidePanel, StatusCell, StatusDot, TextInput } from '@/components/ui';
import { formatCoin } from '@/lib/format';
import { useNow } from '@/lib/network-queries';
import { usePhone } from '@/lib/phone';
import {
  availableTags,
  dayChangePoints,
  filterMarkets,
  formatChance,
  formatChange,
  formatScaleValue,
  formatVolume,
  leadOutcome,
  type Market,
  type MarketFilter,
  type MarketSort,
  type MarketState,
  type MarketSummary,
  marketStates,
  moreOutcomesText,
  type Outcome,
  type PricePoint,
  priceLines,
  priceSteps,
  scaleValue,
  sortedOutcomes,
  stateNames,
  stateTone,
  tradingFeePercent,
  truthcoinPath,
  yesOutcome,
} from '@/lib/truthcoin';
import { truthcoinKey, useMarketDetails, useMarkets, usePriceHistories } from '@/lib/truthcoin-queries';

/** The page reads the chain price series of this many markets. */
const maxCardCharts = 24;

const sortItems: { value: MarketSort; label: string }[] = [
  { value: 'volume', label: 'Top volume' },
  { value: 'created', label: 'Newest' },
  { value: 'title', label: 'A to Z' },
];

/** The market list: search, filters, cards or a list, and the price of each market. */
export function MarketExplorer() {
  const router = useRouter();
  const queryClient = useQueryClient();
  const phone = usePhone();
  const markets = useMarkets();
  const all = markets.data ?? [];
  const { details, error: priceError, loading: pricesLoading } = useMarketDetails(all.map((m) => m.marketId));
  const [filter, setFilter] = useState<MarketFilter>({ state: null, tag: null, search: '' });
  const [sort, setSort] = useState<{ by: MarketSort; ascending: boolean }>({ by: 'volume', ascending: false });
  const [view, setView] = useState<'cards' | 'list'>('cards');
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const shown = filterMarkets(all, details, filter, sort.by, sort.ascending);
  const charted = shown.filter((m) => m.state === 'trading').slice(0, maxCardCharts);
  const histories = usePriceHistories(charted.map((m) => m.marketId));
  const failed = histories.filter((h) => h.error);
  const historyError =
    failed.length > 0
      ? `Failed to load the price history of ${failed.length} market${failed.length === 1 ? '' : 's'}: ${errorText(failed[0].error)}`
      : null;
  const now = useNow(60_000);
  const seriesOf = (m: MarketSummary): PricePoint[] => {
    const i = charted.findIndex((c) => c.marketId === m.marketId);
    const lead = leadOutcome(sortedOutcomes(details.get(m.marketId)));
    const series = i >= 0 && lead ? histories[i]?.data?.series.get(lead.index) : undefined;
    return series ?? [];
  };
  const tags = availableTags(details.values());
  const hasFilter = filter.state !== null || filter.tag !== null || filter.search !== '';
  const live = all.filter((m) => m.state === 'trading').length;
  const traded = all.reduce((sum, m) => sum + m.volumeSats, 0);
  const open = (id: string, outcome?: number) => router.push(truthcoinPath('markets', { id, outcome }));
  const refresh = () => void queryClient.invalidateQueries({ queryKey: truthcoinKey() });
  const create = () => router.push(truthcoinPath('create'));
  const clear = () => setFilter({ state: null, tag: null, search: '' });
  const onSort = (by: MarketSort) => setSort({ by, ascending: by === 'title' });
  const listView = view === 'list' && !phone;
  const selected = listView ? (shown.find((m) => m.marketId === selectedId) ?? null) : null;

  const search = (
    <TextInput
      aria-label="Search markets"
      placeholder="Search markets"
      value={filter.search}
      onChange={(e) => setFilter({ ...filter, search: e.target.value })}
      leading={<SearchIcon size={14} className="ml-3 shrink-0 text-ink-2" />}
      className="h-9 min-w-0 flex-1 sm:w-[240px] sm:flex-none"
    />
  );
  const sortSelect = <Select label="Sort" value={sort.by} options={sortItems} onChange={onSort} />;

  let body: React.ReactNode;
  if (markets.isPending) {
    body = <ListMessage message="Markets load" />;
  } else if (markets.error) {
    body = <ListMessage message={`Failed to load markets: ${errorText(markets.error)}`} action="Try again" onAction={refresh} />;
  } else if (shown.length === 0) {
    body = hasFilter ? (
      <ListMessage message="No market matches the filter" action="Clear filters" onAction={clear} />
    ) : (
      <ListMessage message="No market yet" action="Create market" onAction={create} />
    );
  } else if (listView) {
    body = (
      <div className="flex min-h-[320px] flex-1 flex-col gap-3 md:flex-row">
        <Card className="flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden">
          <MarketTable markets={shown} details={details} selected={selectedId} onSelect={setSelectedId} onOpen={open} />
        </Card>
        {selected && (
          <MarketSidePanel market={selected} detail={details.get(selected.marketId)} onClose={() => setSelectedId(null)} onOpen={open} />
        )}
      </div>
    );
  } else {
    body = (
      <div className="grid grid-cols-[repeat(auto-fill,minmax(min(300px,100%),1fr))] gap-3">
        {shown.map((m) => {
          const series = seriesOf(m);
          return (
            <MarketCard
              key={m.marketId}
              market={m}
              detail={details.get(m.marketId)}
              history={priceSteps(series, '1W', now)}
              dayChange={dayChangePoints(series, now)}
              onOpen={open}
            />
          );
        })}
      </div>
    );
  }

  const subtitle = [pricesLoading ? 'Prices load' : 'Trade on what happens next', priceError ? errorText(priceError) : null]
    .filter(Boolean)
    .join(' · ');

  return (
    <>
      {phone ? (
        <div className="flex shrink-0 flex-col gap-3">
          <div className="flex items-start gap-3">
            <div className="flex min-w-0 flex-1 flex-col gap-1">
              <h1 className="text-[22px] leading-7 font-semibold">Prediction markets</h1>
              <p className="text-[12px] text-ink-2">{`${all.length} markets · ${live} live · ${formatCoin(traded)} traded`}</p>
            </div>
            <Button variant="secondary" onClick={create}>
              Create market
            </Button>
          </div>
          <div className="flex gap-2">
            {search}
            {sortSelect}
            <IconButton label="Refresh" className="h-9 w-9" onClick={refresh}>
              <RestartIcon size={16} />
            </IconButton>
          </div>
          <PhoneFilter filter={filter} tags={tags} onChange={setFilter} />
        </div>
      ) : (
        <>
          <Card className="flex shrink-0 flex-wrap items-center gap-x-8 gap-y-3 px-4 py-3">
            <div className="flex min-w-0 flex-col">
              <h1 className="text-[16px] font-semibold">Prediction markets</h1>
              <p className="text-[12px] text-ink-2">{subtitle}</p>
            </div>
            <div className="hidden gap-8 lg:flex">
              <HeadNumber label="Markets" value={`${all.length}`} />
              <HeadNumber label="Live" value={`${live}`} />
              <HeadNumber label="Traded" value={formatVolume(traded)} />
            </div>
            <div className="ml-auto flex gap-2">
              {search}
              <Button variant="secondary" onClick={create}>
                Create market
              </Button>
            </div>
          </Card>
          <div className="flex shrink-0 flex-wrap items-center gap-x-3 gap-y-2">
            <Segments<MarketState | 'all'>
              label="Market state"
              value={filter.state ?? 'all'}
              onChange={(state) => setFilter({ ...filter, state: state === 'all' ? null : state })}
              items={[
                { value: 'all', label: `All ${all.length}` },
                ...marketStates
                  .map((state) => ({ state, count: all.filter((m) => m.state === state).length }))
                  .filter((s) => s.count > 0)
                  .map((s) => ({ value: s.state, label: `${stateNames[s.state]} ${s.count}` })),
              ]}
            />
            <div className="flex min-w-0 flex-1 gap-2 overflow-x-auto [scrollbar-width:none]">
              {tags.map((tag) => (
                <TopicChip
                  key={tag}
                  label={tag}
                  selected={filter.tag === tag}
                  onClick={() => setFilter({ ...filter, tag: filter.tag === tag ? null : tag })}
                />
              ))}
            </div>
            {sortSelect}
            <Segments
              label="View"
              value={view}
              onChange={setView}
              items={[
                { value: 'cards', label: 'Cards' },
                { value: 'list', label: 'List' },
              ]}
            />
            <IconButton label="Refresh" className="h-9 w-9" onClick={refresh}>
              <RestartIcon size={16} />
            </IconButton>
          </div>
        </>
      )}
      {phone && priceError && <InlineError>{errorText(priceError)}</InlineError>}
      {historyError && <InlineError>{historyError}</InlineError>}
      {body}
    </>
  );
}

function HeadNumber({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex flex-col gap-0.5 whitespace-nowrap">
      <div className="text-[12px] font-medium text-ink-2">{label}</div>
      <div className="text-[14px] font-semibold">{value}</div>
    </div>
  );
}

/** A topic of the filter bar. The picked topic is filled. */
function TopicChip({ label, selected, onClick }: { label: string; selected: boolean; onClick: () => void }) {
  return (
    <button
      type="button"
      aria-pressed={selected}
      onClick={onClick}
      className={cx(
        'h-[30px] shrink-0 rounded-control border px-3 text-[13px] whitespace-nowrap',
        selected ? 'border-ink bg-ink text-surface' : 'border-line bg-sunken text-ink-2 hover:text-ink',
      )}
    >
      {label}
    </button>
  );
}

/** One filter on a phone: All, each tag, and each market state. */
function PhoneFilter({ filter, tags, onChange }: { filter: MarketFilter; tags: string[]; onChange: (f: MarketFilter) => void }) {
  const value = filter.tag !== null ? `tag:${filter.tag}` : filter.state !== null ? `state:${filter.state}` : 'all';
  return (
    <select
      aria-label="Filter"
      value={value}
      onChange={(e) => {
        const [kind, rest] = [e.target.value.slice(0, e.target.value.indexOf(':')), e.target.value.slice(e.target.value.indexOf(':') + 1)];
        onChange({
          search: filter.search,
          tag: kind === 'tag' ? rest : null,
          state: kind === 'state' ? (rest as MarketState) : null,
        });
      }}
      className="h-9 w-full rounded-control border border-line bg-surface px-2 text-[16px] text-ink"
    >
      <option value="all">All</option>
      {tags.map((tag) => (
        <option key={tag} value={`tag:${tag}`}>
          {tag}
        </option>
      ))}
      {marketStates.map((state) => (
        <option key={state} value={`state:${state}`}>
          {stateNames[state]}
        </option>
      ))}
    </select>
  );
}

function marketMenu(market: MarketSummary, detail: Market | undefined, open: (id: string, outcome?: number) => void) {
  const outcomes = sortedOutcomes(detail);
  const yes = yesOutcome(outcomes);
  return [
    ...(market.state === 'trading' && yes
      ? [yes, ...outcomes.filter((o) => o !== yes)].map((o) => ({ label: `Buy ${o.label}`, onSelect: () => open(market.marketId, o.index) }))
      : []),
    { label: 'Trade', onSelect: () => open(market.marketId) },
  ];
}

function MarketTable({
  markets,
  details,
  selected,
  onSelect,
  onOpen,
}: {
  markets: MarketSummary[];
  details: Map<string, Market>;
  selected: string | null;
  onSelect: (id: string) => void;
  onOpen: (id: string, outcome?: number) => void;
}) {
  const columns: Column<MarketSummary>[] = [
    {
      key: 'market',
      label: 'Market',
      width: 'minmax(240px,2fr)',
      cell: (m) => (
        <TwoLines value={m.title} secondary={[`${m.outcomeCount} outcomes`, ...(details.get(m.marketId)?.tags.slice(0, 2) ?? [])].join(' · ')} />
      ),
    },
    {
      key: 'prices',
      label: 'Prices',
      width: 'minmax(200px,1.5fr)',
      cell: (m) => {
        const [first, second] = priceLines(sortedOutcomes(details.get(m.marketId)));
        return <TwoLines value={first} secondary={second} />;
      },
    },
    { key: 'volume', label: 'Volume', width: '120px', right: true, cell: (m) => formatVolume(m.volumeSats) },
    {
      key: 'status',
      label: 'Status',
      width: '110px',
      cell: (m) => <StatusCell tone={stateTone(m.state)} label={stateNames[m.state]} />,
    },
  ];
  return (
    <DataTable
      label="Markets"
      columns={columns}
      rows={markets}
      rowId={(m) => m.marketId}
      empty="No market"
      selected={selected}
      onSelect={(m) => onSelect(m.marketId)}
      menu={(m) => marketMenu(m, details.get(m.marketId), onOpen)}
    />
  );
}

function TwoLines({ value, secondary }: { value: string; secondary: string }) {
  return (
    <div className="flex min-w-0 flex-col">
      <span className="truncate">{value}</span>
      {secondary && <span className="truncate text-[12px] text-ink-2">{secondary}</span>}
    </div>
  );
}

/** The panel of the selected market: its leading price, one trade button and its numbers. */
function MarketSidePanel({
  market,
  detail,
  onClose,
  onOpen,
}: {
  market: MarketSummary;
  detail: Market | undefined;
  onClose: () => void;
  onOpen: (id: string, outcome?: number) => void;
}) {
  const outcomes = sortedOutcomes(detail);
  const lead = leadOutcome(outcomes);
  const live = market.state === 'trading';
  return (
    <SidePanel title="Market" onClose={onClose}>
      <h3 className="text-[15px] font-semibold">{market.title}</h3>
      {lead && (
        <div className="flex flex-col">
          <span className="text-[24px] font-semibold">{formatChance(lead.price)}</span>
          <span className="text-[15px] text-ink-2">{lead.label}</span>
        </div>
      )}
      <StatusPill label={stateNames[market.state]} tone={stateTone(market.state) === 'success' ? 'success' : stateTone(market.state) === 'error' ? 'error' : 'neutral'} />
      <Button onClick={() => (live && lead ? onOpen(market.marketId, lead.index) : onOpen(market.marketId))}>
        {live && lead ? `Buy ${lead.label} ${formatChance(lead.price)}` : 'Trade'}
      </Button>
      {outcomes.length > 0 && (
        <DetailGroup title="Outcome prices">
          {outcomes.map((o) => (
            <DetailLine key={o.index} label={o.label} value={formatChance(o.price)} />
          ))}
        </DetailGroup>
      )}
      <DetailGroup title="Market">
        <DetailLine label="Outcomes" value={`${market.outcomeCount}`} />
        {detail && <DetailLine label="Trading fee" value={tradingFeePercent(detail.tradingFee)} />}
        <DetailLine label="Volume" value={formatCoin(market.volumeSats)} />
      </DetailGroup>
    </SidePanel>
  );
}

/** A market in the grid, with the outcome prices the node reports. */
export function MarketCard({
  market,
  detail,
  history,
  dayChange,
  onOpen,
}: {
  market: MarketSummary;
  detail: Market | undefined;
  history: PricePoint[];
  dayChange: number | null;
  onOpen: (id: string, outcome?: number) => void;
}) {
  const outcomes = sortedOutcomes(detail);
  const binary = market.outcomeCount === 2;
  const live = market.state === 'trading';
  const dimensions = detail?.dimensions ?? [];
  const scale = dimensions.length === 1 && dimensions[0].kind === 'scaled' ? dimensions[0] : null;
  const yes = yesOutcome(outcomes);
  const no = yes ? (outcomes.find((o) => o !== yes) ?? null) : null;
  const headYes = binary && live ? yes : null;
  const expected = headYes && scale ? scaleValue(scale, headYes.price) : null;
  const rising = (dayChange ?? 0) >= 0;
  const trend = rising ? positive : negative;
  return (
    <div
      role="link"
      tabIndex={0}
      aria-label={market.title}
      onClick={() => onOpen(market.marketId)}
      onKeyDown={(e) => e.key === 'Enter' && e.target === e.currentTarget && onOpen(market.marketId)}
      className="flex h-[236px] cursor-pointer flex-col gap-3 rounded-card border border-line bg-surface p-4 outline-none hover:bg-canvas focus-visible:bg-canvas"
    >
      <div className="flex items-start gap-3">
        <MarketAvatar title={market.title} />
        <h3 className="line-clamp-2 min-w-0 flex-1 text-[14px] leading-[18px] font-semibold">{market.title}</h3>
        {expected !== null ? (
          <div className="flex shrink-0 flex-col items-end">
            <span className="text-[20px] leading-6 font-semibold">{formatScaleValue(expected)}</span>
            <span className="text-[12px] text-ink-2">expected</span>
          </div>
        ) : (
          headYes && (
            <div className="flex shrink-0 flex-col items-end">
              <span className={cx('text-[20px] leading-6 font-semibold', headYes.price >= 0.5 && 'text-positive')}>
                {formatChance(headYes.price)}
              </span>
              <span className="text-[12px] text-ink-2">chance</span>
            </div>
          )
        )}
      </div>
      <div className="flex min-h-0 flex-1 flex-col justify-end gap-2">
        {!live ? (
          outcomes.length === 0 ? (
            <PricePlaceholder />
          ) : (
            outcomes.slice(0, 3).map((o) => <PriceRow key={o.index} outcome={o} />)
          )
        ) : binary ? (
          <>
            <div className="flex min-h-0 flex-1 items-center gap-4">
              <span className="shrink-0 text-[12px]" style={dayChange !== null && Math.abs(dayChange) >= 1 ? { color: trend } : undefined}>
                {dayChange !== null && Math.abs(dayChange) >= 1 ? (
                  `${formatChange(dayChange)} today`
                ) : (
                  <span className="text-ink-2">{history.length < 2 ? '' : 'No move today'}</span>
                )}
              </span>
              <div className="h-full min-w-0 flex-1 py-1.5">
                <Sparkline points={history} color={trend} />
              </div>
            </div>
            {yes && no ? (
              <div className="flex gap-2">
                <TradeButton label={scale ? 'Buy Higher' : `Buy ${yes.label}`} price={scale ? null : formatChance(yes.price)} color={positive} onClick={() => onOpen(market.marketId, yes.index)} />
                <TradeButton label={scale ? 'Buy Lower' : `Buy ${no.label}`} price={scale ? null : formatChance(no.price)} color={negative} onClick={() => onOpen(market.marketId, no.index)} />
              </div>
            ) : (
              <div className="flex gap-2">
                <PricePlaceholder />
                <PricePlaceholder />
              </div>
            )}
          </>
        ) : (
          <OutcomeList outcomes={outcomes} onTrade={() => onOpen(market.marketId)} />
        )}
      </div>
      <div className="flex items-center gap-1.5 text-[12px] text-ink-2">
        <span className="min-w-0 flex-1 truncate">
          {[`${formatVolume(market.volumeSats)} vol`, ...(market.outcomeCount > 2 ? [`${market.outcomeCount} outcomes`] : []), ...(detail?.tags.slice(0, 1) ?? [])].join(' · ')}
        </span>
        <StatusDot tone={stateTone(market.state)} />
        {stateNames[market.state]}
      </div>
    </div>
  );
}

function TradeButton({ label, price, color, onClick }: { label: string; price: string | null; color: string; onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={(e) => {
        e.stopPropagation();
        onClick();
      }}
      className="flex h-9 min-w-0 flex-1 items-center justify-center gap-1 rounded-control px-3 text-[13px] font-semibold hover:brightness-95"
      style={{ color, background: `color-mix(in srgb, ${color} 12%, transparent)` }}
    >
      <span className="truncate">{label}</span>
      {price && <span>{price}</span>}
    </button>
  );
}

/** An outcome with its chance, on a bar as wide as the chance. */
function PriceRow({ outcome }: { outcome: Outcome }) {
  return (
    <div className="relative overflow-hidden rounded-small">
      <div className="absolute inset-y-0 left-0 bg-sunken" style={{ width: `${Math.min(Math.max(outcome.price, 0), 1) * 100}%` }} />
      <div className="relative flex gap-2 px-2 py-1 text-[13px]">
        <span className="min-w-0 flex-1 truncate">{outcome.label}</span>
        <span>{formatChance(outcome.price)}</span>
      </div>
    </div>
  );
}

function PricePlaceholder() {
  return <div className="flex h-[34px] flex-1 items-center justify-center rounded-control bg-sunken text-[12px] text-ink-2">price loads</div>;
}

function OutcomeList({ outcomes, onTrade }: { outcomes: Outcome[]; onTrade: () => void }) {
  if (outcomes.length === 0) {
    return (
      <>
        <PricePlaceholder />
        <PricePlaceholder />
      </>
    );
  }
  const sorted = [...outcomes].sort((a, b) => b.price - a.price);
  return (
    <>
      <div className="flex flex-col gap-0.5">
        {sorted.slice(0, 3).map((o) => (
          <PriceRow key={o.index} outcome={o} />
        ))}
      </div>
      <div className="flex items-center">
        <span className="min-w-0 flex-1 text-[12px] text-ink-2">{sorted.length > 3 ? moreOutcomesText(sorted.length - 3) : ''}</span>
        <Button
          variant="secondary"
          className="h-8 px-3 text-[13px]"
          onClick={(e) => {
            e.stopPropagation();
            onTrade();
          }}
        >
          Trade
        </Button>
      </div>
    </>
  );
}
