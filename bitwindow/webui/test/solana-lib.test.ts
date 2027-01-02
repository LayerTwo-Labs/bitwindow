import { describe, expect, it } from 'vitest';
import { getBalanceBody, lamportsToSats, parseGetBalance, solanaShown } from '@/lib/solana';

describe('lamportsToSats', () => {
  it('counts 10 lamports as 1 satoshi and drops the rest', () => {
    expect(lamportsToSats(0n)).toBe(0n);
    expect(lamportsToSats(9n)).toBe(0n);
    expect(lamportsToSats(10n)).toBe(1n);
    expect(lamportsToSats(1_000_000_000n)).toBe(100_000_000n);
    expect(lamportsToSats(250_000_009n)).toBe(25_000_000n);
  });
});

describe('getBalance', () => {
  it('asks for the confirmed balance', () => {
    expect(JSON.parse(getBalanceBody('HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk'))).toEqual({
      jsonrpc: '2.0',
      id: 1,
      method: 'getBalance',
      params: ['HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk', { commitment: 'confirmed' }],
    });
  });

  it('reads the lamports of the answer', () => {
    expect(parseGetBalance('{"jsonrpc":"2.0","result":{"context":{"slot":9},"value":2500000000},"id":1}')).toBe(2_500_000_000n);
  });

  it('throws the RPC error', () => {
    expect(() => parseGetBalance('{"jsonrpc":"2.0","error":{"code":-32602,"message":"Invalid param"},"id":1}')).toThrow(
      'the Solana RPC answered -32602: Invalid param',
    );
    expect(() => parseGetBalance('{"jsonrpc":"2.0","result":{},"id":1}')).toThrow('holds no balance');
  });
});

describe('solanaShown', () => {
  const shown = { networkId: 'ecash', activeSlots: new Set([8, 9]), ownSeed: true, siteUrl: 'https://seed.example/dex/' };

  it('shows the row on eCash with slot 8 for a wallet with keys', () => {
    expect(solanaShown(shown)).toBe(true);
  });

  it('hides the row elsewhere', () => {
    expect(solanaShown({ ...shown, networkId: 'signet' })).toBe(false);
    expect(solanaShown({ ...shown, activeSlots: new Set([9]) })).toBe(false);
    expect(solanaShown({ ...shown, activeSlots: null })).toBe(false);
    expect(solanaShown({ ...shown, ownSeed: false })).toBe(false);
    expect(solanaShown({ ...shown, siteUrl: '' })).toBe(false);
  });
});
