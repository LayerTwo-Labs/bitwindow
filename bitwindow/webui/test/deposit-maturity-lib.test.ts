import { describe, expect, it } from 'vitest';
import type { ChainEntry } from '@/lib/chain-home';
import {
  aboutTime,
  averageBlockSeconds,
  blocksLeft,
  depositBlocksLeft,
  depositEntry,
  maturingDeposits,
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

describe('averageBlockSeconds', () => {
  const blocks = (n: number, spacing: number) => Array.from({ length: n }, (_, i) => ({ height: 1000 - i, time: 2_000_000 - i * spacing }));

  it('averages the newest 20 intervals in any order', () => {
    expect(averageBlockSeconds(blocks(50, 246).reverse())).toBe(246);
    const slowOld = [...blocks(21, 240), { height: 979, time: 2_000_000 - 20 * 240 - 6000 }];
    expect(averageBlockSeconds(slowOld)).toBe(240);
  });

  it('spreads the time over a gap in the heights', () => {
    expect(averageBlockSeconds([{ height: 10, time: 1000 }, { height: 6, time: 0 }])).toBe(250);
  });

  it('is null with fewer than two blocks or no time between them', () => {
    expect(averageBlockSeconds([])).toBeNull();
    expect(averageBlockSeconds(blocks(1, 600))).toBeNull();
    expect(averageBlockSeconds([{ height: 2, time: 0 }, { height: 1, time: 0 }])).toBeNull();
  });
});

describe('aboutTime', () => {
  it('gives minutes under an hour and whole hours from an hour, at the measured block time', () => {
    expect(aboutTime(1, 246)).toBe('about 4 min');
    expect(aboutTime(14, 246)).toBe('about 57 min');
    expect(aboutTime(15, 246)).toBe('about 1 h');
    expect(aboutTime(46, 246)).toBe('about 3 h');
  });

  it('uses 10 minutes a block when no block time is known', () => {
    expect(aboutTime(5, null)).toBe('about 50 min');
    expect(aboutTime(6, null)).toBe('about 1 h');
    expect(aboutTime(46, null)).toBe('about 8 h');
  });

  it('rounds to the nearest hour', () => {
    expect(aboutTime(8, null)).toBe('about 1 h');
    expect(aboutTime(9, null)).toBe('about 2 h');
  });
});

describe('maturingText', () => {
  it('writes the amount, the blocks and the time', () => {
    expect(maturingText('1.0000,0000 ECX', 46, 246)).toBe('1.0000,0000 ECX ready in 46 blocks (about 3 h)');
  });

  it('writes one block in the singular', () => {
    expect(maturingText('1.0000,0000 ECX', 1, 246)).toBe('1.0000,0000 ECX ready in 1 block (about 4 min)');
  });
});

describe('maturingDeposits', () => {
  const other = 'ff'.repeat(32);

  it('gives each maturing deposit, the first to mature first', () => {
    expect(maturingDeposits([output(160), { ...output(150), txid: other }, output(100)], 104)).toEqual([
      { output: { ...output(150), txid: other }, blocks: 46 },
      { output: output(160), blocks: 56 },
    ]);
  });

  it('gives one for one, and none with no maturing deposit', () => {
    expect(maturingDeposits([output(150), { ...output(), txid: other }], 104)).toEqual([{ output: output(150), blocks: 46 }]);
    expect(maturingDeposits([output(100)], 104)).toEqual([]);
    expect(maturingDeposits([], 104)).toEqual([]);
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
    expect(maturityStep(1)).toEqual({ title: 'Maturing', detail: '1 block left', state: 'waiting' });
    expect(maturityStep(0)).toEqual({ title: 'Matured', detail: 'Ready to spend', state: 'done' });
  });
});
