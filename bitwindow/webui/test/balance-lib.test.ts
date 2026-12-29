import { describe, expect, it } from 'vitest';
import { addBalances, balanceNotes, totalSats } from '@/lib/balance';

const coin = (sats: bigint) => `${sats} sats`;

describe('balance', () => {
  const l1 = { confirmedSats: 109_992_506n, pendingSats: 5_000n, maturingSats: 0n };
  const thunder = { confirmedSats: 0n, pendingSats: 0n, maturingSats: 100_000_000n };

  it('counts the maturing and unconfirmed coins in the total of all chains', () => {
    const all = addBalances([l1, thunder]);
    expect(all).toEqual({ confirmedSats: 109_992_506n, pendingSats: 5_000n, maturingSats: 100_000_000n });
    expect(totalSats(all)).toBe(209_997_506n);
  });

  it('names the part that cannot be spent yet', () => {
    expect(balanceNotes(addBalances([l1, thunder]), coin, 'unconfirmed')).toEqual(['5000 sats unconfirmed', '100000000 sats maturing']);
    expect(balanceNotes(thunder, coin, 'pending')).toEqual(['100000000 sats maturing']);
    expect(balanceNotes({ confirmedSats: 1n, pendingSats: -3n, maturingSats: 0n }, coin, 'unconfirmed')).toEqual([]);
  });
});
