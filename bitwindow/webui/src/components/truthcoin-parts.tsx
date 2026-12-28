'use client';

import type { Dimension, Market } from '@/lib/truthcoin';

/** The scale of a market with one scaled decision, else null. */
export function marketScale(market: Market | null | undefined): Dimension | null {
  const dimensions = market?.dimensions ?? [];
  return dimensions.length === 1 && dimensions[0].kind === 'scaled' ? dimensions[0] : null;
}
