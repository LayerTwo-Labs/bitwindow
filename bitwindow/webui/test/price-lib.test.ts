import { create } from '@bufbuild/protobuf';
import { timestampFromMs } from '@bufbuild/protobuf/wkt';
import { describe, expect, it } from 'vitest';
import { GetPriceResponseSchema } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { barPrice, formatUsd, priceStatus, priceText, priceTitle } from '@/lib/price';

const now = Date.UTC(2026, 11, 18, 12, 0, 0);
const read = (usd: number, agoMs: number, error = '') =>
  create(GetPriceResponseSchema, { usd, symbol: 'ECX', updatedAt: timestampFromMs(now - agoMs), error });
const unread = (error = '') => create(GetPriceResponseSchema, { symbol: 'ECX', error });

describe('formatUsd', () => {
  it('shows cents under one thousand dollars and groups the rest', () => {
    expect(formatUsd(18.214)).toBe('$18.21');
    expect(formatUsd(999.994)).toBe('$999.99');
    expect(formatUsd(97001.4)).toBe('$97 001');
  });
});

describe('priceTitle', () => {
  it('names Bitcoin by name and the rest by symbol', () => {
    expect(priceTitle('BTC')).toBe('Bitcoin Price');
    expect(priceTitle('ECX')).toBe('ECX Price');
  });
});

describe('priceText', () => {
  it('waits for the first read, then shows the price', () => {
    expect(priceText(undefined, null)).toBe('Loading...');
    expect(priceText(unread(), null)).toBe('Loading...');
    expect(priceText(read(18.21, 0), null)).toBe('$18.21');
  });

  it('shows a dash when no price is known and the read failed', () => {
    expect(priceText(unread('offline'), null)).toBe('-');
    expect(priceText(undefined, 'Unavailable')).toBe('-');
    expect(priceText(read(18.21, 0, 'offline'), null)).toBe('$18.21');
  });
});

describe('priceStatus', () => {
  it('shows the age of the price', () => {
    expect(priceStatus(undefined, null, now)).toBe('Never updated');
    expect(priceStatus(read(18.21, 5_000), null, now)).toBe('Last updated 5s ago');
    expect(priceStatus(read(18.21, 125_000), null, now)).toBe('Last updated 2m05s ago');
  });

  it('shows a failed read', () => {
    expect(priceStatus(unread('offline'), null, now)).toBe('Could not read the price');
    expect(priceStatus(read(18.21, 5_000, 'offline'), null, now)).toBe('Could not read. Last updated 5s ago');
    expect(priceStatus(read(18.21, 5_000), 'Unavailable', now)).toBe('Could not read. Last updated 5s ago');
  });
});

describe('barPrice', () => {
  it('shows the symbol and the price once a price is known', () => {
    expect(barPrice(undefined, 'ECX')).toBeNull();
    expect(barPrice(unread(), 'ECX')).toBeNull();
    expect(barPrice(read(18.21, 0), 'ECX')).toBe('ECX $18.21');
  });
});
