'use client';

import { Amount } from '@/components/modern/parts';
import { formatCoin } from '@/lib/format';
import { useNetwork } from '@/lib/queries';
import type { Dimension, Market } from '@/lib/truthcoin';

/** Writes sats as coins of the network, such as "0.4200,0000 ECX". */
export function useCoinText(): (sats: number) => string {
  const symbol = useNetwork().ticker.symbol;
  return (sats) => formatCoin(Math.round(sats), symbol);
}

/** The scale of a market with one scaled decision, else null. */
export function marketScale(market: Market | null | undefined): Dimension | null {
  const dimensions = market?.dimensions ?? [];
  return dimensions.length === 1 && dimensions[0].kind === 'scaled' ? dimensions[0] : null;
}

/** Sats at the end of a row, in coins of the network, with the unit under them. */
export function CoinAmount({ sats }: { sats: number }) {
  const symbol = useNetwork().ticker.symbol;
  return <Amount value={formatCoin(Math.round(sats))} detail={symbol} />;
}
