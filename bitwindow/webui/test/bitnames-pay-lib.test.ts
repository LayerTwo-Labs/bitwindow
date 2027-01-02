import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { BitNameSchema } from '@/gen/web/v1/bitnames_pb';
import {
  depositBlocks,
  depositMature,
  depositWaitText,
  nicknameCardDetail,
  nicknameDeposit,
  payDepositAddress,
  payTargetOf,
  pegWaits,
} from '@/lib/bitnames-pay';
import type { L1Tx } from '@/lib/l1';
import { formatDepositAddress, parseDepositAddress } from '@/lib/sidechains';

describe('pay a nickname from L1', () => {
  it('resolves a held name to its owner address', () => {
    const owner = new Uint8Array(20).fill(7);
    expect(payTargetOf('bob', create(BitNameSchema, { owner }))).toEqual({ name: 'bob', owner });
    expect(payTargetOf('bob', undefined)).toBeNull();
    expect(payTargetOf('bob', create(BitNameSchema, {}))).toBeNull();
  });

  it('pays the owner address in the BitNames slot', () => {
    const address = payDepositAddress('2kanEJNZfjBSTmJzaqvhbjA9jf4J');
    expect(address).toMatch(/^s2_2kanEJNZfjBSTmJzaqvhbjA9jf4J_[0-9a-f]{6}$/);
    expect(parseDepositAddress(address)).toMatchObject({ slot: 2, address: '2kanEJNZfjBSTmJzaqvhbjA9jf4J' });
  });

  it('counts L1 blocks toward the 50-block deposit maturity', () => {
    expect(depositBlocks(1_000, 1_012)).toBe(12);
    expect(depositBlocks(1_000, 999)).toBe(0);
    expect(depositBlocks(1_000, 1_049)).toBe(49);
    expect(depositMature(depositBlocks(1_000, 1_049))).toBe(false);
    expect(depositBlocks(1_000, 1_050)).toBe(50);
    expect(depositMature(depositBlocks(1_000, 1_050))).toBe(true);
    expect(depositBlocks(1_000, 2_000)).toBe(50);
    expect(depositBlocks(undefined, 10)).toBe(50);
    expect(depositWaitText(12)).toBe('Waiting (12 of 50 blocks)');
  });
});

describe('pegWaits', () => {
  const own = new Set(['ownAddr']);
  const peg = (over: Partial<L1Tx>): L1Tx =>
    ({
      depositSlot: 2,
      depositAddress: formatDepositAddress('ownAddr', 2),
      confirmations: 0,
      abandoned: false,
      notInMempool: false,
      ...over,
    }) as L1Tx;

  it('waits for an own peg from the mempool until 50 blocks deep', () => {
    expect(pegWaits(peg({}), own)).toBe(true);
    expect(pegWaits(peg({ confirmations: 50 }), own)).toBe(true);
    expect(pegWaits(peg({ confirmations: 51 }), own)).toBe(false);
  });

  it('skips a dropped peg, another slot, and a pay to another address', () => {
    expect(pegWaits(peg({ abandoned: true }), own)).toBe(false);
    expect(pegWaits(peg({ notInMempool: true }), own)).toBe(false);
    expect(pegWaits(peg({ depositSlot: 9 }), own)).toBe(false);
    expect(pegWaits(peg({ depositAddress: formatDepositAddress('otherAddr', 2) }), own)).toBe(false);
  });
});

describe('nicknameDeposit', () => {
  const output = (txid: string, valueSats: bigint) => ({ txid, valueSats, spendableL1Height: 0 });
  const peg = (txid: string, confirmations: number) => ({ txid, confirmations, netSats: -10_100n, feeSats: 100n, depositSats: 10_000n }) as L1Tx;

  it('has no deposit with no coins, no maturing output and no peg', () => {
    const deposit = nicknameDeposit(0n, 2000n, [], []);
    expect(deposit).toEqual({ kind: 'none' });
    expect(nicknameCardDetail(deposit)).toBe('Deposit to BitNames first');
  });

  it('waits for the deposit that matures first, an output or a peg with no output', () => {
    const maturing = [{ output: output('aa', 5000n), blocks: 46 }];
    expect(nicknameDeposit(0n, 2000n, maturing, [peg('aa', 5)])).toEqual({ kind: 'waiting', sats: 5000n, blocks: 46 });
    expect(nicknameDeposit(0n, 2000n, [], [peg('bb', 0)])).toEqual({ kind: 'waiting', sats: 10_000n, blocks: 50 });
    expect(nicknameDeposit(0n, 2000n, [{ output: output('aa', 5000n), blocks: 1 }], [peg('bb', 0)])).toMatchObject({ blocks: 1 });
    expect(nicknameCardDetail({ kind: 'waiting', sats: 1n, blocks: 46 })).toBe('Coins ready in 46 blocks');
    expect(nicknameCardDetail({ kind: 'waiting', sats: 1n, blocks: 1 })).toBe('Coins ready in 1 block');
  });

  it('is not ready with fewer coins than a claim costs', () => {
    expect(nicknameDeposit(1999n, 2000n, [], [])).toEqual({ kind: 'none' });
  });

  it('is ready with spendable BitNames coins', () => {
    const deposit = nicknameDeposit(2000n, 2000n, [{ output: output('aa', 5000n), blocks: 46 }], []);
    expect(deposit).toEqual({ kind: 'ready', sats: 2000n });
    expect(nicknameCardDetail(deposit)).toBe('Your name on BitNames');
  });
});
