import { describe, expect, it } from 'vitest';
import { chainIconName, chainTint, slotIconName, slotTint } from '@/lib/chain-icons';

describe('chain icons', () => {
  it('gives each known chain its icon', () => {
    expect(chainIconName('thunder')).toBe('zap');
    expect(chainIconName('bitnames')).toBe('atSign');
    expect(chainIconName('sidepot')).toBe('spade');
  });

  it('gives layers to a chain it does not know', () => {
    expect(chainIconName('')).toBe('layers');
    expect(slotIconName(200)).toBe('layers');
  });

  it('finds the chain of a slot', () => {
    expect(slotIconName(9)).toBe('zap');
    expect(slotIconName(99)).toBe('snowflake');
  });
});

describe('chainTint', () => {
  it('colours a known chain and leaves another chain in the ink colour', () => {
    expect(chainTint('thunder')).toBe('text-tint-thunder!');
    expect(slotTint(9)).toBe('text-tint-thunder!');
    expect(chainTint('other')).toBe('');
  });
});
