// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { beforeAll, describe, expect, it } from 'vitest';
import {
  buyQuoteJson,
  decisionVotingPeriod,
  findPowNonce,
  marketShares,
  marketTxPow,
  normalizeVote,
  priceAfter,
  sellQuoteJson,
  splitSigned,
  tradePrevBlockHash,
  txInputCount,
  txValueOutputs,
} from '@/lib/wallet/truthcoin-tx';
import { loadWalletCore, truthcoinTradeQuote } from '@/lib/wallet-core';

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

const encode = (value: unknown) => new TextEncoder().encode(JSON.stringify(value));

describe('Truthcoin trade quotes', () => {
  it('rebuilds share counts that give the market prices back', () => {
    const beta = 1_000_000;
    const prices = [0.41, 0.35, 0.24];
    const shares = marketShares(prices, beta, 0n);
    expect(shares.reduce((low, s) => (s < low ? s : low))).toBe(0n);
    prices.forEach((p, i) => {
      expect(priceAfter(shares, beta, i)).toBeCloseTo(p, 6);
    });
    expect(marketShares(prices, beta, 40n).map((s, i) => s - shares[i])).toEqual([40n, 40n, 40n]);
  });

  it('refuses an outcome with no price', () => {
    expect(() => marketShares([1, 0], 7, 0n)).toThrow();
  });

  it('quotes a buy and a sell as the node preview JSON', () => {
    const beta = 1_000_000;
    const shares = marketShares([0.5, 0.5], beta, 0n);
    const buy = JSON.parse(buyQuoteJson(truthcoinTradeQuote(shares, beta, 0.005, [{ outcomeIndex: 0, shares: 1000n }]), beta, 0, 1500n));
    expect(buy.trading_fee_sats).toBeGreaterThan(0);
    expect(buy.cost_sats - buy.trading_fee_sats).toBeGreaterThan(500);
    expect(buy.cost_sats - buy.trading_fee_sats).toBeLessThan(510);
    expect(buy.new_price).toBeGreaterThan(0.5);
    expect(buy.miner_fee_sats).toBe(1500);

    const held = marketShares([0.5, 0.5], beta, 1000n);
    const sell = JSON.parse(sellQuoteJson(truthcoinTradeQuote(held, beta, 0.005, [{ outcomeIndex: 0, shares: -1000n }]), beta, 0));
    expect(sell.net_proceeds_sats).toBe(sell.proceeds_sats - sell.trading_fee_sats);
    expect(sell.new_price).toBeLessThan(0.5);
  });

  it('reads the TX-PoW of a market', () => {
    expect(marketTxPow({ tx_pow_difficulty: 0 })).toBeUndefined();
    expect(marketTxPow({ tx_pow_hash_selector: 1, tx_pow_ordering: 2, tx_pow_difficulty: 3 })).toEqual({
      hashSelector: 1,
      ordering: 2,
      difficulty: 3,
    });
  });
});

describe('Truthcoin trade block', () => {
  const hash = new Uint8Array(32).fill(4);

  it('takes a tip at most 10 blocks below the node', () => {
    expect(tradePrevBlockHash({ height: 90, hash }, 100)).toBe(hash);
    expect(() => tradePrevBlockHash({ height: 89, hash }, 100)).toThrow('11 blocks old');
    expect(() => tradePrevBlockHash(undefined, 100)).toThrow();
  });

  it('searches nonce ranges until one fits', async () => {
    const starts: bigint[] = [];
    const nonce = await findPowNonce((start, count) => {
      starts.push(start);
      return start + count > 25n ? 25n : undefined;
    }, 10n);
    expect(nonce).toBe(25n);
    expect(starts).toEqual([0n, 10n, 20n]);
  });

  it('stops the search on abort', async () => {
    const controller = new AbortController();
    controller.abort();
    await expect(findPowNonce(() => undefined, 10n, controller.signal)).rejects.toThrow();
  });
});

describe('Truthcoin signed transactions', () => {
  const tx = {
    transaction: {
      inputs: [[{ Regular: { txid: 'aa', vout: 0 } }, 'bb'], [{ Deposit: 'cc:1' }, 'dd']],
      outputs: [
        { address: 'A', content: { Value: 900 } },
        { address: 'B', content: { MarketFunds: { amount: 5 } } },
        { address: 'C', content: { Value: 12 } },
      ],
    },
    authorizations: [],
  };

  it('counts the inputs and lists the value outputs', () => {
    expect(txInputCount(encode(tx))).toBe(2);
    expect(txValueOutputs(encode(tx))).toEqual([
      { vout: 0, address: 'A', valueSats: 900n },
      { vout: 2, address: 'C', valueSats: 12n },
    ]);
  });

  it('splits the transaction from the salt of a sealed ballot', () => {
    const salt = Array.from({ length: 32 }, (_, i) => i);
    const parts = splitSigned(encode({ transaction: tx, salt }), 'salt');
    expect(JSON.parse(new TextDecoder().decode(parts.transaction))).toEqual(tx);
    expect([...parts.value]).toEqual(salt);
    expect(() => splitSigned(encode({ transaction: tx }), 'salt')).toThrow();
  });
});

describe('Truthcoin ballots', () => {
  const binary = { kind: 'binary' as const, options: [], scaleMin: null, scaleMax: null };
  const scaled = { kind: 'scaled' as const, options: [], scaleMin: 100, scaleMax: 300 };
  const category = { kind: 'category' as const, options: ['A', 'B', 'C'], scaleMin: null, scaleMax: null };

  it('normalizes votes as the node does', () => {
    expect(normalizeVote(binary, 1)).toBe(1);
    expect(normalizeVote(binary, null)).toBe(0.5);
    expect(normalizeVote(scaled, 150)).toBe(0.25);
    expect(normalizeVote(scaled, null)).toBe(0.5);
    expect(normalizeVote(category, 2)).toBe(2);
    expect(normalizeVote(category, null)).toBe(3);
  });

  it('reads the voting period of a decision id', () => {
    expect(decisionVotingPeriod('80290003')).toBe(42);
    expect(decisionVotingPeriod('00000000')).toBe(1);
    expect(() => decisionVotingPeriod('0001')).toThrow();
  });
});
