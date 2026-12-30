import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { BitNameSchema } from '@/gen/web/v1/bitnames_pb';
import { depositBlocks, depositMature, depositWaitText, payDepositAddress, payTargetOf } from '@/lib/bitnames-pay';
import { parseDepositAddress } from '@/lib/sidechains';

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
