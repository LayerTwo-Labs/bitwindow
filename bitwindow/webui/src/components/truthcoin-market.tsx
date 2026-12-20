'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { Dialog } from '@/components/dialog';
import { WarningAlert } from '@/components/explorer-parts';
import { errorText } from '@/components/l1-overview';
import { Select } from '@/components/settings-ui';
import { PriceChart } from '@/components/truthcoin-chart';
import {
  BackLink,
  ConfirmDialog,
  ListMessage,
  MarketAvatar,
  negative,
  positive,
  Segments,
  SentNote,
  StatusPill,
} from '@/components/truthcoin-parts';
import { Button, Card, DetailGroup, DetailLine, DotsMenu, FieldLabel, InlineError, RowMenu, StatusCell, TextInput } from '@/components/ui';
import { formatCoin, formatSubunits, shortAddress, shortId } from '@/lib/format';
import { useNow } from '@/lib/network-queries';
import {
  averagePrice,
  buyLimitSats,
  dayChangePoints,
  defaultOutcome,
  formatChance,
  formatChange,
  formatScaleValue,
  formatVolume,
  type Market,
  marketQuestions,
  matchingOutcomes,
  type Outcome,
  parseCount,
  pickedOutcome,
  type PricePoint,
  type PriceRange,
  pnlText,
  priceRanges,
  priceSteps,
  scaleValue,
  sellFloorSats,
  sortedOutcomes,
  stateNames,
  tradeMinerFeeSats,
  tradingFeePercent,
  truthcoinPath,
  yesFirst,
} from '@/lib/truthcoin';
import {
  truthcoinKey,
  useBuyQuote,
  useMarket,
  usePositions,
  usePriceHistory,
  useSellQuote,
  useTruthcoin,
  useTruthcoinBalance,
  useTruthcoinTip,
  useWalletAddresses,
} from '@/lib/truthcoin-queries';

const sats = (value: number) => formatSubunits(value, 'sats');

type Selection = { index: number | null; picks: (number | null)[] };

/** One market: its prices, chart, rules, your position and the trade panel. */
export function MarketDetail({ marketId, initialOutcome }: { marketId: string; initialOutcome: number | null }) {
  const queryClient = useQueryClient();
  const market = useMarket(marketId);
  const refresh = () => void queryClient.invalidateQueries({ queryKey: truthcoinKey() });

  if (market.isPending) {
    return <ListMessage message="Market loads" />;
  }
  if (!market.data) {
    return (
      <ListMessage message={market.error ? errorText(market.error) : 'Market not found'} action="Try again" onAction={refresh} />
    );
  }
  return <MarketPage key={market.data.marketId} market={market.data} initialOutcome={initialOutcome} onRefresh={refresh} />;
}

function initialSelection(market: Market, initialOutcome: number | null): Selection {
  const outcomes = sortedOutcomes(market);
  const questions = marketQuestions(market);
  const initial = outcomes.find((o) => o.index === initialOutcome);
  if (questions.length > 0) {
    return initial ? { index: initial.index, picks: [...initial.coordinates] } : { index: null, picks: questions.map(() => null) };
  }
  return { index: (initial ?? defaultOutcome(outcomes))?.index ?? null, picks: [] };
}

function MarketPage({ market, initialOutcome, onRefresh }: { market: Market; initialOutcome: number | null; onRefresh: () => void }) {
  const [selection, setSelection] = useState<Selection>(() => initialSelection(market, initialOutcome));
  const [liquidityOpen, setLiquidityOpen] = useState(false);
  const addresses = useWalletAddresses();
  const outcomes = sortedOutcomes(market);
  const questions = marketQuestions(market);
  const selected = outcomes.find((o) => o.index === selection.index) ?? null;
  const select = (outcome: Outcome) =>
    setSelection({ index: outcome.index, picks: questions.length > 0 ? [...outcome.coordinates] : [] });
  const setPick = (question: number, answer: number | null) => {
    const picks = selection.picks.map((p, i) => (i === question ? answer : p));
    setSelection({ index: pickedOutcome(outcomes, picks)?.index ?? null, picks });
  };
  const canAddLiquidity = market.state === 'trading' && (addresses.data ?? []).includes(market.marketMaker);

  const content = (
    <>
      <div className="flex items-center">
        <BackLink href={truthcoinPath('markets')} label="Markets" />
        <div className="ml-auto">
          <DotsMenu
            label="Market menu"
            items={[
              { label: 'Refresh', onSelect: onRefresh },
              ...(canAddLiquidity ? [{ label: 'Add liquidity', onSelect: () => setLiquidityOpen(true) }] : []),
            ]}
          />
        </div>
      </div>
      <Card className="flex items-start gap-4 p-4">
        <MarketAvatar title={market.title} size={48} />
        <div className="flex min-w-0 flex-1 flex-col gap-2">
          <h1 className="text-[20px] leading-6 font-semibold break-words">{market.title}</h1>
          <div className="flex flex-wrap items-center gap-x-2.5 gap-y-1 text-[12px] text-ink-2">
            <StatusPill label={stateNames[market.state]} tone={market.state === 'trading' ? 'success' : 'neutral'} />
            <span>{`${formatVolume(market.totalVolumeSats)} volume`}</span>
            <span>{`${outcomes.length} outcomes`}</span>
            {market.tags.map((tag) => (
              <span key={tag} className="rounded-small bg-chip px-1.5 py-0.5 text-ink">
                {tag}
              </span>
            ))}
          </div>
        </div>
      </Card>
      {questions.length > 0 && (
        <PickOutcomeCard
          market={market}
          picks={selection.picks}
          onPick={setPick}
          onClear={() => setSelection({ index: null, picks: questions.map(() => null) })}
        />
      )}
      <PriceCard market={market} selected={selected} />
      {(outcomes.length !== 2 || questions.length > 0) && (
        <OutcomePricesCard market={market} picks={selection.picks} selected={selected} onSelect={select} />
      )}
      <MarketTabs market={market} addresses={addresses.data} addressError={addresses.error} />
    </>
  );
  const panel = (
    <>
      <TradePanel market={market} selected={selected} picks={selection.picks} onSelect={select} addresses={addresses.data ?? []} />
      <Card className="flex flex-col gap-3 p-4">
        <h2 className="text-[15px] font-semibold">About this market</h2>
        <DetailGroup>
          <DetailLine label="Volume" value={sats(market.totalVolumeSats)} />
          <DetailLine label="Liquidity" value={formatCoin(market.liquiditySats)} />
          <DetailLine label="Trading fee" value={tradingFeePercent(market.tradingFee)} />
          {market.marketMaker && <DetailLine label="Creator" value={shortAddress(market.marketMaker, 8, 4)} title={market.marketMaker} />}
          <DetailLine label="Market id" value={shortId(market.marketId, 6)} title={market.marketId} />
        </DetailGroup>
      </Card>
    </>
  );
  return (
    <div className="flex flex-col gap-3 lg:flex-row lg:items-start lg:gap-4">
      <div className="flex min-w-0 flex-1 flex-col gap-3">{content}</div>
      <div className="flex w-full shrink-0 flex-col gap-3 lg:w-[360px]">{panel}</div>
      {liquidityOpen && <AddLiquidityDialog market={market} onClose={() => setLiquidityOpen(false)} />}
    </div>
  );
}

function CardHead({ title, subtitle }: { title: string; subtitle?: string }) {
  return (
    <div className="flex flex-col gap-0.5">
      <h2 className="text-[15px] font-semibold">{title}</h2>
      {subtitle && <p className="text-[12px] text-ink-2">{subtitle}</p>}
    </div>
  );
}

function PickOutcomeCard({
  market,
  picks,
  onPick,
  onClear,
}: {
  market: Market;
  picks: (number | null)[];
  onPick: (question: number, answer: number | null) => void;
  onClear: () => void;
}) {
  const questions = marketQuestions(market);
  const outcomes = sortedOutcomes(market);
  return (
    <Card className="flex flex-col gap-3 p-4">
      <CardHead title="Pick your outcome" subtitle={'Answer each question to narrow the outcomes. Leave "Any answer" to see all.'} />
      {questions.map((question, i) => (
        <div key={question.name} className="flex flex-col gap-1">
          <span className="text-[13px] font-semibold">{question.name}</span>
          <div className="sm:w-[300px]">
            <Select
              label={question.name}
              value={picks[i] === null ? 'any' : `${picks[i]}`}
              options={[{ value: 'any', label: 'Any answer' }, ...question.options.map((option, answer) => ({ value: `${answer}`, label: option }))]}
              onChange={(value) => onPick(i, value === 'any' ? null : Number(value))}
            />
          </div>
        </div>
      ))}
      <div className="flex items-center gap-2">
        <span className="flex-1 text-[12px] text-ink-2">{`${matchingOutcomes(outcomes, picks).length} of ${outcomes.length} outcomes match`}</span>
        <Button variant="ghost" className="h-8 px-3 text-[13px]" onClick={onClear}>
          Clear
        </Button>
      </div>
    </Card>
  );
}

function PriceCard({ market, selected }: { market: Market; selected: Outcome | null }) {
  const [range, setRange] = useState<PriceRange>('1W');
  const [hovered, setHovered] = useState<PricePoint | null>(null);
  const now = useNow(60_000);
  const history = usePriceHistory(market.marketId);
  const tip = useTruthcoinTip();
  const outcomes = sortedOutcomes(market);
  if (outcomes.length === 0) {
    return (
      <Card className="p-4">
        <p className="text-[13px] text-ink-2">The node reports no outcome price.</p>
      </Card>
    );
  }
  const lead = selected ?? outcomes.find((o) => o.label.toLowerCase() === 'yes') ?? outcomes[outcomes.length - 1];
  const other = outcomes.length === 2 ? (outcomes.find((o) => o !== lead) ?? null) : null;
  const dimensions = market.dimensions;
  const scale = dimensions.length === 1 && dimensions[0].kind === 'scaled' ? dimensions[0] : null;
  const upper = scale !== null && lead.coordinates[0] === 1;
  const series = history.data?.series.get(lead.index) ?? [];
  const change = dayChangePoints(series, now);
  const lastTrade = history.data?.lastTradeHeight ?? null;
  const blocksAgo = lastTrade === null || tip === null ? null : Math.max(0, tip - lastTrade);
  const age = blocksAgo === null ? 'no trade yet' : `last trade ${blocksAgo} block${blocksAgo === 1 ? '' : 's'} ago`;
  const shown = hovered?.price ?? lead.price;
  const trend = (change ?? 0) >= 0 ? positive : negative;
  const headline =
    scale === null ? `${formatChance(shown)} chance` : upper ? `Expected ${formatScaleValue(scaleValue(scale, shown) ?? 0)}` : `Price ${formatChance(shown)}`;
  return (
    <Card className="flex flex-col gap-3 p-4">
      <div className="flex flex-col gap-3 sm:flex-row sm:items-start">
        <div className="flex min-w-0 flex-col gap-1">
          <span className="text-[13px] text-ink-2">{lead.label}</span>
          <div className="flex flex-wrap items-end gap-2">
            <span className="text-[24px] leading-7 font-semibold">{headline}</span>
            {hovered === null && change !== null && Math.abs(change) >= 1 && (
              <span className="pb-0.5 text-[13px]" style={{ color: trend }}>{`${formatChange(change)} today`}</span>
            )}
          </div>
          <span className="text-[12px] text-ink-2">{other ? `${other.label} ${formatChance(other.price)}  ·  ${age}` : age}</span>
        </div>
        <div className="overflow-x-auto sm:ml-auto">
          <Segments
            label="Chart range"
            value={range}
            onChange={(next) => {
              setRange(next);
              setHovered(null);
            }}
            items={priceRanges.map((r) => ({ value: r, label: r }))}
          />
        </div>
      </div>
      <PriceChart
        key={range}
        points={priceSteps(series, range, now)}
        color={trend}
        formatPrice={upper && scale ? (price) => formatScaleValue(scaleValue(scale, price) ?? 0) : undefined}
        onHover={setHovered}
      />
      {history.error && <p className="text-[12px] text-ink-2">{`Could not load the price history: ${errorText(history.error)}`}</p>}
    </Card>
  );
}

function OutcomeAction({ outcome, selected, onSelect }: { outcome: Outcome; selected: Outcome | null; onSelect: (o: Outcome) => void }) {
  if (selected?.index === outcome.index) {
    return (
      <div className="w-[88px] shrink-0">
        <StatusCell tone="success" label="Selected" />
      </div>
    );
  }
  return (
    <div className="flex w-[88px] shrink-0 justify-end">
      <RowMenu label={`${outcome.label} menu`} items={[{ label: 'Trade', onSelect: () => onSelect(outcome) }]} />
    </div>
  );
}

function OutcomePricesCard({
  market,
  picks,
  selected,
  onSelect,
}: {
  market: Market;
  picks: (number | null)[];
  selected: Outcome | null;
  onSelect: (o: Outcome) => void;
}) {
  const questions = marketQuestions(market);
  const outcomes = sortedOutcomes(market);
  const subtitle = 'A share pays 1 sat if its outcome wins, so its price is the chance.';
  if (questions.length > 0) {
    const shown = matchingOutcomes(outcomes, picks);
    const hidden = outcomes.length - shown.length;
    return (
      <Card className="flex flex-col gap-3 p-4">
        <CardHead title="Outcome prices" subtitle={subtitle} />
        <div className="overflow-x-auto">
          <table className="w-full min-w-[520px] text-[13px]">
            <thead>
              <tr className="text-left text-[12px] text-ink-2">
                {questions.map((q) => (
                  <th key={q.name} className="truncate pr-3 pb-2 font-normal">
                    {q.name}
                  </th>
                ))}
                <th className="pr-3 pb-2 font-normal">Price</th>
                <th className="pr-3 pb-2 font-normal">Volume</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {shown.map((o) => (
                <tr key={o.index}>
                  {questions.map((q, i) => (
                    <td key={q.name} className="py-1.5 pr-3">
                      {q.options[o.coordinates[i]]}
                    </td>
                  ))}
                  <td className="py-1.5 pr-3 font-semibold text-positive">{formatChance(o.price)}</td>
                  <td className="py-1.5 pr-3">{sats(o.volumeSats)}</td>
                  <td className="py-1.5">
                    <OutcomeAction outcome={o} selected={selected} onSelect={onSelect} />
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {hidden > 0 && <p className="text-[12px] text-ink-2">{`${hidden} outcome${hidden === 1 ? '' : 's'} hidden by your picks.`}</p>}
      </Card>
    );
  }
  return (
    <Card className="flex flex-col gap-3 p-4">
      <CardHead title="Outcome prices" subtitle={subtitle} />
      <div className="flex flex-col gap-3">
        {outcomes.map((o) => (
          <div key={o.index} className="flex items-center gap-3 text-[13px]">
            <div className="flex min-w-0 flex-1 flex-col gap-1.5 sm:flex-row sm:items-center sm:gap-3">
              <span className="truncate sm:w-[160px] sm:shrink-0 sm:text-[14px]">{o.label}</span>
              <div className="h-1.5 min-w-0 flex-1 rounded-small bg-sunken">
                <div className="h-full rounded-small bg-positive" style={{ width: `${Math.min(Math.max(o.price, 0), 1) * 100}%` }} />
              </div>
            </div>
            <span className="w-[52px] shrink-0 text-right">{formatChance(o.price)}</span>
            <span className="hidden w-[110px] shrink-0 text-[12px] text-ink-2 sm:block">{`${formatVolume(o.volumeSats)} vol`}</span>
            <OutcomeAction outcome={o} selected={selected} onSelect={onSelect} />
          </div>
        ))}
      </div>
    </Card>
  );
}

function MarketTabs({ market, addresses, addressError }: { market: Market; addresses: string[] | undefined; addressError: Error | null }) {
  const [tab, setTab] = useState<'rules' | 'holders'>('rules');
  return (
    <div className="flex flex-col gap-3">
      <Segments
        label="Market sections"
        value={tab}
        onChange={setTab}
        items={[
          { value: 'rules', label: 'Rules' },
          { value: 'holders', label: 'Your position' },
        ]}
      />
      {tab === 'rules' ? (
        <Card className="flex flex-col gap-3 p-4">
          <CardHead title="Rules" subtitle="The Truthcoin oracle vote settles the market." />
          <p className="text-[13px] break-words whitespace-pre-wrap">{market.description || 'The creator gave no rules.'}</p>
          {market.resolutionSummary !== null && <div className="rounded-control bg-chip px-3 py-2 text-[13px]"><span className="font-semibold">Resolved</span> {market.resolutionSummary}</div>}
        </Card>
      ) : (
        <HoldersCard market={market} addresses={addresses} addressError={addressError} />
      )}
    </div>
  );
}

function HoldersCard({ market, addresses, addressError }: { market: Market; addresses: string[] | undefined; addressError: Error | null }) {
  const positions = usePositions(addresses, market.marketId);
  const rows = positions.data?.positions ?? [];
  const error = addressError
    ? `Failed to read the wallet addresses: ${errorText(addressError)}`
    : positions.error
      ? `Failed to load the positions: ${errorText(positions.error)}`
      : null;
  return (
    <Card className="flex flex-col gap-3 p-4">
      <CardHead
        title="Your positions in this market"
        subtitle={positions.data && rows.length === 0 ? 'This wallet holds no share of this market.' : undefined}
      />
      <InlineError>{error}</InlineError>
      {rows.length > 0 && (
        <div className="overflow-x-auto">
          <table className="w-full min-w-[600px] text-left text-[13px]">
            <thead>
              <tr className="text-[12px] text-ink-2">
                {['Address', 'Outcome', 'Shares', 'Average price', 'Value', 'Profit'].map((h) => (
                  <th key={h} className="pr-3 pb-2 font-normal">
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map(({ address, position }) => (
                <tr key={`${address}:${position.outcomeIndex}`}>
                  <td className="py-1.5 pr-3 font-mono" title={address}>
                    {shortAddress(address, 8, 4)}
                  </td>
                  <td className="py-1.5 pr-3">{position.outcomeName}</td>
                  <td className="py-1.5 pr-3">{position.shares}</td>
                  <td className="py-1.5 pr-3">{formatChance(position.avgPurchasePrice)}</td>
                  <td className="py-1.5 pr-3">{sats(Math.round(position.currentValue))}</td>
                  <td className="py-1.5 pr-3" style={{ color: position.unrealizedPnl >= 0 ? positive : negative }}>
                    {pnlText(position)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </Card>
  );
}

function SummaryBox({ rows }: { rows: [string, string][] }) {
  return (
    <DetailGroup>
      {rows.map(([label, value]) => (
        <DetailLine key={label} label={label} value={value} />
      ))}
    </DetailGroup>
  );
}

function txidOf(json: string): string | null {
  const txid = (JSON.parse(json) as { txid?: unknown }).txid;
  return typeof txid === 'string' ? txid : null;
}

function TradePanel({
  market,
  selected,
  picks,
  onSelect,
  addresses,
}: {
  market: Market;
  selected: Outcome | null;
  picks: (number | null)[];
  onSelect: (o: Outcome) => void;
  addresses: string[];
}) {
  const [mode, setMode] = useState<'buy' | 'sell'>('buy');
  if (market.state !== 'trading') {
    return (
      <Card className="flex flex-col gap-2 p-4">
        <h2 className="text-[15px] font-semibold">Trading closed</h2>
        <p className="text-[13px] text-ink-2">{`The market state is ${stateNames[market.state]}.`}</p>
      </Card>
    );
  }
  return (
    <Card className="flex flex-col gap-3 p-4">
      <Segments
        label="Trade"
        expand
        value={mode}
        onChange={setMode}
        items={[
          { value: 'buy', label: 'Buy' },
          { value: 'sell', label: 'Sell' },
        ]}
      />
      {marketQuestions(market).length > 0 ? (
        <PickedOutcome market={market} picks={picks} selected={selected} />
      ) : (
        <OutcomeSelector market={market} selected={selected} onSelect={onSelect} />
      )}
      {mode === 'buy' ? (
        <BuyFields key={selected?.index ?? -1} market={market} outcome={selected} />
      ) : (
        <SellFields key={selected?.index ?? -1} market={market} outcome={selected} addresses={addresses} />
      )}
    </Card>
  );
}

function OutcomeSelector({ market, selected, onSelect }: { market: Market; selected: Outcome | null; onSelect: (o: Outcome) => void }) {
  const outcomes = sortedOutcomes(market);
  const pick = (index: number) => {
    const outcome = outcomes.find((o) => o.index === index);
    if (outcome) {
      onSelect(outcome);
    }
  };
  if (outcomes.length === 2) {
    return (
      <Segments
        label="Outcome"
        expand
        value={selected?.index ?? null}
        onChange={pick}
        items={yesFirst(outcomes).map((o) => ({ value: o.index, label: `${o.label} ${formatChance(o.price)}` }))}
      />
    );
  }
  return (
    <div className="flex flex-col gap-1">
      <span className="text-[12px] text-ink-2">Outcome</span>
      <Select
        label="Outcome"
        value={selected ? `${selected.index}` : ''}
        options={outcomes.map((o) => ({ value: `${o.index}`, label: `${o.label}  ${formatChance(o.price)}` }))}
        onChange={(value) => pick(Number(value))}
      />
      <span className="text-[12px] text-ink-2">{`Chance ${selected ? formatChance(selected.price) : '—'}`}</span>
    </div>
  );
}

function PickedOutcome({ market, picks, selected }: { market: Market; picks: (number | null)[]; selected: Outcome | null }) {
  const questions = marketQuestions(market);
  return (
    <div className="flex flex-col gap-2 text-[13px]">
      <span className="text-[12px] text-ink-2">Outcome</span>
      {questions.map((q, i) => {
        const pick = picks[i];
        return (
          <div key={q.name} className="flex gap-2">
            <span className="flex-1 text-ink-2">{q.name}</span>
            {pick === null || pick === undefined ? <span className="text-ink-2">Not picked</span> : <span className="font-semibold">{q.options[pick]}</span>}
          </div>
        );
      })}
      {selected ? (
        <div className="flex gap-2">
          <span className="flex-1 text-ink-2">Price</span>
          <span className="font-semibold text-positive">{formatChance(selected.price)}</span>
        </div>
      ) : (
        <span className="text-[12px] text-ink-2">{'Pick an answer for each question in "Pick your outcome", or press Trade on a row.'}</span>
      )}
    </div>
  );
}

function BuyFields({ market, outcome }: { market: Market; outcome: Outcome | null }) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const balance = useTruthcoinBalance();
  const [text, setText] = useState('');
  const [confirming, setConfirming] = useState(false);
  const [txid, setTxid] = useState<string | null>(null);
  const shares = parseCount(text);
  const quote = useBuyQuote(market.marketId, outcome?.index ?? null, shares);
  const preview = shares > 0 && outcome ? (quote.data ?? null) : null;
  const balanceSats = Number(balance.data?.confirmedSats ?? 0n);
  const costsTooMuch = preview !== null && balance.data !== undefined && preview.totalCostSats + tradeMinerFeeSats > balanceSats;
  const profit = preview ? preview.shares - preview.totalCostSats - tradeMinerFeeSats : 0;
  const label = outcome ? `Buy ${outcome.label}` : 'Buy';
  return (
    <>
      <div className="flex text-[12px] text-ink-2">
        <span className="flex-1">Shares</span>
        <span>{`balance ${formatCoin(balanceSats)}`}</span>
      </div>
      <TextInput aria-label="Shares to buy" placeholder="Shares to buy" inputMode="numeric" value={text} onChange={(e) => setText(e.target.value)} />
      <Segments
        label="Add shares"
        expand
        value={null}
        onChange={(more: number) => setText(`${shares + more}`)}
        items={[
          { value: 100, label: '+100' },
          { value: 1000, label: '+1,000' },
          { value: 10000, label: '+10,000' },
        ]}
      />
      <InlineError>{shares > 0 && quote.error ? errorText(quote.error) : null}</InlineError>
      {costsTooMuch && <WarningAlert>The total cost and the miner fee are above the wallet balance.</WarningAlert>}
      {preview && (
        <>
          <SummaryBox
            rows={[
              ['Average price', formatChance(averagePrice(preview))],
              ['Trading fee', sats(preview.feeSats)],
              ['Total cost', sats(preview.totalCostSats)],
              ['Miner fee', `from ${sats(tradeMinerFeeSats)}`],
              ['Chance after trade', formatChance(preview.newPrice)],
            ]}
          />
          <div className="flex items-center gap-3 rounded-control p-3" style={{ background: `color-mix(in srgb, ${positive} 10%, transparent)` }}>
            <span className="flex-1 text-[13px] text-ink-2">{outcome ? `Payout if ${outcome.label} wins` : 'Payout if you are right'}</span>
            <div className="flex flex-col items-end">
              <span className="text-[16px] font-semibold text-positive">{sats(preview.shares)}</span>
              {profit > 0 && <span className="text-[12px] text-ink-2">{`+${sats(profit)} profit after fees`}</span>}
            </div>
          </div>
        </>
      )}
      <Button className="w-full" disabled={!preview || costsTooMuch} onClick={() => setConfirming(true)}>
        {label}
      </Button>
      <SentNote text="Bought shares." txid={txid} />
      <p className="text-[12px] text-ink-2">The price moves with the size of the trade. A buy fails past 2% above the quote.</p>
      {confirming && preview && outcome && (
        <ConfirmDialog
          title={label}
          action="Buy"
          rows={[
            ['Market', market.title],
            ['Shares', `${preview.shares}`],
            ['Total cost', sats(preview.totalCostSats)],
            ['Most you pay', sats(buyLimitSats(preview.totalCostSats))],
            ['Miner fee', `from ${sats(tradeMinerFeeSats)}`],
            [`Payout if ${outcome.label} wins`, sats(preview.shares)],
          ]}
          onClose={() => setConfirming(false)}
          run={async (options) => {
            const response = await client.marketBuy(
              {
                marketId: market.marketId,
                outcomeIndex: outcome.index,
                sharesAmount: preview.shares,
                maxCost: BigInt(buyLimitSats(preview.totalCostSats)),
              },
              options,
            );
            setTxid(txidOf(response.resultJson));
            setText('');
            await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
          }}
        />
      )}
    </>
  );
}

function SellFields({ market, outcome, addresses }: { market: Market; outcome: Outcome | null; addresses: string[] }) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const [seller, setSeller] = useState<string | null>(null);
  const [text, setText] = useState('');
  const [confirming, setConfirming] = useState(false);
  const [txid, setTxid] = useState<string | null>(null);
  const positions = usePositions(addresses, market.marketId);
  const holders = (positions.data?.positions ?? []).filter((p) => p.position.outcomeIndex === outcome?.index);
  const largest = [...holders].sort((a, b) => b.position.shares - a.position.shares)[0]?.address ?? null;
  const sellerAddress = seller !== null && addresses.includes(seller) ? seller : (largest ?? addresses[0] ?? '');
  const held = holders.find((p) => p.address === sellerAddress)?.position.shares ?? 0;
  const shares = parseCount(text);
  const quote = useSellQuote(market.marketId, outcome?.index ?? null, shares, sellerAddress);
  const preview = shares > 0 && outcome ? (quote.data ?? null) : null;
  const tooMany = shares > held;
  const label = outcome ? `Sell ${outcome.label}` : 'Sell';
  return (
    <>
      {addresses.length === 0 ? (
        <p className="text-[13px]">The wallet reports no address.</p>
      ) : (
        addresses.length > 1 && (
          <div className="flex flex-col gap-1">
            <FieldLabel htmlFor="truthcoin-seller">Sell from</FieldLabel>
            <select
              id="truthcoin-seller"
              value={sellerAddress}
              onChange={(e) => {
                setSeller(e.target.value);
                setText('');
              }}
              className="h-9 w-full rounded-control border border-line bg-surface px-2 font-mono text-[16px] text-ink sm:text-[13px]"
            >
              {addresses.map((a) => (
                <option key={a} value={a}>
                  {a}
                </option>
              ))}
            </select>
          </div>
        )
      )}
      <div className="flex text-[12px] text-ink-2">
        <span className="flex-1">Shares</span>
        <span>{`you hold ${held}`}</span>
      </div>
      <div className="flex gap-2">
        <TextInput
          aria-label="Shares to sell"
          placeholder="Shares to sell"
          inputMode="numeric"
          value={text}
          onChange={(e) => setText(e.target.value)}
          className="min-w-0 flex-1"
        />
        <Button variant="secondary" className="h-10" disabled={held <= 0} onClick={() => setText(`${held}`)}>
          Max
        </Button>
      </div>
      <InlineError>{shares > 0 && quote.error ? errorText(quote.error) : null}</InlineError>
      {shares > 0 && tooMany && <WarningAlert>You hold fewer shares than the sell asks for.</WarningAlert>}
      {preview && (
        <SummaryBox
          rows={[
            ['Trading fee', sats(preview.feeSats)],
            ['You receive', sats(preview.netProceedsSats)],
            ['Miner fee', `from ${sats(tradeMinerFeeSats)}`],
            ['Chance after trade', formatChance(preview.newPrice)],
          ]}
        />
      )}
      <Button className="w-full" disabled={!preview || tooMany} onClick={() => setConfirming(true)}>
        {label}
      </Button>
      <SentNote text="Sold shares." txid={txid} />
      {confirming && preview && outcome && (
        <ConfirmDialog
          title={label}
          action="Sell"
          rows={[
            ['Market', market.title],
            ['Shares', `${shares}`],
            ['You receive', sats(preview.netProceedsSats)],
            ['Least you receive', sats(sellFloorSats(preview.netProceedsSats))],
            ['Miner fee', `from ${sats(tradeMinerFeeSats)}`],
          ]}
          onClose={() => setConfirming(false)}
          run={async (options) => {
            const response = await client.marketSell(
              {
                marketId: market.marketId,
                outcomeIndex: outcome.index,
                sharesAmount: BigInt(shares),
                sellerAddress,
                minProceeds: BigInt(sellFloorSats(preview.netProceedsSats)),
              },
              options,
            );
            setTxid(txidOf(response.resultJson));
            setText('');
            await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
          }}
        />
      )}
    </>
  );
}

function AddLiquidityDialog({ market, onClose }: { market: Market; onClose: () => void }) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const [text, setText] = useState('');
  const [step, setStep] = useState<'amount' | 'confirm'>('amount');
  const amount = parseCount(text);
  if (step === 'confirm') {
    return (
      <ConfirmDialog
        title="Add liquidity"
        action="Add liquidity"
        rows={[
          ['Market', market.title],
          ['Amount', sats(amount)],
          ['Liquidity now', formatCoin(market.liquiditySats)],
        ]}
        onClose={onClose}
        run={async (options) => {
          await client.marketAmplifyBeta({ marketId: market.marketId, amountSats: BigInt(amount) }, options);
          await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
        }}
      />
    );
  }
  return (
    <Dialog title="Add liquidity" onClose={onClose} onSubmit={() => amount > 0 && setStep('confirm')} className="w-[480px]">
      <p className="text-[13px] text-ink-2">More liquidity moves the price less per trade. The subsidy goes to the market treasury.</p>
      <div>
        <FieldLabel htmlFor="truthcoin-liquidity">Amount (sats)</FieldLabel>
        <TextInput id="truthcoin-liquidity" inputMode="numeric" placeholder="50000" value={text} onChange={(e) => setText(e.target.value)} autoFocus />
      </div>
      <DetailGroup>
        <DetailLine label="Liquidity now" value={formatCoin(market.liquiditySats)} />
      </DetailGroup>
      <Button type="submit" className="w-full" disabled={amount <= 0}>
        Add liquidity
      </Button>
    </Dialog>
  );
}
