import { describe, expect, it } from 'vitest';
import type { ChainEntry } from '@/lib/chain-home';
import {
  aboutTime,
  blocksLeft,
  cardDeposit,
  depositBlocksLeft,
  depositEntry,
  maturingText,
  maturityStep,
} from '@/lib/deposit-maturity';
import type { DepositOutput } from '@/lib/wallet/types';

const txid = `${'01'.repeat(31)}02`;
const flipped = `02${'01'.repeat(31)}`;
const output = (spendableL1Height?: number, valueSats = 100_000_000n): DepositOutput => ({ txid, valueSats, spendableL1Height });

describe('blocksLeft', () => {
  it('counts from the L1 tip to the spendable height, and is 0 at or after it', () => {
    expect(blocksLeft(output(150), 104)).toBe(46);
    expect(blocksLeft(output(150), 149)).toBe(1);
    expect(blocksLeft(output(150), 150)).toBe(0);
    expect(blocksLeft(output(150), 200)).toBe(0);
  });

  it('takes a deposit with no known L1 block as spendable', () => {
    expect(blocksLeft(output(), 0)).toBe(0);
  });
});

describe('aboutTime', () => {
  it('gives minutes under an hour and whole hours from an hour', () => {
    expect(aboutTime(1)).toBe('about 10 min');
    expect(aboutTime(5)).toBe('about 50 min');
    expect(aboutTime(6)).toBe('about 1 h');
    expect(aboutTime(46)).toBe('about 8 h');
    expect(aboutTime(50)).toBe('about 8 h');
  });

  it('rounds to the nearest hour', () => {
    expect(aboutTime(8)).toBe('about 1 h');
    expect(aboutTime(9)).toBe('about 2 h');
  });
});

describe('maturingText', () => {
  it('writes the amount, the blocks and the time', () => {
    expect(maturingText('1.0000,0000 ECX', 46)).toBe('1.0000,0000 ECX ready in 46 blocks (about 8 h)');
  });
});

describe('cardDeposit', () => {
  it('gives the only maturing deposit', () => {
    expect(cardDeposit([output(150), { ...output(), txid: 'ff'.repeat(32) }], 104)).toEqual({ output: output(150), blocks: 46 });
  });

  it('gives none with no maturing deposit, and none with more than one', () => {
    expect(cardDeposit([output(100)], 104)).toBeNull();
    expect(cardDeposit([], 104)).toBeNull();
    expect(cardDeposit([output(150), { ...output(160), txid: 'ff'.repeat(32) }], 104)).toBeNull();
  });
});

describe('depositBlocksLeft', () => {
  it('finds the output by the txid in either byte order', () => {
    expect(depositBlocksLeft(txid, [output(150)], 104, false)).toBe(46);
    expect(depositBlocksLeft(flipped, [output(150)], 104, false)).toBe(46);
  });

  it('takes a credited deposit with no output as matured, and knows nothing of one that is not credited', () => {
    expect(depositBlocksLeft(txid, [], 104, true)).toBe(0);
    expect(depositBlocksLeft(txid, [], 104, false)).toBeNull();
  });
});

describe('depositEntry', () => {
  const row: ChainEntry = {
    txid: flipped,
    kind: 'deposit',
    sats: 100_000_000n,
    feeSats: 0n,
    time: new Date(2026, 11, 30, 13, 50),
    confirmations: 4,
    confirmed: true,
    address: 'tx1',
    dropped: false,
    arriving: null,
  };

  it('takes the history row of the deposit', () => {
    expect(depositEntry([row], output(150))).toBe(row);
  });

  it('makes a row from the output when the history has none', () => {
    expect(depositEntry([], output(150))).toMatchObject({ txid, kind: 'deposit', sats: 100_000_000n, confirmed: true, time: null });
  });
});

describe('maturityStep', () => {
  it('is maturing with the blocks left, then matured', () => {
    expect(maturityStep(46)).toEqual({ title: 'Maturing', detail: '46 blocks left', state: 'waiting' });
    expect(maturityStep(0)).toEqual({ title: 'Matured', detail: 'Ready to spend', state: 'done' });
  });
});
