'use client';

import { useSyncExternalStore } from 'react';
import { coinInputText, formatCoin, formatSubunits, parseCoin } from '@/lib/format';
import type { Ticker } from '@/lib/ticker';

/** The unit that the app shows amounts in: the coin, such as ECX, or its subunit, such as szats. */
export type CoinUnit = 'coin' | 'subunit';

export const unitKey = 'bitwindow.unit';
const listeners = new Set<() => void>();

export function parseUnit(text: string | null): CoinUnit {
  return text === 'subunit' ? 'subunit' : 'coin';
}

export function readUnit(): CoinUnit {
  return parseUnit(window.localStorage.getItem(unitKey));
}

export function storeUnit(unit: CoinUnit): void {
  window.localStorage.setItem(unitKey, unit);
  for (const l of listeners) {
    l();
  }
}

export function subscribeUnit(listener: () => void): () => void {
  const onStorage = (e: StorageEvent) => e.key === unitKey && listener();
  listeners.add(listener);
  window.addEventListener('storage', onStorage);
  return () => {
    listeners.delete(listener);
    window.removeEventListener('storage', onStorage);
  };
}

export function otherUnit(unit: CoinUnit): CoinUnit {
  return unit === 'coin' ? 'subunit' : 'coin';
}

/** The saved unit of the app. */
export function useCoinUnit(): CoinUnit {
  return useSyncExternalStore(subscribeUnit, readUnit, () => 'coin');
}

/** "1.5000,0000 ECX" or "150 000 000 szats". */
export function formatAmount(sats: bigint | number, unit: CoinUnit, ticker: Ticker): string {
  return unit === 'coin' ? formatCoin(sats, ticker.symbol) : formatSubunits(sats, ticker.subunit);
}

export function unitSymbol(unit: CoinUnit, ticker: Ticker): string {
  return unit === 'coin' ? ticker.symbol : ticker.subunit;
}

/** Sats of an amount typed in unit, or null when the text is no amount. */
export function parseAmount(text: string, unit: CoinUnit): bigint | null {
  if (unit === 'coin') {
    return parseCoin(text);
  }
  const digits = text.trim().replace(/ /g, '');
  return /^\d{1,16}$/.test(digits) ? BigInt(digits) : null;
}

/** sats in unit as the user types it, with no zeros at the end. */
export function amountInput(sats: bigint, unit: CoinUnit): string {
  return unit === 'coin' ? coinInputText(sats) : `${sats}`;
}
