import type { Tone } from '@/lib/l1';

/** The state of a market, as the node names it. */
export type MarketState = 'trading' | 'cancelled' | 'invalid' | 'ossified';

export const marketStates: MarketState[] = ['trading', 'cancelled', 'invalid', 'ossified'];

export const stateNames: Record<MarketState, string> = {
  trading: 'Live',
  cancelled: 'Cancelled',
  invalid: 'Invalid',
  ossified: 'Resolved',
};

export function parseMarketState(text: unknown): MarketState {
  const lower = String(text ?? '').toLowerCase();
  if (lower === 'cancelled') {
    return 'cancelled';
  }
  if (lower === 'invalid') {
    return 'invalid';
  }
  if (lower === 'ossified' || lower === 'resolved' || lower === 'settled') {
    return 'ossified';
  }
  return 'trading';
}

export function stateTone(state: MarketState): Tone {
  return state === 'trading' ? 'success' : state === 'ossified' ? 'neutral' : 'error';
}

export type Json = Record<string, unknown>;

export const num = (value: unknown, fallback = 0): number => (typeof value === 'number' ? value : fallback);
export const str = (value: unknown): string => (value === null || value === undefined ? '' : String(value));
export const list = (value: unknown): unknown[] => (Array.isArray(value) ? value : []);
export const obj = (value: unknown): Json => (value && typeof value === 'object' && !Array.isArray(value) ? (value as Json) : {});

/** A market of market_list. The list carries no price. */
export type MarketSummary = {
  marketId: string;
  title: string;
  description: string;
  outcomeCount: number;
  state: MarketState;
  volumeSats: number;
  createdAtHeight: number;
};

export function parseMarketList(json: string): MarketSummary[] {
  if (!json) {
    return [];
  }
  return list(JSON.parse(json)).map((raw) => {
    const m = obj(raw);
    return {
      marketId: str(m.market_id),
      title: str(m.title),
      description: str(m.description),
      outcomeCount: num(m.outcome_count, 2),
      state: parseMarketState(m.state ?? 'trading'),
      volumeSats: num(m.volume_sats),
      createdAtHeight: num(m.created_at_height),
    };
  });
}

/** One decision of a market. */
export type Dimension = {
  decisionId: string;
  name: string;
  kind: 'binary' | 'scaled' | 'category';
  /** The answer labels, in coordinate order. */
  options: string[];
  scaleMin: number | null;
  scaleMax: number | null;
};

function scaleBound(value: unknown): string {
  return typeof value === 'number' ? (Number.isInteger(value) ? `${value}` : `${value}`) : '?';
}

export function parseDimension(raw: unknown): Dimension {
  const json = obj(raw);
  const kind = obj(json.kind);
  const scaled = kind.type === 'scaled';
  const lowerLabel = kind.lower_label === undefined || kind.lower_label === null ? null : str(kind.lower_label);
  const upperLabel = kind.upper_label === undefined || kind.upper_label === null ? null : str(kind.upper_label);
  const lower = scaled && (lowerLabel === null || lowerLabel === 'Lower basis') ? 'Lower' : (lowerLabel ?? 'No');
  const upper = scaled && (upperLabel === null || upperLabel === 'Upper basis') ? 'Higher' : (upperLabel ?? 'Yes');
  const base = { decisionId: str(json.decision_id), name: str(json.name), scaleMin: null, scaleMax: null };
  if (kind.type === 'category') {
    return { ...base, kind: 'category', options: list(kind.options).map(str) };
  }
  if (scaled) {
    return {
      ...base,
      kind: 'scaled',
      options: [`${lower} (${scaleBound(kind.min)})`, `${upper} (${scaleBound(kind.max)})`],
      scaleMin: typeof kind.min === 'number' ? kind.min : null,
      scaleMax: typeof kind.max === 'number' ? kind.max : null,
    };
  }
  return { ...base, kind: 'binary', options: [lower, upper] };
}

/** The value on the scale that the price of the upper share stands for. */
export function scaleValue(dimension: Dimension, upperPrice: number): number | null {
  const { scaleMin, scaleMax } = dimension;
  return scaleMin === null || scaleMax === null ? null : scaleMin + upperPrice * (scaleMax - scaleMin);
}

/** A scale value without needless decimals: 42, 3.5. */
export function formatScaleValue(value: number): string {
  return Number.isInteger(value) ? `${value}` : value.toFixed(1);
}

export type Outcome = {
  name: string;
  /** The answer of each decision, such as "Yes · No". */
  label: string;
  price: number;
  volumeSats: number;
  index: number;
  displayIndex: number;
  /** The answer index of each market dimension, in dimension order. */
  coordinates: number[];
};

function lastAnswer(name: string): string {
  const cut = name.lastIndexOf(': ');
  if (cut < 0) {
    return name;
  }
  const tail = name.slice(cut + 2).trim();
  return tail === '' ? name : tail;
}

function combinationLabel(coordinates: number[], dimensions: Dimension[]): string | null {
  if (coordinates.length === 0 || coordinates.length !== dimensions.length) {
    return null;
  }
  const answers: string[] = [];
  for (let i = 0; i < coordinates.length; i++) {
    const answer = dimensions[i].options[coordinates[i]];
    if (answer === undefined) {
      return null;
    }
    answers.push(answer);
  }
  return answers.join(' · ');
}

export function parseOutcome(raw: unknown, dimensions: Dimension[]): Outcome {
  const json = obj(raw);
  const price = num(json.price ?? json.current_price ?? json.probability);
  const coordinates = list(json.coordinates).map((c) => num(c));
  const name = str(json.label ?? json.name);
  const index = num(json.outcome_index ?? json.index);
  return {
    name,
    label: combinationLabel(coordinates, dimensions) ?? lastAnswer(name),
    price,
    volumeSats: num(json.volume_sats),
    index,
    displayIndex: num(json.full_state_index ?? json.display_index ?? json.outcome_index),
    coordinates,
  };
}

export type Market = {
  marketId: string;
  title: string;
  description: string;
  outcomes: Outcome[];
  state: MarketState;
  marketMaker: string;
  beta: number;
  tradingFee: number;
  tags: string[];
  createdAtHeight: number;
  totalVolumeSats: number;
  liquiditySats: number;
  dimensions: Dimension[];
  resolutionSummary: string | null;
};

export function parseMarket(json: string): Market | null {
  if (!json) {
    return null;
  }
  const m = obj(JSON.parse(json));
  const dimensions = list(m.dimensions)
    .filter((d) => d && typeof d === 'object')
    .map(parseDimension);
  return {
    marketId: str(m.market_id),
    title: str(m.title),
    description: str(m.description),
    outcomes: list(m.outcomes).map((o) => parseOutcome(o, dimensions)),
    state: parseMarketState(m.state ?? 'trading'),
    marketMaker: str(m.creator_address ?? m.market_maker),
    beta: num(m.beta, 7),
    tradingFee: num(m.trading_fee_rate ?? m.trading_fee, 0.005),
    tags: list(m.tags).map(str),
    createdAtHeight: num(m.created_at_height),
    totalVolumeSats: num(m.total_volume_sats),
    liquiditySats: num(m.liquidity_base_sats) + Math.round(num(m.liquidity) * 1e8),
    dimensions,
    resolutionSummary: m.resolution ? str(obj(m.resolution).summary) : null,
  };
}

/** "0.50%". */
export function tradingFeePercent(fee: number): string {
  return `${(fee * 100).toFixed(2)}%`;
}

/** Chance of an outcome in percent. One share pays one satoshi, so its LMSR price is also its chance. */
export function formatChance(price: number): string {
  return `${Math.round(price * 100)}%`;
}

/** The move of a chance over the last day, in points: +3 pts. */
export function formatChange(points: number): string {
  return `${points >= 0 ? '+' : '−'}${Math.abs(Math.round(points))} pts`;
}

/** A compact volume: 1.2 BTC, 340k sats. */
export function formatVolume(sats: number, unit = 'BTC'): string {
  if (sats >= 100_000_000) {
    return `${(sats / 100_000_000).toFixed(sats >= 1_000_000_000 ? 1 : 2)} ${unit}`;
  }
  if (sats >= 1_000_000) {
    return `${(sats / 1_000_000).toFixed(1)}M sats`;
  }
  if (sats >= 1000) {
    return `${(sats / 1000).toFixed(sats >= 100_000 ? 0 : 1)}k sats`;
  }
  return `${sats} sats`;
}

/** A whole number with thousands separators: 19,446. */
export function formatCount(value: number): string {
  return Math.trunc(value).toLocaleString('en-US');
}

/** Two letters that stand for the market, taken from the title. */
export function marketInitials(title: string): string {
  const words = title.trim().split(/\s+/).filter(Boolean);
  if (words.length === 0) {
    return '?';
  }
  return words
    .slice(0, 2)
    .map((w) => w[0].toUpperCase())
    .join('');
}

/** The line under the top outcomes that names how many the card leaves out. */
export function moreOutcomesText(count: number): string {
  return count === 1 ? '+ 1 more outcome' : `+ ${count} more outcomes`;
}

/** The outcomes in display order. */
export function sortedOutcomes(market: Market | null | undefined): Outcome[] {
  return [...(market?.outcomes ?? [])].sort((a, b) => a.displayIndex - b.displayIndex);
}

/** The Yes outcome of a two-outcome market, else the last. Null for any other market. */
export function yesOutcome(outcomes: Outcome[]): Outcome | null {
  if (outcomes.length !== 2) {
    return null;
  }
  return outcomes.find((o) => o.label.toLowerCase() === 'yes') ?? outcomes[1];
}

/** The outcomes with Yes first. */
export function yesFirst(outcomes: Outcome[]): Outcome[] {
  const rank = (o: Outcome) => (o.label.toLowerCase() === 'yes' ? 0 : 1);
  return [...outcomes].sort((a, b) => rank(a) - rank(b));
}

const byPrice = (outcomes: Outcome[]) => [...outcomes].sort((a, b) => b.price - a.price);

/** The outcome a card leads with: Yes, or else the likeliest. */
export function leadOutcome(outcomes: Outcome[]): Outcome | null {
  return yesOutcome(outcomes) ?? byPrice(outcomes)[0] ?? null;
}

/** The outcome the trade panel starts with: Yes in a binary market, else the best price. */
export function defaultOutcome(outcomes: Outcome[]): Outcome | null {
  const yes = outcomes.find((o) => o.label.toLowerCase() === 'yes');
  if (outcomes.length === 2 && yes) {
    return yes;
  }
  return byPrice(outcomes)[0] ?? null;
}

/** The questions of a market with two or more dimensions. Empty for one dimension. */
export function marketQuestions(market: Market | null | undefined): Dimension[] {
  const dimensions = market?.dimensions ?? [];
  return dimensions.length >= 2 ? dimensions : [];
}

/** The outcomes that agree with every pick. A null pick is "Any answer". */
export function matchingOutcomes(outcomes: Outcome[], picks: (number | null)[]): Outcome[] {
  return outcomes.filter((o) => picks.every((pick, i) => pick === null || o.coordinates[i] === pick));
}

/** The one outcome of a full set of picks, else null. */
export function pickedOutcome(outcomes: Outcome[], picks: (number | null)[]): Outcome | null {
  return picks.includes(null) ? null : (matchingOutcomes(outcomes, picks)[0] ?? null);
}

/** The two price lines of a market row. */
export function priceLines(outcomes: Outcome[]): [string, string] {
  if (outcomes.length === 0) {
    return ['price loads', ''];
  }
  const label = (o: Outcome) => `${o.label} ${formatChance(o.price)}`;
  if (outcomes.length === 2) {
    const yes = yesOutcome(outcomes) as Outcome;
    const no = outcomes.find((o) => o !== yes) as Outcome;
    return [label(yes), label(no)];
  }
  const sorted = byPrice(outcomes);
  const rest = sorted.slice(2, 3).map(label);
  if (sorted.length > 3) {
    rest.push(moreOutcomesText(sorted.length - 3));
  }
  return [sorted.slice(0, 2).map(label).join(' · '), rest.join(' · ')];
}

export type MarketSort = 'volume' | 'created' | 'title';

export type MarketFilter = { state: MarketState | null; tag: string | null; search: string };

/** The markets that pass the filter, live markets first, each group in the sort order. */
export function filterMarkets(
  markets: MarketSummary[],
  details: Map<string, Market>,
  filter: MarketFilter,
  sort: MarketSort,
  ascending: boolean,
): MarketSummary[] {
  const query = filter.search.toLowerCase();
  const shown = markets.filter((m) => {
    if (filter.state !== null && m.state !== filter.state) {
      return false;
    }
    if (filter.tag !== null && !details.get(m.marketId)?.tags.includes(filter.tag)) {
      return false;
    }
    return query === '' || m.title.toLowerCase().includes(query) || m.description.toLowerCase().includes(query);
  });
  shown.sort((a, b) => {
    const comparison =
      sort === 'volume'
        ? a.volumeSats - b.volumeSats
        : sort === 'created'
          ? a.createdAtHeight - b.createdAtHeight
          : a.title < b.title
            ? -1
            : a.title > b.title
              ? 1
              : 0;
    return ascending ? comparison : -comparison;
  });
  return [...shown.filter((m) => m.state === 'trading'), ...shown.filter((m) => m.state !== 'trading')];
}

/** Every tag the loaded markets carry, in alphabetical order. */
export function availableTags(details: Iterable<Market>): string[] {
  const tags = new Set<string>();
  for (const market of details) {
    for (const tag of market.tags) {
      tags.add(tag);
    }
  }
  return [...tags].sort();
}

/** One share position. One share pays one satoshi at resolution, so every value counts satoshis. */
export type SharePosition = {
  marketId: string;
  outcomeIndex: number;
  outcomeName: string;
  shares: number;
  avgPurchasePrice: number;
  currentPrice: number;
  currentValue: number;
  unrealizedPnl: number;
  costBasis: number;
};

export type Holdings = { address: string; positions: SharePosition[]; totalValue: number };

export function parseHoldings(json: string): Holdings {
  const h = obj(json ? JSON.parse(json) : {});
  return {
    address: str(h.address),
    positions: list(h.positions).map((raw) => {
      const p = obj(raw);
      return {
        marketId: str(p.market_id),
        outcomeIndex: num(p.outcome_index),
        outcomeName: str(p.outcome_name),
        shares: num(p.shares),
        avgPurchasePrice: num(p.avg_purchase_price),
        currentPrice: num(p.current_price),
        currentValue: num(p.current_value),
        unrealizedPnl: num(p.unrealized_pnl),
        costBasis: num(p.cost_basis),
      };
    }),
    totalValue: num(h.total_value),
  };
}

/** "+12.5%" of the cost basis, or "+0.0%" with no cost. */
export function pnlText(position: SharePosition): string {
  const percent = position.costBasis > 0 ? (position.unrealizedPnl / position.costBasis) * 100 : 0;
  return `${position.unrealizedPnl >= 0 ? '+' : ''}${percent.toFixed(1)}%`;
}

/** One share position with the wallet address that holds it. */
export type AddressPosition = { address: string; position: SharePosition };

/** The most the positions can pay: the largest stake of each market, as one share pays one sat. */
export function maxPayoutSats(positions: AddressPosition[]): number {
  const best = new Map<string, Map<number, number>>();
  for (const { position } of positions) {
    const outcomes = best.get(position.marketId) ?? new Map<number, number>();
    outcomes.set(position.outcomeIndex, (outcomes.get(position.outcomeIndex) ?? 0) + position.shares);
    best.set(position.marketId, outcomes);
  }
  let sum = 0;
  for (const outcomes of best.values()) {
    sum += Math.max(...outcomes.values());
  }
  return sum;
}

/** The quote of a buy. totalCostSats holds the trading fee. */
export type BuyQuote = { shares: number; costSats: number; feeSats: number; totalCostSats: number; newPrice: number };

export function parseBuyQuote(json: string, shares: number): BuyQuote {
  const r = obj(JSON.parse(json));
  const total = num(r.cost_sats);
  const fee = num(r.trading_fee_sats);
  return {
    shares,
    costSats: Math.min(Math.max(total - fee, 0), total),
    feeSats: fee,
    totalCostSats: total,
    newPrice: num(r.new_price),
  };
}

export type SellQuote = { proceedsSats: number; feeSats: number; netProceedsSats: number; newPrice: number };

export function parseSellQuote(json: string): SellQuote {
  const r = obj(JSON.parse(json));
  return {
    proceedsSats: num(r.proceeds_sats),
    feeSats: num(r.trading_fee_sats),
    netProceedsSats: num(r.net_proceeds_sats),
    newPrice: num(r.new_price),
  };
}

/** The least miner fee of a trade. The node takes the larger of this and 1 sat per byte. */
export const tradeMinerFeeSats = 1000;

const slippage = (sats: number) => Math.min(Math.max(Math.floor(sats / 50), 1), 2 ** 30);

/** The most a buy pays: the quote and a 2 percent slippage step. */
export function buyLimitSats(totalCostSats: number): number {
  return totalCostSats + slippage(totalCostSats);
}

/** The least a sell takes: the quote less a 2 percent slippage step. */
export function sellFloorSats(netProceedsSats: number): number {
  return Math.min(Math.max(netProceedsSats - slippage(netProceedsSats), 0), netProceedsSats);
}

/** The average price per share of a buy quote. */
export function averagePrice(quote: BuyQuote): number {
  return quote.shares === 0 ? 0 : quote.costSats / quote.shares;
}

/** A whole count of shares or units in the text, or 0. */
export function parseCount(text: string): number {
  const trimmed = text.trim().replace(/,/g, '');
  return /^\d+$/.test(trimmed) ? Number(trimmed) : 0;
}

export type PricePoint = { at: number; price: number };

/** The chain price series of one market: each outcome index has a series, oldest first. */
export type PriceHistory = { series: Map<number, PricePoint[]>; lastTradeHeight: number | null };

export function parsePriceHistory(json: string): PriceHistory {
  const points = json ? list(JSON.parse(json)).map(obj) : [];
  const series = new Map<number, PricePoint[]>();
  for (const point of points) {
    const at = num(point.timestamp) * 1000;
    list(point.prices).forEach((price, i) => {
      const line = series.get(i) ?? [];
      line.push({ at, price: num(price) });
      series.set(i, line);
    });
  }
  // The first point is the creation block, not a trade.
  return { series, lastTradeHeight: points.length > 1 ? num(points[points.length - 1].height) : null };
}

export type PriceRange = '1H' | '6H' | '1D' | '1W' | 'ALL';

export const priceRanges: PriceRange[] = ['1H', '6H', '1D', '1W', 'ALL'];

const rangeMs: Record<PriceRange, number | null> = {
  '1H': 3600_000,
  '6H': 6 * 3600_000,
  '1D': 86400_000,
  '1W': 7 * 86400_000,
  ALL: null,
};

/** A chain price holds until the next trade, so the series steps at each point and runs on to now. */
export function priceSteps(points: PricePoint[], range: PriceRange, nowMs: number): PricePoint[] {
  if (points.length === 0) {
    return [];
  }
  const last = points[points.length - 1];
  // A fast chain stamps blocks ahead of the clock, so the series never ends before its last point.
  const now = Math.max(last.at, nowMs);
  const steps: PricePoint[] = [];
  for (const point of points) {
    if (steps.length > 0) {
      steps.push({ at: point.at, price: steps[steps.length - 1].price });
    }
    steps.push(point);
  }
  steps.push({ at: now, price: last.price });
  const window = rangeMs[range];
  if (window === null) {
    return steps;
  }
  const from = now - window;
  let before: PricePoint | null = null;
  for (const point of steps) {
    if (point.at > from) {
      break;
    }
    before = point;
  }
  return [...(before ? [{ at: from, price: before.price }] : []), ...steps.filter((p) => p.at > from)];
}

/** The price change over the last day, in points of a percent. Null with no older point. */
export function dayChangePoints(points: PricePoint[], nowMs: number): number | null {
  if (points.length < 2) {
    return null;
  }
  const cutoff = nowMs - 86400_000;
  let earlier = points[0];
  for (const point of points) {
    if (point.at > cutoff) {
      break;
    }
    earlier = point;
  }
  const last = points[points.length - 1];
  if (earlier === last) {
    return null;
  }
  return (last.price - earlier.price) * 100;
}

/** The chance range a chart shows, snapped to steps of 5 percent. */
export function chartBounds(points: PricePoint[]): [number, number] {
  let low = 1;
  let high = 0;
  for (const point of points) {
    low = Math.min(low, point.price);
    high = Math.max(high, point.price);
  }
  // The span is a multiple of 20 points, so the four grid steps are whole fives.
  const span = Math.max(1, Math.ceil((high - low + 0.04) / 0.2)) * 0.2;
  if (span >= 1 - 1e-9) {
    return [0, 1];
  }
  low = Math.min(Math.max(Math.round(((high + low - span) / 2) * 20) / 20, 0), 1 - span);
  return [low, low + span];
}

/** A wallet address that holds Votecoin. */
export type VotecoinHolder = { address: string; votecoin: number };

/** The holders of voter_addresses, largest first. */
export function parseVoterAddresses(json: string): VotecoinHolder[] {
  return (json ? list(JSON.parse(json)) : [])
    .map(obj)
    .map((h) => ({ address: str(h.address), votecoin: num(h.votecoin_balance) }))
    .sort((a, b) => b.votecoin - a.votecoin);
}

export type Voter = { address: string; votecoin: number; totalVotes: number; periodsActive: number };

export function parseVoter(json: string): Voter | null {
  if (!json) {
    return null;
  }
  const v = obj(JSON.parse(json));
  return {
    address: str(v.address),
    votecoin: num(v.votecoin_balance),
    totalVotes: num(v.total_votes),
    periodsActive: num(v.periods_active),
  };
}

/** Share of the 1,000,000 Votecoin supply. */
export function reputationText(votecoin: number): string {
  return `${(votecoin / 10000).toFixed(2)}%`;
}

export type SlotStatus = { isTestingMode: boolean; blocksPerPeriod: number; currentPeriod: number };

export function parseSlotStatus(json: string): SlotStatus {
  const s = obj(json ? JSON.parse(json) : {});
  return {
    isTestingMode: s.is_testing_mode === true,
    blocksPerPeriod: num(s.blocks_per_period),
    currentPeriod: num(s.current_period),
  };
}

/** A decision as the node writes it in a period or a slot. */
export type Decision = {
  id: string;
  question: string;
  kind: 'binary' | 'scaled' | 'category';
  /** The option labels of a category decision. */
  options: string[];
  scaleMin: number | null;
  scaleMax: number | null;
};

export function parseDecision(raw: unknown, id: string): Decision {
  const d = obj(raw);
  const type = obj(d.decision_type);
  const scaled = type.Scaled === undefined ? null : obj(type.Scaled);
  const category = type.Category === undefined ? null : obj(type.Category);
  return {
    id,
    question: str(d.header),
    kind: scaled ? 'scaled' : category ? 'category' : 'binary',
    options: category ? list(category.options).map(str) : [],
    scaleMin: scaled && typeof scaled.min === 'number' ? scaled.min : null,
    scaleMax: scaled && typeof scaled.max === 'number' ? scaled.max : null,
  };
}

export type PeriodSummary = {
  periodId: number;
  status: string;
  endTime: number;
  totalVoters: number;
  activeVoters: number;
  participationRate: number;
  decisions: Decision[];
  /** The consensus value of each decision, once the period resolved. */
  consensus: Map<string, number> | null;
};

export function parsePeriod(json: string): PeriodSummary | null {
  if (!json) {
    return null;
  }
  const p = obj(JSON.parse(json));
  const stats = obj(p.stats);
  return {
    periodId: num(p.period_id),
    status: str(p.status ?? 'pending'),
    endTime: num(p.end_time),
    totalVoters: num(stats.total_voters),
    activeVoters: num(stats.active_voters),
    participationRate: num(stats.participation_rate),
    decisions: list(p.decisions).map((d) => parseDecision(d, str(obj(d).decision_id_hex))),
    consensus: p.consensus
      ? new Map(Object.entries(obj(obj(p.consensus).outcomes)).flatMap(([id, value]) => (typeof value === 'number' ? [[id, value]] : [])))
      : null,
  };
}

/** When the voting of a period closes. A test node counts blocks, any other node counts time. */
export function closesInText(period: PeriodSummary, testing: boolean, tipHeight: number | null, nowMs: number): string | null {
  if (period.endTime <= 0) {
    return null;
  }
  if (testing) {
    if (tipHeight === null) {
      return null;
    }
    const blocks = period.endTime - tipHeight;
    return blocks <= 0 ? 'voting has closed' : `closes in ${blocks} block${blocks === 1 ? '' : 's'}`;
  }
  const left = period.endTime * 1000 - nowMs;
  if (left < 0) {
    return 'voting has closed';
  }
  const minutes = Math.floor(left / 60_000);
  const hours = Math.floor(minutes / 60);
  const days = Math.floor(hours / 24);
  if (days > 0) {
    return `closes in ${days}d ${hours % 24}h`;
  }
  if (hours > 0) {
    return `closes in ${hours}h ${minutes % 60}m`;
  }
  return `closes in ${minutes + 1}m`;
}

export type SlotState = 'available' | 'claimed' | 'voting' | 'resolved';

export const slotStateNames: Record<SlotState, string> = {
  available: 'Available',
  claimed: 'Claimed',
  voting: 'Voting',
  resolved: 'Resolved',
};

function parseSlotState(text: unknown): SlotState {
  const lower = str(text).toLowerCase();
  if (lower === 'claimed') {
    return 'claimed';
  }
  if (lower === 'voting' || lower === 'revealing') {
    return 'voting';
  }
  if (lower === 'ossified' || lower === 'resolved') {
    return 'resolved';
  }
  return 'available';
}

/** A decision slot of slot_list. makerHash is the hex pubkey hash of the address that claimed it. */
export type Slot = { id: string; periodIndex: number; state: SlotState; decision: Decision | null; makerHash: string };

export function parseSlots(json: string): Slot[] {
  return (json ? list(JSON.parse(json)) : []).map(obj).map((raw) => {
    const id = str(raw.decision_id_hex);
    const decision = raw.decision ? obj(raw.decision) : null;
    return {
      id,
      periodIndex: num(raw.period_index),
      state: raw.state === undefined || raw.state === null ? 'available' : parseSlotState(raw.state),
      decision: decision ? parseDecision(decision, id) : null,
      makerHash: decision ? str(decision.market_maker_pubkey_hash).toLowerCase() : '',
    };
  });
}

/** "Question (binary)". */
export function slotLabel(slot: Slot): string {
  return slot.decision ? `${slot.decision.question} (${slot.decision.kind})` : slotStateNames[slot.state];
}

/** A vote of vote_list. */
export type VoteRecord = { decisionId: string; value: number; periodId: number };

export function parseVotes(json: string): VoteRecord[] {
  return (json ? list(JSON.parse(json)) : [])
    .map(obj)
    .map((v) => ({ decisionId: str(v.decision_id), value: num(v.vote_value), periodId: num(v.period_id) }));
}

/** The answer that a vote value stands for: an option label, Yes or No, or the number. */
export function voteLabel(decision: Decision | undefined, value: number): string {
  if (decision?.kind === 'category' && Number.isInteger(value) && value >= 0 && value < decision.options.length) {
    return decision.options[value];
  }
  if (decision?.kind === 'binary' && (value === 0 || value === 1)) {
    return value === 1 ? 'Yes' : 'No';
  }
  return `${value}`;
}

const base58 = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';

/** The hex pubkey hash of a Truthcoin address, as slot_list writes it for a decision maker. Null when the text is no address. */
export function addressPubkeyHashHex(address: string): string | null {
  let value = 0n;
  for (const char of address) {
    const digit = base58.indexOf(char);
    if (digit < 0) {
      return null;
    }
    value = value * 58n + BigInt(digit);
  }
  const hex = value.toString(16).padStart(40, '0');
  return hex.length === 40 ? hex : null;
}

/** How long the reveal of a closed period lasts. Only a test node knows it in blocks. */
export function revealWindowText(slot: SlotStatus | undefined): string {
  if (!slot?.isTestingMode || slot.blocksPerPeriod <= 0) {
    return 'The reveal window is short.';
  }
  const blocks = Math.max(Math.floor(slot.blocksPerPeriod / 13), 1);
  return `The reveal window lasts ${blocks} block${blocks === 1 ? '' : 's'}.`;
}

const sealedKey = 'truthcoin-sealed-ballots';

/** The ballots that this browser sealed and has yet to reveal, as "period:address". */
export function readSealedBallots(): Set<string> {
  try {
    const raw = JSON.parse(localStorage.getItem(sealedKey) ?? '[]');
    return new Set(Array.isArray(raw) ? raw.filter((b): b is string => typeof b === 'string') : []);
  } catch {
    return new Set();
  }
}

export function writeSealedBallots(ballots: Set<string>): void {
  localStorage.setItem(sealedKey, JSON.stringify([...ballots]));
}

export const ballotKey = (period: number, address: string) => `${period}:${address}`;

export type TruthcoinTab = 'overview' | 'markets' | 'portfolio' | 'voting' | 'channels' | 'create';

/** The tabs of the top bar. Create market opens from the Markets tab. */
export const truthcoinTabs: { tab: TruthcoinTab; label: string }[] = [
  { tab: 'overview', label: 'Overview' },
  { tab: 'markets', label: 'Markets' },
  { tab: 'portfolio', label: 'Portfolio' },
  { tab: 'voting', label: 'Voting' },
  { tab: 'channels', label: 'Channels' },
];

/** The path of a Truthcoin tab, or of one market with the outcome the trade panel selects. */
export function truthcoinPath(tab: TruthcoinTab, market?: { id: string; outcome?: number }): string {
  const params = new URLSearchParams({ name: 'truthcoin' });
  if (tab !== 'overview') {
    params.set('tab', tab);
  }
  if (market) {
    params.set('market', market.id);
    if (market.outcome !== undefined) {
      params.set('outcome', `${market.outcome}`);
    }
  }
  return `/chain?${params.toString()}`;
}

export function parseTruthcoinTab(text: string | null): TruthcoinTab {
  return text === 'create' ? 'create' : (truthcoinTabs.find((t) => t.tab === text)?.tab ?? 'overview');
}

/** The top bar tab that shows as active for a page. */
export const truthcoinNavTab = (tab: TruthcoinTab): TruthcoinTab => (tab === 'create' ? 'markets' : tab);

