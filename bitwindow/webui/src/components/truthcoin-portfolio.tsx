'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import { Amount, BigValue, Button, Card, Empty, RoundButton, Row, SkeletonRows, ValueRow } from '@/components/modern/parts';
import { MessageCard } from '@/components/modern/trade';
import { ImportKeyPanel } from '@/components/truthcoin-import-key';
import { type TradeMode, TradePanel } from '@/components/truthcoin-market';
import { copyText } from '@/components/ui';
import { formatSubunits } from '@/lib/format';
import { useNetwork } from '@/lib/queries';
import {
  type AddressPosition,
  formatCount,
  maxPayoutSats,
  type Outcome,
  sortedOutcomes,
  stateNames,
  tradingFeePercent,
  truthcoinPath,
} from '@/lib/truthcoin';
import { truthcoinKey, useMarket, useMarketDetails, useMarkets, usePositions, useWalletAddresses } from '@/lib/truthcoin-queries';

const positionId = (h: AddressPosition) => `${h.address}-${h.position.marketId}-${h.position.outcomeIndex}`;

/** Such as "3f9a1b2c…c210". */
const short = (address: string) => (address.length <= 16 ? address : `${address.slice(0, 8)}…${address.slice(-4)}`);

type PortfolioPanel = { kind: 'position'; id: string } | { kind: 'import' } | null;

/** The Portfolio page: what the shares are worth, the open positions, and the markets that the wallet created. */
export function Portfolio() {
  const router = useRouter();
  const queryClient = useQueryClient();
  const network = useNetwork();
  const subunit = network.ticker.subunit;
  const sats = (value: number) => formatSubunits(Math.round(value), subunit);
  const [panel, setPanel] = useState<PortfolioPanel>(null);
  const addresses = useWalletAddresses();
  const positions = usePositions(addresses.data);
  const markets = useMarkets();
  const { details, error: detailError, loading: detailsLoading } = useMarketDetails((markets.data ?? []).map((m) => m.marketId));
  const refresh = () => void queryClient.invalidateQueries({ queryKey: truthcoinKey() });
  const openMarket = (id: string, outcome?: number) => router.push(truthcoinPath('markets', { id, outcome }));
  const openMarkets = () => router.push(truthcoinPath('markets'));
  const wallet = addresses.data ?? [];
  const held = [...(positions.data?.positions ?? [])].sort((a, b) => b.position.currentValue - a.position.currentValue);
  const yours = (markets.data ?? []).flatMap((m) => {
    const detail = details.get(m.marketId);
    return detail && wallet.includes(detail.marketMaker) ? [detail] : [];
  });
  const loadError = addresses.error
    ? `Failed to read the wallet addresses: ${errorText(addresses.error)}`
    : positions.error
      ? `Failed to load the positions: ${errorText(positions.error)}`
      : null;
  const marketsError = markets.error ?? detailError;
  const loading = addresses.isPending || positions.isPending;
  const titleOf = (id: string) => details.get(id)?.title ?? markets.data?.find((m) => m.marketId === id)?.title ?? id;
  const outcomeOf = (h: AddressPosition) =>
    details.get(h.position.marketId)?.outcomes.find((o) => o.index === h.position.outcomeIndex)?.label ?? h.position.outcomeName;
  const walletText =
    wallet.length === 0 ? 'No wallet address yet' : `${short(wallet[0])} · ${wallet.length} address${wallet.length === 1 ? '' : 'es'}`;

  const selected = panel?.kind === 'position' ? held.find((h) => positionId(h) === panel.id) : undefined;
  const side =
    panel?.kind === 'import' ? (
      <ImportKeyPanel onClose={() => setPanel(null)} />
    ) : panel?.kind === 'position' ? (
      <PositionPanel
        key={panel.id}
        holder={selected ?? null}
        outcome={selected ? outcomeOf(selected) : ''}
        onShowMarket={(h) => openMarket(h.position.marketId, h.position.outcomeIndex)}
        onClose={() => setPanel(null)}
      />
    ) : undefined;

  return (
    <ToolPage title="Portfolio" onBack={() => router.push(truthcoinPath('more'))} actions={<RoundButton icon="refreshCw" label="Refresh" onClick={refresh} />} panel={side}>
      {!loadError && (
        <BigValue
          value={sats(positions.data?.totalValue ?? 0)}
          detail={`Pays at most ${sats(maxPayoutSats(held))}`}
        />
      )}
      {loadError ? (
        <MessageCard text={loadError} error action="Try Again" onAction={refresh} />
      ) : held.length === 0 && !loading ? (
        <MessageCard text="You hold no share yet" action="Open the Markets" onAction={openMarkets} />
      ) : (
        <ListCard title="Open Positions" loading={loading ? 'Positions load' : null} empty="">
          {held.map((h) => {
            return (
              <Row
                key={positionId(h)}
                icon="scale"
                title={titleOf(h.position.marketId)}
                subtitle={`${outcomeOf(h)} · ${formatCount(h.position.shares)} shares`}
                trailing={<Amount value={formatCount(Math.round(h.position.currentValue))} detail={subunit} />}
                chevron
                onClick={() => setPanel({ kind: 'position', id: positionId(h) })}
              />
            );
          })}
        </ListCard>
      )}
      <ListCard
        title="Your Markets"
        error={marketsError ? errorText(marketsError) : null}
        empty={markets.isPending || detailsLoading || marketsError ? '' : 'You created no market yet'}
      >
        {yours.map((m) => (
          <Row
            key={m.marketId}
            icon="scale"
            title={m.title}
            subtitle={[stateNames[m.state], `${tradingFeePercent(m.tradingFee)} fee`, `Liquidity ${sats(m.liquiditySats)}`].join(' · ')}
            trailing={<Amount value={formatCount(m.totalVolumeSats)} detail={`${subunit} volume`} />}
            chevron
            onClick={() => openMarket(m.marketId)}
          />
        ))}
      </ListCard>
      <Card title="Other Actions">
        <Row icon="scatterChart" title="Markets" onClick={openMarkets} />
        <Row icon="key" title="Import Private Key" subtitle={walletText} onClick={() => setPanel({ kind: 'import' })} />
      </Card>
    </ToolPage>
  );
}

/** One position: its value, what it pays, and the way to sell it. */
function PositionPanel({
  holder,
  outcome,
  onShowMarket,
  onClose,
}: {
  holder: AddressPosition | null;
  outcome: string;
  onShowMarket: (holder: AddressPosition) => void;
  onClose: () => void;
}) {
  const subunit = useNetwork().ticker.subunit;
  const [selling, setSelling] = useState<AddressPosition | null>(null);
  if (selling) {
    return <SellPanel holder={selling} onClose={onClose} />;
  }
  if (!holder) {
    return (
      <Panel title="Your Position" onClose={onClose}>
        <Empty>This wallet holds no share of this outcome.</Empty>
      </Panel>
    );
  }
  const p = holder.position;
  return (
    <Panel
      title="Your Position"
      onClose={onClose}
      footer={
        <div className="flex flex-col gap-2">
          <Button label="Sell" onClick={() => setSelling(holder)} />
          <Button label="Show Market" secondary onClick={() => onShowMarket(holder)} />
        </div>
      }
    >
      <BigValue value={formatSubunits(Math.round(p.currentValue), subunit)} detail={`${formatCount(p.shares)} shares of ${outcome}`} />
      <ValueRow label="Price" value={`${p.currentPrice.toFixed(2)} ${subunit}`} />
      <ValueRow label="Pays If It Wins" value={formatSubunits(p.shares, subunit)} />
      <ValueRow label="Address" value={short(holder.address)} title={holder.address} onClick={() => void copyText(holder.address)} />
    </Panel>
  );
}

/** The trade panel of the market of the position, set to sell its shares. */
function SellPanel({ holder, onClose }: { holder: AddressPosition; onClose: () => void }) {
  const market = useMarket(holder.position.marketId);
  const [mode, setMode] = useState<TradeMode>('sell');
  const [seller, setSeller] = useState<string>(holder.address);
  const [index, setIndex] = useState(holder.position.outcomeIndex);
  if (!market.data) {
    return (
      <Panel title="Trade" onClose={onClose}>
        {market.isPending ? <SkeletonRows label="Market loads" /> : <Empty>{market.error ? errorText(market.error) : 'Market not found'}</Empty>}
      </Panel>
    );
  }
  const outcomes = sortedOutcomes(market.data);
  const selected: Outcome | null = outcomes.find((o) => o.index === index) ?? null;
  return (
    <TradePanel
      market={market.data}
      selected={selected}
      picks={selected ? [...selected.coordinates] : []}
      onSelect={(o) => setIndex(o.index)}
      mode={mode}
      onMode={setMode}
      seller={seller}
      onSeller={setSeller}
      onClose={onClose}
    />
  );
}
