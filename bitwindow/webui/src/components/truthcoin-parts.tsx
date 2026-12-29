'use client';

import { useAppRouter } from '@/lib/app-router';
import { type Dimension, type Market, type TruthcoinTab, truthcoinPath } from '@/lib/truthcoin';

/** Opens a Truthcoin page. */
export function useTruthcoinOpen(): (tab: TruthcoinTab) => void {
  const router = useAppRouter();
  return (tab) => router.push(truthcoinPath(tab));
}

/** The scale of a market with one scaled decision, else null. */
export function marketScale(market: Market | null | undefined): Dimension | null {
  const dimensions = market?.dimensions ?? [];
  return dimensions.length === 1 && dimensions[0].kind === 'scaled' ? dimensions[0] : null;
}
