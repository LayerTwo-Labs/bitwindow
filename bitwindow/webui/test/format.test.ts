import { describe, expect, it } from 'vitest';
import {
  coinInputText,
  formatCoin,
  formatSignedCoin,
  formatSubunits,
  parseCoin,
  shortAddress,
  shortId,
  timeAgo,
} from '@/lib/format';

describe('format', () => {
  it('formats coins with a 4,4 split', () => {
    expect(formatCoin(150_000_000n)).toBe('1.5000,0000');
    expect(formatCoin(12_345n, 'ECX')).toBe('0.0001,2345 ECX');
    expect(formatCoin(-25_000_000n)).toBe('-0.2500,0000');
    expect(formatSignedCoin(1n)).toBe('+0.0000,0001');
    expect(formatSignedCoin(0n)).toBe('0.0000,0000');
  });

  it('groups subunits', () => {
    expect(formatSubunits(150_000_000n, 'szats')).toBe('150 000 000 szats');
    expect(formatSubunits(-1234, 'sats')).toBe('-1 234 sats');
  });

  it('parses typed amounts', () => {
    expect(parseCoin('0.25')).toBe(25_000_000n);
    expect(parseCoin(' 1 ')).toBe(100_000_000n);
    expect(parseCoin('.5')).toBe(50_000_000n);
    expect(parseCoin('1.5000,0000')).toBe(150_000_000n);
    expect(parseCoin('0.123456789')).toBeNull();
    expect(parseCoin('abc')).toBeNull();
    expect(parseCoin('')).toBeNull();
    expect(parseCoin('-1')).toBeNull();
  });

  it('writes input text back', () => {
    expect(coinInputText(25_000_000n)).toBe('0.25');
    expect(coinInputText(300_000_000n)).toBe('3');
    expect(parseCoin(coinInputText(123_456_789n))).toBe(123_456_789n);
  });

  it('shortens ids and addresses', () => {
    expect(shortId('0123456789abcdef')).toBe('0123…cdef');
    expect(shortId('abc')).toBe('abc');
    expect(shortAddress('bcrt1qs4a5vcsfq874jq3yu96p7jx4w7yspa3p89adtf')).toBe('bcrt1qs4a5…adtf');
  });

  it('tells the age', () => {
    const now = new Date('2026-12-16T12:00:00Z');
    expect(timeAgo(new Date('2026-12-16T11:59:30Z'), now)).toBe('just now');
    expect(timeAgo(new Date('2026-12-16T09:00:00Z'), now)).toBe('3 hours ago');
    expect(timeAgo(new Date('2026-12-15T12:00:00Z'), now)).toBe('1 day ago');
  });
});
