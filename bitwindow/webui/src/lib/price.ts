import type { GetPriceResponse } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { groupThousands } from '@/lib/format';
import { compactDuration } from '@/lib/network';

/** "18.21" under one thousand, "97 001" from one thousand. */
export function usdDigits(usd: number): string {
  if (Math.abs(usd) < 1000) {
    return usd.toFixed(2);
  }
  return groupThousands(Math.round(usd));
}

/** "$18.21" under one thousand dollars, "$97 001" from one thousand. */
export function formatUsd(usd: number): string {
  return `$${usdDigits(usd)}`;
}

/** The USD value of sats at the price, such as "$93.72". Null while no price is known. */
export function usdValue(sats: bigint, price: GetPriceResponse | undefined): string | null {
  return price && price.usd > 0 ? formatUsd((Number(sats) / 1e8) * price.usd) : null;
}

/** The price pill text, such as "ECX $15.62". Null while no price is known. */
export function pricePillText(symbol: string, price: GetPriceResponse | undefined): string | null {
  return price && price.usd > 0 ? `${symbol} ${formatUsd(price.usd)}` : null;
}

/** "Bitcoin Price" on mainnet, "ECX Price" on each other network. */
export function priceTitle(symbol: string): string {
  return symbol === 'BTC' ? 'Bitcoin Price' : `${symbol} Price`;
}

/** The time of the last good read in ms, or null before it. */
function updatedAt(price: GetPriceResponse | undefined): number | null {
  const at = price?.updatedAt;
  return at ? Number(at.seconds) * 1000 + Math.floor(at.nanos / 1e6) : null;
}

/** The error of the last read: the call to bitwindowd, or the read of the price host. */
function readError(price: GetPriceResponse | undefined, callError: string | null): string | null {
  return callError ?? (price?.error ? price.error : null);
}

/** The price as a USD string. "-" when the read failed and no price is known. */
export function priceText(price: GetPriceResponse | undefined, callError: string | null): string {
  if (price === undefined || updatedAt(price) === null) {
    return readError(price, callError) === null ? 'Loading...' : '-';
  }
  return formatUsd(price.usd);
}

/** The line under the price: its age, and whether the last read failed. */
export function priceStatus(price: GetPriceResponse | undefined, callError: string | null, now: number): string {
  const last = updatedAt(price);
  const age = last === null ? '' : `${compactDuration((now - last) / 1000)} ago`;
  if (readError(price, callError) !== null) {
    return last === null ? 'Could not read the price' : `Could not read. Last updated ${age}`;
  }
  return last === null ? 'Never updated' : `Last updated ${age}`;
}
