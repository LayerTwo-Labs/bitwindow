import { describe, expect, it } from 'vitest';
import { coinState, coinTitle, parseThunderCoins, sentTxids, sortCoins } from '@/lib/chain-coins';

const t = (c: string) => c.repeat(64);

const json = JSON.stringify([
  { outpoint: { Regular: { txid: t('a'), vout: 0 } }, output: { address: 'x', content: { Value: 10 } } },
  { outpoint: { Regular: { txid: t('a'), vout: 1 } }, output: { address: 'x', content: { Value: 30 } }, confirmed: false },
  { outpoint: { Coinbase: { merkle_root: t('c'), vout: 0 } }, output: { address: 'x', content: { Value: 20 } }, spendable: false },
  {
    outpoint: { Regular: { txid: t('e'), vout: 0 } },
    output: { address: 'x', content: { Withdrawal: { value_sats: 5, main_fee_sats: 2, main_address: 'm' } } },
  },
  { outpoint: { UnsuccessfulWithdrawal: { m6id: t('f'), vout: 2 } }, output: { address: 'x', content: { Odd: 1 } } },
]);

describe('chain coins', () => {
  const coins = parseThunderCoins(json);
  const sent = sentTxids([{ txid: t('a'), chain: 'thunder', amountSats: -40n, confirmed: true }]);
  const title = (c: (typeof coins)[number]) => coinTitle(c, sent, 'eCash');

  it('reads the coins of a Thunder node', () => {
    expect(coins.map((c) => [c.outpoint, c.origin, c.kind, c.valueSats])).toEqual([
      [`${t('a')}:0`, 'regular', 'value', 10n],
      [`${t('a')}:1`, 'regular', 'value', 30n],
      [`${t('c')}:0`, 'coinbase', 'value', 20n],
      [`${t('e')}:0`, 'regular', 'withdrawal', 7n],
      [`${t('f')}:2`, 'returned', 'unknown', 0n],
    ]);
  });

  it('names each coin and its state', () => {
    expect(coins.map(title)).toEqual(['Received', 'Change', 'Block Reward', 'Withdrawal', 'Other Output']);
    expect(coins.map(coinState)).toEqual([null, 'Unconfirmed', 'Maturing', 'In a Withdrawal', null]);
    expect(coinTitle(coins[0], sentTxids([]), 'eCash')).toBe('Coin');
  });

  it('sorts the largest first', () => {
    expect(sortCoins(coins, title).map((c) => c.valueSats)).toEqual([30n, 20n, 10n, 7n, 0n]);
    expect(sortCoins(coins, title, 'type', true).map(title)[0]).toBe('Block Reward');
  });
});
