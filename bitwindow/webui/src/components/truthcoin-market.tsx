'use client';

import { useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Fields, Select } from '@/components/modern/field';
import { ListCard, MenuButton, Panel, ToolPage } from '@/components/modern/page';
import {
  BigValue,
  Button,
  Card,
  CardError,
  ChoiceRow,
  Empty,
  FormError,
  GroupTitle,
  Link,
  Note,
  PillTabs,
  Row,
  SkeletonRows,
  ValueRow,
} from '@/components/modern/parts';
import { Choices, TradeConfirm, CountField, GreyText, MessageCard, noValue } from '@/components/modern/trade';
import { useNotifyTx } from '@/components/notifications';
import { PriceChart } from '@/components/truthcoin-chart';
import { useTruthcoinOpen } from '@/components/truthcoin-more';
import { marketScale, useCoinText } from '@/components/truthcoin-parts';
import { copyText, cx } from '@/components/ui';
import { formatClock, formatDay, formatSubunits, shortAddress, shortId } from '@/lib/format';
import { useNow } from '@/lib/network-queries';
import { usePhone } from '@/lib/phone';
import { useNetwork } from '@/lib/queries';
import {
  type AddressPosition,
  averagePrice,
  buyLimitSats,
  dayChangePoints,
  defaultOutcome,
  formatChance,
  formatChange,
  formatCount,
  formatScaleValue,
  type Market,
  marketQuestions,
  matchingOutcomes,
  type Outcome,
  type PricePoint,
  type PriceRange,
  parseCount,
  pickedOutcome,
  pnlText,
  priceRanges,
  priceSteps,
  scaleValue,
  sellFloorSats,
  sortedOutcomes,
  stateNames,
  tradeMinerFeeSats,
  tradingFeePercent,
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

/** The way a trade panel trades. */
export type TradeMode = 'buy' | 'sell';

type Selection = { index: number | null; picks: (number | null)[] };

type MarketPanel = 'trade' | 'liquidity' | null;

/** Writes sats in the subunit of the network, such as "65 sats". */
function useSubunits(): (sats: number) => string {
  const subunit = useNetwork().ticker.subunit;
  return (sats) => formatSubunits(Math.round(sats), subunit);
}

/** The price of one share, such as "0.63 sats". */
function useSharePrice(): (price: number) => string {
  const subunit = useNetwork().ticker.subunit;
  return (price) => `${price.toFixed(2)} ${subunit}`;
}

/** A share price as a chance, or as the scale value it stands for in a scaled market. */
function priceText(market: Market, outcome: Outcome | null, price: number): string {
  const scale = marketScale(market);
  const coordinate = outcome?.coordinates[0];
  if (!scale || coordinate === undefined) {
    return formatChance(price);
  }
  const value = scaleValue(scale, coordinate === 1 ? price : 1 - price);
  return value === null ? formatChance(price) : formatScaleValue(value);
}

const afterTradeLabel = (market: Market) => (marketScale(market) ? 'Expected After Trade' : 'Chance After Trade');

function txidOf(json: string): string | null {
  const txid = (JSON.parse(json) as { txid?: unknown }).txid;
  return typeof txid === 'string' ? txid : null;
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

/** The page of one market: its price, outcomes, positions and rules, with the trade panel beside it. */
export function MarketDetail({ marketId, initialOutcome }: { marketId: string; initialOutcome: number | null }) {
  const queryClient = useQueryClient();
  const market = useMarket(marketId);
  const openPage = useTruthcoinOpen();
  const refresh = () => void queryClient.invalidateQueries({ queryKey: truthcoinKey() });
  if (market.isPending) {
    return (
      <ToolPage title="Market" onBack={() => openPage('markets')}>
        <Card>
          <SkeletonRows label="Market loads" />
        </Card>
      </ToolPage>
    );
  }
  if (!market.data) {
    return (
      <ToolPage title="Market" onBack={() => openPage('markets')}>
        <MessageCard
          text={market.error ? errorText(market.error) : 'Market not found'}
          error
          action="Try Again"
          onAction={refresh}
        />
      </ToolPage>
    );
  }
  return <MarketPage key={market.data.marketId} market={market.data} initialOutcome={initialOutcome} onRefresh={refresh} />;
}

function MarketPage({ market, initialOutcome, onRefresh }: { market: Market; initialOutcome: number | null; onRefresh: () => void }) {
  const phone = usePhone();
  const openPage = useTruthcoinOpen();
  const coin = useCoinText();
  const [selection, setSelection] = useState<Selection>(() => initialSelection(market, initialOutcome));
  const [panel, setPanel] = useState<MarketPanel>(() => (!phone || initialOutcome !== null ? 'trade' : null));
  const [mode, setMode] = useState<TradeMode>('buy');
  const [seller, setSeller] = useState<string | null>(null);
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
  const matching = matchingOutcomes(outcomes, selection.picks);
  const shown = matching.length === 2 && questions.length === 0 ? yesFirst(matching) : matching;
  const hidden = outcomes.length - shown.length;
  const sellPosition = (holder: AddressPosition) => {
    const outcome = outcomes.find((o) => o.index === holder.position.outcomeIndex);
    if (outcome) {
      select(outcome);
      setSeller(holder.address);
      setMode('sell');
      setPanel('trade');
    }
  };

  const side =
    panel === 'trade' ? (
      <TradePanel
        market={market}
        selected={selected}
        picks={selection.picks}
        onSelect={select}
        mode={mode}
        onMode={setMode}
        seller={seller}
        onSeller={setSeller}
        onClose={() => setPanel(null)}
      />
    ) : panel === 'liquidity' ? (
      <LiquidityPanel market={market} onClose={() => setPanel(null)} />
    ) : undefined;

  return (
    <ToolPage
      title={market.title}
      titleLines={3}
      onBack={() => openPage('markets')}
      actions={
        <MenuButton
          icon="menu"
          label="More Actions"
          items={[
            { label: 'Refresh', onSelect: onRefresh },
            { label: 'Trade', onSelect: () => setPanel('trade') },
            ...(canAddLiquidity ? [{ label: 'Add Liquidity', onSelect: () => setPanel('liquidity') }] : []),
          ]}
        />
      }
      panel={side}
    >
      <PriceCard market={market} selected={selected} />
      {questions.length > 0 && (
        <Card title="Pick Your Outcome" trailing={<Link label="Clear" onClick={() => setSelection({ index: null, picks: questions.map(() => null) })} />}>
          <Fields>
            {questions.map((question, i) => (
              <Select
                key={question.name}
                label={question.name}
                options={[{ value: -1, label: 'Any Answer' }, ...question.options.map((option, answer) => ({ value: answer, label: option }))]}
                selected={selection.picks[i] ?? -1}
                onChange={(answer) => setPick(i, answer === -1 ? null : answer)}
              />
            ))}
            <p className="text-[14px] text-ink-2">{`${matching.length} of ${outcomes.length} outcomes match`}</p>
          </Fields>
        </Card>
      )}
      <ListCard title="Outcomes" empty="The node reports no outcome price.">
        {[
          ...shown.map((o) => (
            <ChoiceRow
              key={o.index}
              title={o.label}
              subtitle={`Volume ${coin(o.volumeSats)}`}
              value={formatChance(o.price)}
              selected={selected?.index === o.index}
              onClick={() => {
                select(o);
                setPanel('trade');
              }}
            />
          )),
          ...(hidden > 0 ? [<GreyText key="hidden">{`${hidden} outcome${hidden === 1 ? '' : 's'} hidden by your picks.`}</GreyText>] : []),
        ]}
      </ListCard>
      <PositionsCard market={market} addresses={addresses.data} addressError={addresses.error} onSell={sellPosition} />
      <Card title="Rules">
        <p className="text-[16px] leading-[1.25] break-words whitespace-pre-wrap">{market.description || 'The creator gave no rules.'}</p>
        <GreyText>The Truthcoin oracle vote settles the market.</GreyText>
        {market.resolutionSummary !== null && (
          <>
            <GroupTitle>Resolved</GroupTitle>
            <p className="text-[16px] leading-[1.25] break-words">{market.resolutionSummary}</p>
          </>
        )}
        {canAddLiquidity && <Row icon="plus" title="Add Liquidity" onClick={() => setPanel('liquidity')} />}
      </Card>
      <FactsCard market={market} />
    </ToolPage>
  );
}

/** The price of the selected outcome, with the line of its history. */
function PriceCard({ market, selected }: { market: Market; selected: Outcome | null }) {
  const coin = useCoinText();
  const [range, setRange] = useState<PriceRange>('1W');
  const [hovered, setHovered] = useState<PricePoint | null>(null);
  const now = useNow(60_000);
  const history = usePriceHistory(market.marketId);
  const tip = useTruthcoinTip();
  const outcomes = sortedOutcomes(market);
  const lead = selected ?? outcomes.find((o) => o.label.toLowerCase() === 'yes') ?? outcomes[outcomes.length - 1];
  if (!lead) {
    return (
      <Card>
        <Empty>The node reports no outcome price.</Empty>
      </Card>
    );
  }
  const scale = lead.coordinates[0] === 1 ? marketScale(market) : null;
  const series = history.data?.series.get(lead.index) ?? [];
  const change = dayChangePoints(series, now);
  const lastTrade = history.data?.lastTradeHeight ?? null;
  const blocksAgo = lastTrade === null || tip === null ? null : Math.max(0, tip - lastTrade);
  const age = blocksAgo === null ? 'no trade yet' : `last trade ${blocksAgo} block${blocksAgo === 1 ? '' : 's'} ago`;
  const price = hovered?.price ?? lead.price;
  const at = hovered ? new Date(hovered.at) : null;
  return (
    <Card>
      <BigValue
        value={scale === null ? formatChance(price) : formatScaleValue(scaleValue(scale, price) ?? 0)}
        detail={
          <>
            {[scale === null ? lead.label : 'Expected', `Volume ${coin(market.totalVolumeSats)}`].join(' · ')}
            <br />
            {at
              ? `${formatDay(at)} ${formatClock(at)}`
              : [...(change !== null && Math.abs(change) >= 1 ? [`${formatChange(change)} today`] : []), age].join(' · ')}
          </>
        }
      />
      <PriceChart key={range} points={priceSteps(series, range, now)} color="var(--color-accent)" onHover={setHovered} />
      <div className="pt-5">
        <PillTabs
          tabs={priceRanges.map((r) => ({ id: r, label: r }))}
          selected={range}
          onChange={(next) => {
            setRange(next);
            setHovered(null);
          }}
        />
      </div>
      <CardError error={history.error ? `Could not load the price history: ${errorText(history.error)}` : null} />
    </Card>
  );
}

/** The shares that the wallet holds in this market. A tap sells them. */
function PositionsCard({
  market,
  addresses,
  addressError,
  onSell,
}: {
  market: Market;
  addresses: string[] | undefined;
  addressError: Error | null;
  onSell: (holder: AddressPosition) => void;
}) {
  const coin = useCoinText();
  const sharePrice = useSharePrice();
  const phone = usePhone();
  const positions = usePositions(addresses, market.marketId);
  const rows = positions.data?.positions ?? [];
  const error = addressError
    ? `Failed to read the wallet addresses: ${errorText(addressError)}`
    : positions.error
      ? `Failed to load the positions: ${errorText(positions.error)}`
      : null;
  return (
    <Card title="Your Positions in This Market">
      {error ? <CardError error={error} /> : positions.data && rows.length === 0 && <Empty>This wallet holds no share of this market.</Empty>}
      {rows.map((holder) => {
        const p = holder.position;
        const pnl = Math.round(p.unrealizedPnl);
        return (
          <Row
            key={`${holder.address}:${p.outcomeIndex}`}
            icon={phone ? undefined : 'coins'}
            title={`${formatCount(p.shares)} ${p.outcomeName} shares`}
            subtitle={`Average price ${sharePrice(p.avgPurchasePrice)} · ${shortAddress(holder.address, 8, 4)}`}
            subtitleLines={phone ? 2 : 1}
            trailing={
              <Profit
                value={coin(p.currentValue)}
                profit={phone ? pnlText(p) : `${pnl > 0 ? '+' : ''}${coin(pnl)} (${pnlText(p)})`}
                gain={p.unrealizedPnl >= 0}
              />
            }
            chevron
            onClick={() => onSell(holder)}
          />
        );
      })}
    </Card>
  );
}

/** A value over its profit, in green or red. */
function Profit({ value, profit, gain }: { value: string; profit: string; gain: boolean }) {
  return (
    <div className="flex shrink-0 flex-col items-end text-right">
      <div className="text-[16px] leading-[1.25] whitespace-nowrap">{value}</div>
      <div className={cx('text-[14px] leading-[1.25] whitespace-nowrap', gain ? 'text-positive' : 'text-negative')}>{profit}</div>
    </div>
  );
}

function FactsCard({ market }: { market: Market }) {
  const coin = useCoinText();
  return (
    <Card title="About This Market">
      <GreyText>A share pays 1 sat if its outcome wins, so its price is the chance.</GreyText>
      <ValueRow label="Status" value={stateNames[market.state]} />
      <ValueRow label="Outcomes" value={`${market.outcomes.length}`} />
      {market.tags.length > 0 && <ValueRow label="Topics" value={market.tags.join(', ')} />}
      <ValueRow label="Liquidity" value={coin(market.liquiditySats)} />
      <ValueRow label="Trading Fee" value={tradingFeePercent(market.tradingFee)} />
      {market.marketMaker && (
        <ValueRow
          label="Creator"
          value={shortAddress(market.marketMaker, 8, 4)}
          title={market.marketMaker}
          onClick={() => void copyText(market.marketMaker)}
        />
      )}
      <ValueRow label="Market ID" value={shortId(market.marketId, 6)} title={market.marketId} onClick={() => void copyText(market.marketId)} />
    </Card>
  );
}

type Confirm = { title: string; action: string; rows: [string, string][]; run: () => Promise<void> };

/** Buys or sells shares of the selected outcome. */
export function TradePanel({
  market,
  selected,
  picks,
  onSelect,
  mode,
  onMode,
  seller,
  onSeller,
  onClose,
}: {
  market: Market;
  selected: Outcome | null;
  /** The answer to each question of a market with questions. */
  picks: (number | null)[];
  onSelect: (outcome: Outcome) => void;
  mode: TradeMode;
  onMode: (mode: TradeMode) => void;
  /** The address that sells. Null picks the largest holder. */
  seller: string | null;
  onSeller: (address: string) => void;
  onClose: () => void;
}) {
  const [confirm, setConfirm] = useState<Confirm | null>(null);
  if (market.state !== 'trading') {
    return (
      <Panel title="Trading Closed" onClose={onClose}>
        <Empty>{`The market state is ${stateNames[market.state]}.`}</Empty>
      </Panel>
    );
  }
  if (confirm) {
    return (
      <TradeConfirm
        title={confirm.title}
        action={confirm.action}
        rows={confirm.rows}
        run={async () => {
          await confirm.run();
          setConfirm(null);
        }}
        onBack={() => setConfirm(null)}
      />
    );
  }
  const picker = <OutcomePicker market={market} selected={selected} picks={picks} onSelect={onSelect} />;
  const tabs = (
    <PillTabs
      tabs={[
        { id: 'buy', label: 'Buy' },
        { id: 'sell', label: 'Sell' },
      ]}
      selected={mode}
      onChange={onMode}
    />
  );
  return mode === 'buy' ? (
    <BuyPanel key={selected?.index ?? -1} market={market} outcome={selected} tabs={tabs} picker={picker} onConfirm={setConfirm} onClose={onClose} />
  ) : (
    <SellPanel
      key={selected?.index ?? -1}
      market={market}
      outcome={selected}
      seller={seller}
      onSeller={onSeller}
      tabs={tabs}
      picker={picker}
      onConfirm={setConfirm}
      onClose={onClose}
    />
  );
}

function BuyPanel({
  market,
  outcome,
  tabs,
  picker,
  onConfirm,
  onClose,
}: {
  market: Market;
  outcome: Outcome | null;
  tabs: ReactNode;
  picker: ReactNode;
  onConfirm: (confirm: Confirm) => void;
  onClose: () => void;
}) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const notifyTx = useNotifyTx();
  const coin = useCoinText();
  const sats = useSubunits();
  const sharePrice = useSharePrice();
  const balance = useTruthcoinBalance();
  const [text, setText] = useState('');
  const shares = parseCount(text);
  const quote = useBuyQuote(market.marketId, outcome?.index ?? null, shares);
  const preview = shares > 0 && outcome ? (quote.data ?? null) : null;
  const balanceSats = Number(balance.data?.confirmedSats ?? 0n);
  const costsTooMuch = preview !== null && balance.data !== undefined && preview.totalCostSats + tradeMinerFeeSats > balanceSats;
  const profit = preview ? preview.shares - preview.totalCostSats - tradeMinerFeeSats : 0;
  const value = (sats_: number | undefined) => (sats_ === undefined ? noValue : sats(sats_));
  const average = !preview || preview.shares === 0 ? noValue : marketScale(market) ? priceText(market, outcome, averagePrice(preview)) : sharePrice(averagePrice(preview));
  const label = outcome ? `Buy ${outcome.label}` : 'Buy';
  const buy =
    preview && outcome && !costsTooMuch
      ? () =>
          onConfirm({
            title: label,
            action: 'Buy',
            rows: [
              ['Market', market.title],
              ['Shares', `${preview.shares}`],
              ['Total Cost', sats(preview.totalCostSats)],
              ['Most You Pay', sats(buyLimitSats(preview.totalCostSats))],
              [`Payout If ${outcome.label} Wins`, sats(preview.shares)],
            ],
            run: async () => {
              const response = await client.marketBuy({
                marketId: market.marketId,
                outcomeIndex: outcome.index,
                sharesAmount: preview.shares,
                maxCost: BigInt(buyLimitSats(preview.totalCostSats)),
              });
              const txid = txidOf(response.resultJson);
              if (txid) {
                notifyTx('Bought shares', txid, 'success');
              }
              setText('');
              await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
            },
          })
      : null;
  return (
    <Panel
      title="Trade"
      onClose={onClose}
      footer={
        <>
          <FormError error={shares > 0 && quote.error ? errorText(quote.error) : null} />
          {costsTooMuch && <FormError error="The total cost is above the wallet balance." />}
          <Note>The price moves with the size of the trade. A buy fails past 2% above the quote.</Note>
          <div className="pt-2">
            <Button label={label} onClick={buy} />
          </div>
        </>
      }
    >
      {tabs}
      <CountField value={text} onChange={setText} unit="shares" label="Shares to buy" detail={`Balance ${coin(balanceSats)}`} />
      <div className="flex justify-center">
        <PillTabs<string>
          tabs={[100, 1000, 10000].map((more) => ({ id: `${more}`, label: `+${formatCount(more)}` }))}
          selected=""
          onChange={(more) => setText(formatCount(shares + Number(more)))}
        />
      </div>
      <div className="py-2">{picker}</div>
      <ValueRow label="Average Price" value={average} />
      <ValueRow label="Trading Fee" value={value(preview?.feeSats)} />
      <ValueRow label="Total Cost" value={value(preview?.totalCostSats)} />
      <ValueRow label="Most You Pay" value={preview ? sats(buyLimitSats(preview.totalCostSats)) : noValue} />
      <ValueRow label={afterTradeLabel(market)} value={preview ? priceText(market, outcome, preview.newPrice) : noValue} />
      <ValueRow label={outcome ? `Payout If ${outcome.label} Wins` : 'Payout If You Are Right'} value={value(preview?.shares)} />
      <ValueRow label="Profit" value={profit > 0 ? `+${sats(profit)}` : noValue} />
    </Panel>
  );
}

function SellPanel({
  market,
  outcome,
  seller,
  onSeller,
  tabs,
  picker,
  onConfirm,
  onClose,
}: {
  market: Market;
  outcome: Outcome | null;
  seller: string | null;
  onSeller: (address: string) => void;
  tabs: ReactNode;
  picker: ReactNode;
  onConfirm: (confirm: Confirm) => void;
  onClose: () => void;
}) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const notifyTx = useNotifyTx();
  const sats = useSubunits();
  const addressesQuery = useWalletAddresses();
  const addresses = addressesQuery.data ?? [];
  const [text, setText] = useState('');
  const positions = usePositions(addressesQuery.data, market.marketId);
  const holders = (positions.data?.positions ?? []).filter((p) => p.position.outcomeIndex === outcome?.index);
  const largest = [...holders].sort((a, b) => b.position.shares - a.position.shares)[0]?.address ?? null;
  const sellerAddress = seller !== null && addresses.includes(seller) ? seller : (largest ?? addresses[0] ?? '');
  const held = holders.find((p) => p.address === sellerAddress)?.position.shares ?? 0;
  const shares = parseCount(text);
  const quote = useSellQuote(market.marketId, outcome?.index ?? null, shares, sellerAddress);
  const preview = shares > 0 && outcome ? (quote.data ?? null) : null;
  const tooMany = shares > held;
  const label = outcome ? `Sell ${outcome.label}` : 'Sell';
  const positionsError = addressesQuery.error
    ? `Failed to read the wallet addresses: ${errorText(addressesQuery.error)}`
    : positions.error
      ? `Failed to load the positions: ${errorText(positions.error)}`
      : null;
  const sell =
    preview && outcome && !tooMany
      ? () =>
          onConfirm({
            title: label,
            action: 'Sell',
            rows: [
              ['Market', market.title],
              ['Shares', `${shares}`],
              ['You Receive', sats(preview.netProceedsSats)],
              ['Least You Receive', sats(sellFloorSats(preview.netProceedsSats))],
            ],
            run: async () => {
              const response = await client.marketSell({
                marketId: market.marketId,
                outcomeIndex: outcome.index,
                sharesAmount: BigInt(shares),
                sellerAddress,
                minProceeds: BigInt(sellFloorSats(preview.netProceedsSats)),
              });
              const txid = txidOf(response.resultJson);
              if (txid) {
                notifyTx('Sold shares', txid, 'success');
              }
              setText('');
              await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
            },
          })
      : null;
  return (
    <Panel
      title="Trade"
      onClose={onClose}
      footer={
        <>
          <FormError
            error={
              positionsError ??
              (addressesQuery.isSuccess && addresses.length === 0
                ? 'The wallet reports no address.'
                : shares > 0 && tooMany
                  ? 'You hold fewer shares than the sell asks for.'
                  : null)
            }
          />
          <FormError error={shares > 0 && quote.error ? errorText(quote.error) : null} />
          <Button label={label} onClick={sell} />
        </>
      }
    >
      {tabs}
      <CountField
        value={text}
        onChange={setText}
        unit="shares"
        label="Shares to sell"
        detail={`You hold ${formatCount(held)} shares`}
        onMax={held > 0 ? () => setText(formatCount(held)) : null}
      />
      {picker}
      {addresses.length > 1 && (
        <div className="pt-2">
          <Select
            label="Sell From"
            options={addresses.map((a) => ({ value: a, label: shortAddress(a, 8, 4) }))}
            selected={sellerAddress}
            onChange={(address) => {
              onSeller(address);
              setText('');
            }}
          />
        </div>
      )}
      <div className="pt-2">
        <ValueRow label="Trading Fee" value={preview ? sats(preview.feeSats) : noValue} />
        <ValueRow label="You Receive" value={preview ? sats(preview.netProceedsSats) : noValue} />
        <ValueRow label="Least You Receive" value={preview ? sats(sellFloorSats(preview.netProceedsSats)) : noValue} />
        <ValueRow label={afterTradeLabel(market)} value={preview ? priceText(market, outcome, preview.newPrice) : noValue} />
      </div>
    </Panel>
  );
}

/** The outcome to trade: two boxes, a menu for more outcomes, or the picked answer of each question. */
function OutcomePicker({
  market,
  selected,
  picks,
  onSelect,
}: {
  market: Market;
  selected: Outcome | null;
  picks: (number | null)[];
  onSelect: (outcome: Outcome) => void;
}) {
  const outcomes = sortedOutcomes(market);
  const questions = marketQuestions(market);
  const pick = (index: number) => {
    const outcome = outcomes.find((o) => o.index === index);
    if (outcome) {
      onSelect(outcome);
    }
  };
  if (questions.length > 0) {
    return (
      <div>
        {questions.map((q, i) => {
          const answer = picks[i];
          return <ValueRow key={q.name} label={q.name} value={answer === null || answer === undefined ? 'Not picked' : q.options[answer]} />;
        })}
        {selected ? <ValueRow label="Price" value={formatChance(selected.price)} /> : <GreyText>Pick an answer for each question.</GreyText>}
      </div>
    );
  }
  if (outcomes.length === 2) {
    return (
      <Choices
        choices={yesFirst(outcomes).map((o) => ({ value: o.index, label: o.label, detail: formatChance(o.price) }))}
        selected={selected?.index ?? null}
        onChange={pick}
      />
    );
  }
  return (
    <Select
      label="Outcome"
      options={outcomes.map((o) => ({ value: o.index, label: `${o.label} ${formatChance(o.price)}` }))}
      selected={selected?.index ?? null}
      onChange={pick}
    />
  );
}

/** Adds liquidity to a market that this wallet created. */
function LiquidityPanel({ market, onClose }: { market: Market; onClose: () => void }) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const notifyTx = useNotifyTx();
  const coin = useCoinText();
  const subunit = useNetwork().ticker.subunit;
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const amount = parseCount(text);
  const add = async () => {
    setBusy(true);
    setError(null);
    try {
      const { txid } = await client.marketAmplifyBeta({ marketId: market.marketId, amountSats: BigInt(amount) });
      notifyTx('Liquidity added', txid, 'success');
      await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
      onClose();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };
  return (
    <Panel
      title="Add Liquidity"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Add Liquidity" loading={busy} onClick={amount > 0 ? () => void add() : null} />
        </>
      }
    >
      <CountField value={text} onChange={setText} unit={subunit} label="Amount" detail={`Liquidity now ${coin(market.liquiditySats)}`} />
      <GreyText>More liquidity moves the price less per trade. The subsidy goes to the market treasury.</GreyText>
    </Panel>
  );
}
