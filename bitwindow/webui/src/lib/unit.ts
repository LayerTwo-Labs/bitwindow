'use client';

import { useSyncExternalStore } from 'react';
import { coinInputText, groupThousands, parseCoin } from '@/lib/format';
import { useNetwork } from '@/lib/queries';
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

const coin = 100_000_000n;

function toBig(sats: bigint | number): bigint {
  return typeof sats === 'bigint' ? sats : BigInt(Math.round(sats));
}

function coinNumber(sats: bigint | number): string {
  const value = toBig(sats);
  const abs = value < 0n ? -value : value;
  const fraction = (abs % coin).toString().padStart(8, '0');
  return `${value < 0n ? '-' : ''}${abs / coin}.${fraction.slice(0, 4)},${fraction.slice(4)}`;
}

function amountNumber(sats: bigint | number, unit: CoinUnit): string {
  return unit === 'coin' ? coinNumber(sats) : groupThousands(sats);
}

/** "1.5000,0000 ECX" or "150 000 000 szats". */
export function formatAmount(sats: bigint | number, unit: CoinUnit, ticker: Ticker): string {
  return `${amountNumber(sats, unit)} ${unitSymbol(unit, ticker)}`;
}

/** The only way to write an amount: in the unit of the app, or, by name, in a fixed unit. */
export type Money = {
  readonly ticker: Ticker;
  readonly unit: CoinUnit;
  /** The symbol of the unit of the app, such as "ECX" or "szats". */
  readonly symbol: string;
  /** "1.5000,0000 ECX" or "150 000 000 szats". */
  coin(sats: bigint | number): string;
  /** coin without the symbol, for a value with the symbol under it. */
  bare(sats: bigint | number): string;
  /** bare with "+" before a gain. */
  signed(sats: bigint | number): string;
  /** The amount in the other unit. */
  other(sats: bigint | number): string;
  /** Always in the coin, such as "1.5000,0000 ECX", for the places that Flutter keeps in the coin. */
  fixedCoin(sats: bigint | number): string;
  /** Always in the subunit, such as "1 500 szats", for the places that Flutter keeps in the subunit. */
  subunits(sats: bigint | number): string;
};

export function moneyOf(unit: CoinUnit, ticker: Ticker): Money {
  return {
    ticker,
    unit,
    symbol: unitSymbol(unit, ticker),
    coin: (sats) => formatAmount(sats, unit, ticker),
    bare: (sats) => amountNumber(sats, unit),
    signed: (sats) => `${toBig(sats) > 0n ? '+' : ''}${amountNumber(sats, unit)}`,
    other: (sats) => formatAmount(sats, otherUnit(unit), ticker),
    fixedCoin: (sats) => formatAmount(sats, 'coin', ticker),
    subunits: (sats) => formatAmount(sats, 'subunit', ticker),
  };
}

/** Amounts of ticker in the unit of the app. */
export function useMoneyOf(ticker: Ticker): Money {
  return moneyOf(useCoinUnit(), ticker);
}

/** Amounts of the active network in the unit of the app. */
export function useMoney(): Money {
  return useMoneyOf(useNetwork().ticker);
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
