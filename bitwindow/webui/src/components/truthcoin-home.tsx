'use client';

import { errorText } from '@/components/l1-overview';
import { Card, CardError, Empty, Row, SectionHead, SkeletonRows, Link as TextLink } from '@/components/modern/parts';
import { Profit } from '@/components/truthcoin-market';
import { MarketLead, OtherActions } from '@/components/truthcoin-markets';
import { useAppRouter } from '@/lib/app-router';
import { formatCount, topOpenMarkets, topPositions, truthcoinPath } from '@/lib/truthcoin';
import { useMarketDetails, useMarkets, usePositions, usePriceHistories, useWalletAddresses } from '@/lib/truthcoin-queries';
import { useMoney } from '@/lib/unit';

const shownPositions = 3;
const shownMarkets = 4;

/** The Truthcoin cards of the phone Home page: the largest positions, the top open markets and the other pages. */
export function TruthcoinHomeCards() {
  const router = useAppRouter();
  const { coin, subunits } = useMoney();
  const addresses = useWalletAddresses();
  const positions = usePositions(addresses.data);
  const markets = useMarkets();
  const all = markets.data ?? [];
  const { details } = useMarketDetails(all.map((m) => m.marketId));
  const open = topOpenMarkets(all, shownMarkets);
  usePriceHistories(open.map((m) => m.marketId));
  const held = topPositions(positions.data?.positions ?? [], shownPositions);
  const titleOf = (id: string) => details.get(id)?.title ?? all.find((m) => m.marketId === id)?.title ?? id;
  const openMarket = (id: string) => router.push(truthcoinPath('markets', { id }));
  const positionsError = addresses.error
    ? `Failed to read the wallet addresses: ${errorText(addresses.error)}`
    : positions.error
      ? `Failed to load the positions: ${errorText(positions.error)}`
      : null;

  return (
    <>
      <SectionHead title="Portfolio" actions={<TextLink label="See All ›" onClick={() => router.push(truthcoinPath('portfolio'))} />} />
      <Card>
        <CardError error={positionsError} />
        {!positions.data && !positionsError ? (
          <SkeletonRows label="Positions load" />
        ) : (
          positions.data &&
          (held.length === 0 ? (
            <Empty>You hold no share yet</Empty>
          ) : (
            held.map(({ address, position: p }) => {
              const pnl = Math.round(p.unrealizedPnl);
              return (
                <Row
                  key={`${address}:${p.marketId}:${p.outcomeIndex}`}
                  icon="coins"
                  title={`${formatCount(p.shares)} ${p.outcomeName} shares`}
                  subtitle={titleOf(p.marketId)}
                  subtitleLines={2}
                  trailing={<Profit value={subunits(p.currentValue)} profit={`${pnl > 0 ? '+' : ''}${subunits(pnl)}`} gain={pnl >= 0} />}
                  chevron
                  onClick={() => openMarket(p.marketId)}
                />
              );
            })
          ))
        )}
      </Card>
      <SectionHead title="Open Markets" actions={<TextLink label="See All ›" onClick={() => router.push(truthcoinPath('markets'))} />} />
      <Card>
        <CardError error={markets.error ? `Failed to load markets: ${errorText(markets.error)}` : null} />
        {markets.isPending ? (
          <SkeletonRows label="Markets load" />
        ) : (
          markets.data &&
          (open.length === 0 ? (
            <Empty>No market yet</Empty>
          ) : (
            open.map((m) => (
              <Row
                key={m.marketId}
                icon="scale"
                title={m.title}
                titleLines={2}
                subtitle={`Volume ${coin(m.volumeSats)}`}
                trailing={<MarketLead detail={details.get(m.marketId)} />}
                chevron
                onClick={() => openMarket(m.marketId)}
              />
            ))
          ))
        )}
      </Card>
      <OtherActions votecoin onCreate={() => router.push(truthcoinPath('create'))} />
    </>
  );
}
