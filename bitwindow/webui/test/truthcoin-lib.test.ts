import { describe, expect, it } from 'vitest';
import {
  averagePrice,
  buyLimitSats,
  chartBounds,
  closesInText,
  dayChangePoints,
  defaultOutcome,
  filterMarkets,
  formatChance,
  formatChange,
  leadOutcome,
  type Market,
  type MarketSummary,
  marketMenuItems,
  marketPositions,
  marketQuestions,
  matchingOutcomes,
  maxPayoutSats,
  parseBuyQuote,
  parseCount,
  parseHoldings,
  parseMarket,
  parseMarketList,
  parsePriceHistory,
  parseSellQuote,
  parseTruthcoinTab,
  parseVoterAddresses,
  pickedOutcome,
  pnlText,
  priceSteps,
  reputationText,
  scaleValue,
  sellFloorSats,
  sortedOutcomes,
  topOpenMarkets,
  topPositions,
  truthcoinPath,
  yesOutcome,
} from '@/lib/truthcoin';

const binaryJson = JSON.stringify({
  market_id: 'm1',
  title: 'Will it rain?',
  description: 'Rain at noon.',
  state: 'Trading',
  creator_address: 'tc1maker',
  trading_fee_rate: 0.005,
  tags: ['weather'],
  liquidity_base_sats: 50_000,
  total_volume_sats: 12_000,
  dimensions: [{ decision_id: 'd1', name: 'Rain', kind: { type: 'binary' } }],
  outcomes: [
    { outcome_index: 0, name: 'Rain: No', price: 0.35, coordinates: [0] },
    { outcome_index: 1, name: 'Rain: Yes', price: 0.65, coordinates: [1] },
  ],
});

const gridJson = JSON.stringify({
  market_id: 'm2',
  title: 'Rain and wind',
  dimensions: [
    { decision_id: 'd1', name: 'Rain', kind: { type: 'binary' } },
    { decision_id: 'd2', name: 'Wind', kind: { type: 'category', options: ['Calm', 'Gale'] } },
  ],
  outcomes: [
    { outcome_index: 0, price: 0.1, coordinates: [0, 0] },
    { outcome_index: 1, price: 0.2, coordinates: [0, 1] },
    { outcome_index: 2, price: 0.3, coordinates: [1, 0] },
    { outcome_index: 3, price: 0.4, coordinates: [1, 1] },
  ],
});

const rain = parseMarket(binaryJson) as Market;
const grid = parseMarket(gridJson) as Market;

describe('parseMarket', () => {
  it('reads a binary market with answer labels', () => {
    expect(rain.state).toBe('trading');
    expect(rain.marketMaker).toBe('tc1maker');
    expect(rain.liquiditySats).toBe(50_000);
    expect(sortedOutcomes(rain).map((o) => o.label)).toEqual(['No', 'Yes']);
    expect(yesOutcome(sortedOutcomes(rain))?.index).toBe(1);
    expect(defaultOutcome(sortedOutcomes(rain))?.index).toBe(1);
    expect(defaultOutcome(sortedOutcomes({ ...rain, outcomes: rain.outcomes.map((o) => ({ ...o, price: 0.5 })) }))?.index).toBe(1);
  });

  it('labels each outcome of a grid with the answer of every question', () => {
    expect(grid.outcomes.map((o) => o.label)).toEqual(['No · Calm', 'No · Gale', 'Yes · Calm', 'Yes · Gale']);
    expect(marketQuestions(grid).map((q) => q.name)).toEqual(['Rain', 'Wind']);
    expect(marketQuestions(rain)).toEqual([]);
    expect(leadOutcome(grid.outcomes)?.index).toBe(3);
  });

  it('reads no market from empty text', () => {
    expect(parseMarket('')).toBeNull();
  });
});

describe('picks', () => {
  it('narrows the outcomes and selects one only for a full set of picks', () => {
    expect(matchingOutcomes(grid.outcomes, [1, null]).map((o) => o.index)).toEqual([2, 3]);
    expect(pickedOutcome(grid.outcomes, [1, null])).toBeNull();
    expect(pickedOutcome(grid.outcomes, [0, 1])?.index).toBe(1);
  });
});

describe('scaleValue', () => {
  it('maps the upper price onto the scale', () => {
    const scaled = parseMarket(
      JSON.stringify({ market_id: 's', dimensions: [{ name: 'Temp', kind: { type: 'scaled', min: 0, max: 40 } }], outcomes: [] }),
    ) as Market;
    expect(scaled.dimensions[0].options).toEqual(['Lower (0)', 'Higher (40)']);
    expect(scaleValue(scaled.dimensions[0], 0.25)).toBe(10);
  });
});

describe('format', () => {
  it('writes chances, moves and volumes', () => {
    expect(formatChance(0.654)).toBe('65%');
    expect(formatChange(3.4)).toBe('+3 pts');
    expect(formatChange(-2.6)).toBe('−3 pts');
  });
});

describe('filterMarkets', () => {
  const markets: MarketSummary[] = parseMarketList(
    JSON.stringify([
      { market_id: 'a', title: 'Alpha', state: 'Ossified', volume_sats: 900, created_at_height: 1 },
      { market_id: 'm1', title: 'Will it rain?', volume_sats: 100, created_at_height: 3 },
      { market_id: 'b', title: 'Beta', volume_sats: 500, created_at_height: 2 },
    ]),
  );
  const details = new Map([['m1', rain]]);

  it('puts live markets first in the sort order', () => {
    const shown = filterMarkets(markets, details, { state: null, tag: null, search: '' }, 'volume', false);
    expect(shown.map((m) => m.marketId)).toEqual(['b', 'm1', 'a']);
  });

  it('filters on state, tag and search', () => {
    expect(filterMarkets(markets, details, { state: 'ossified', tag: null, search: '' }, 'title', true).map((m) => m.marketId)).toEqual(['a']);
    expect(filterMarkets(markets, details, { state: null, tag: 'weather', search: '' }, 'title', true).map((m) => m.marketId)).toEqual(['m1']);
    expect(filterMarkets(markets, details, { state: null, tag: null, search: 'BET' }, 'title', true).map((m) => m.marketId)).toEqual(['b']);
  });
});

describe('marketMenuItems', () => {
  const [live, closed] = parseMarketList(
    JSON.stringify([
      { market_id: 'm1', title: 'Will it rain?' },
      { market_id: 'm1', title: 'Will it rain?', state: 'Ossified' },
    ]),
  );

  it('buys Yes, then No, then trades a live Yes/No market', () => {
    const picked: (number | undefined)[] = [];
    const items = marketMenuItems(live, rain, (outcome) => picked.push(outcome));
    expect(items.map((i) => i.label)).toEqual(['Buy Yes', 'Buy No', 'Trade']);
    for (const item of items) {
      item.onSelect();
    }
    expect(picked).toEqual([1, 0, undefined]);
  });

  it('only trades a closed market or a market of more outcomes', () => {
    expect(marketMenuItems(closed, rain, () => {}).map((i) => i.label)).toEqual(['Trade']);
    expect(marketMenuItems(live, grid, () => {}).map((i) => i.label)).toEqual(['Trade']);
    expect(marketMenuItems(live, undefined, () => {}).map((i) => i.label)).toEqual(['Trade']);
  });
});

describe('trade quotes', () => {
  it('splits the fee out of the buy cost', () => {
    const quote = parseBuyQuote(JSON.stringify({ cost_sats: 660, trading_fee_sats: 10, new_price: 0.7 }), 1000);
    expect(quote).toEqual({ shares: 1000, costSats: 650, feeSats: 10, totalCostSats: 660, newPrice: 0.7, minerFeeSats: 1000 });
    expect(averagePrice(quote)).toBe(0.65);
    expect(parseBuyQuote(JSON.stringify({ cost_sats: 660, trading_fee_sats: 10, new_price: 0.7, miner_fee_sats: 1700 }), 1000).minerFeeSats).toBe(1700);
  });

  it('reads the sell proceeds', () => {
    expect(parseSellQuote(JSON.stringify({ proceeds_sats: 300, trading_fee_sats: 2, net_proceeds_sats: 298, new_price: 0.6 }))).toEqual({
      proceedsSats: 300,
      feeSats: 2,
      netProceedsSats: 298,
      newPrice: 0.6,
    });
  });

  it('adds a 2 percent slippage step to a buy, at least 1 sat', () => {
    expect(buyLimitSats(660)).toBe(673);
    expect(buyLimitSats(10)).toBe(11);
  });

  it('takes a 2 percent slippage step off a sell, never below 0', () => {
    expect(sellFloorSats(298)).toBe(293);
    expect(sellFloorSats(0)).toBe(0);
  });

  it('reads only whole counts', () => {
    expect(parseCount('1,000')).toBe(1000);
    expect(parseCount('1.5')).toBe(0);
    expect(parseCount('')).toBe(0);
  });
});

describe('positions', () => {
  const holdings = parseHoldings(
    JSON.stringify({
      address: 'tc1a',
      total_value: 900,
      positions: [
        { market_id: 'm1', outcome_index: 1, shares: 1000, current_value: 650, unrealized_pnl: 50, cost_basis: 600 },
        { market_id: 'm1', outcome_index: 0, shares: 400, current_value: 140, unrealized_pnl: -10, cost_basis: 150 },
        { market_id: 'm2', outcome_index: 3, shares: 200, current_value: 80, unrealized_pnl: 0, cost_basis: 0 },
      ],
    }),
  );

  it('pays at most the largest stake of each market', () => {
    expect(maxPayoutSats(holdings.positions.map((position) => ({ address: 'tc1a', position })))).toBe(1200);
  });

  it('writes the profit against the cost', () => {
    expect(holdings.positions.map(pnlText)).toEqual(['+8.3%', '-6.7%', '+0.0%']);
  });

  it('keeps the positions of one market with their value', () => {
    const held = holdings.positions.map((position) => ({ address: 'tc1a', position }));
    const m1 = marketPositions(held, 'm1');
    expect(m1.positions.map((h) => h.position.outcomeIndex)).toEqual([1, 0]);
    expect(m1.totalValue).toBe(790);
  });

  it('lists the largest positions first', () => {
    const held = [...holdings.positions].reverse().map((position) => ({ address: 'tc1a', position }));
    expect(topPositions(held, 2).map((h) => h.position.currentValue)).toEqual([650, 140]);
  });
});

describe('topOpenMarkets', () => {
  const summary = (marketId: string, state: MarketSummary['state'], volumeSats: number): MarketSummary => ({
    marketId,
    title: marketId,
    description: '',
    outcomeCount: 2,
    state,
    volumeSats,
    createdAtHeight: 1,
  });

  it('lists live markets only, the most volume first', () => {
    const markets = [summary('a', 'trading', 10), summary('b', 'ossified', 99), summary('c', 'trading', 30), summary('d', 'trading', 20)];
    expect(topOpenMarkets(markets, 2).map((m) => m.marketId)).toEqual(['c', 'd']);
  });
});

describe('price history', () => {
  const history = parsePriceHistory(
    JSON.stringify([
      { height: 1, timestamp: 1000, prices: [0.5, 0.5] },
      { height: 4, timestamp: 2000, prices: [0.4, 0.6] },
    ]),
  );

  it('splits the points into one series per outcome', () => {
    expect(history.series.get(1)).toEqual([
      { at: 1_000_000, price: 0.5 },
      { at: 2_000_000, price: 0.6 },
    ]);
    expect(history.lastTradeHeight).toBe(4);
    expect(parsePriceHistory(JSON.stringify([{ height: 1, timestamp: 1, prices: [0.5] }])).lastTradeHeight).toBeNull();
  });

  it('steps the series and runs it on to now', () => {
    const points = history.series.get(1) ?? [];
    expect(priceSteps(points, 'ALL', 3_000_000)).toEqual([
      { at: 1_000_000, price: 0.5 },
      { at: 2_000_000, price: 0.5 },
      { at: 2_000_000, price: 0.6 },
      { at: 3_000_000, price: 0.6 },
    ]);
    expect(priceSteps(points, '1H', 2_000_000 + 7200_000)).toEqual([
      { at: 2_000_000 + 3600_000, price: 0.6 },
      { at: 2_000_000 + 7200_000, price: 0.6 },
    ]);
  });

  it('measures the move of the last day', () => {
    const day = 86400_000;
    expect(dayChangePoints([{ at: 0, price: 0.4 }, { at: day + 1, price: 0.55 }], day + 2)).toBeCloseTo(15);
    expect(dayChangePoints([{ at: 0, price: 0.4 }], day)).toBeNull();
  });

  it('snaps the chart range to steps of 5 percent', () => {
    expect(chartBounds([{ at: 0, price: 0.5 }, { at: 1, price: 0.6 }])).toEqual([0.45, 0.65]);
    expect(chartBounds([{ at: 0, price: 0.01 }, { at: 1, price: 0.99 }])).toEqual([0, 1]);
  });
});

describe('voting', () => {
  it('orders the holders largest first', () => {
    const holders = parseVoterAddresses(
      JSON.stringify([
        { address: 'a', votecoin_balance: 5 },
        { address: 'b', votecoin_balance: 50 },
      ]),
    );
    expect(holders.map((h) => h.address)).toEqual(['b', 'a']);
    expect(reputationText(250_000)).toBe('25.00%');
  });

  it('counts blocks on a test node and time on any other node', () => {
    const period = { periodId: 1, status: 'Active', endTime: 110, totalVoters: 0, activeVoters: 0, participationRate: 0, decisions: [], consensus: null };
    expect(closesInText(period, true, 109, 0)).toBe('Closes in 1 block');
    expect(closesInText(period, true, 120, 0)).toBe('Voting has closed');
    expect(closesInText({ ...period, endTime: 3 * 3600 }, false, null, 0)).toBe('Closes in 3h 0m');
  });
});

describe('truthcoinPath', () => {
  it('writes and reads the tab and market of the path', () => {
    expect(truthcoinPath('overview')).toBe('/chain?name=truthcoin');
    expect(truthcoinPath('markets', { id: 'm1', outcome: 0 })).toBe('/chain?name=truthcoin&tab=markets&market=m1&outcome=0');
    expect(parseTruthcoinTab('voting')).toBe('voting');
    expect(parseTruthcoinTab('nope')).toBe('overview');
    expect(parseTruthcoinTab('more')).toBe('more');
    expect(parseTruthcoinTab('simulator')).toBe('simulator');
    expect(truthcoinPath('more')).toBe('/chain?name=truthcoin&tab=more');
  });
});
