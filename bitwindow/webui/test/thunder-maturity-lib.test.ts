import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { UtxoSchema } from '@/gen/web/v1/chain_pb';
import { bitnamesOutputMature, depositSpendable, type MaturityHeights, thunderOutputMature } from '@/lib/wallet/thunder-maturity';

const l1Txid = new Uint8Array(32).fill(6);
const deposit = (spendableL1Height?: number) =>
  create(UtxoSchema, {
    height: 40,
    spendableL1Height,
    thunderOutpoint: { kind: { case: 'deposit', value: { txid: l1Txid, vout: 0 } } },
  });
const coinbase = (height?: number) =>
  create(UtxoSchema, { height, thunderOutpoint: { kind: { case: 'coinbase', value: { txid: l1Txid, vout: 0 } } } });
const heights = (l1Tip: number): MaturityHeights => ({ l1Tip, thunderTip: 0 });

describe('thunderOutputMature', () => {
  it('lets a deposit spend at the spendable L1 height from the server, not a block before', () => {
    expect(thunderOutputMature(deposit(5392), heights(5391))).toBe(false);
    expect(thunderOutputMature(deposit(5392), heights(5392))).toBe(true);
  });

  it('takes a deposit with no known L1 block as mature', () => {
    expect(thunderOutputMature(deposit(), heights(0))).toBe(true);
    expect(depositSpendable(undefined, 0)).toBe(true);
  });

  it('lets a coinbase spend in the 50th Thunder block after its block', () => {
    expect(thunderOutputMature(coinbase(10), { ...heights(0), thunderTip: 58 })).toBe(false);
    expect(thunderOutputMature(coinbase(10), { ...heights(0), thunderTip: 59 })).toBe(true);
    expect(thunderOutputMature(coinbase(), { ...heights(0), thunderTip: 1000 })).toBe(false);
  });

  it('takes a regular output as mature', () => {
    expect(thunderOutputMature(create(UtxoSchema, {}), heights(0))).toBe(true);
  });
});

describe('bitnamesOutputMature', () => {
  const bitnamesDeposit = create(UtxoSchema, {
    height: 40,
    spendableL1Height: 5392,
    bitnamesOutpoint: { kind: { case: 'deposit', value: { txid: l1Txid, vout: 0 } } },
  });
  const at = (l1Tip: number) => ({ l1Tip, bitnamesTip: 0 });

  it('lets a deposit spend at the spendable L1 height from the server, not a block before', () => {
    expect(bitnamesOutputMature(bitnamesDeposit, at(5391))).toBe(false);
    expect(bitnamesOutputMature(bitnamesDeposit, at(5392))).toBe(true);
  });

  it('reads the BitNames outpoint, not the Thunder one', () => {
    expect(bitnamesOutputMature(deposit(5392), at(5391))).toBe(true);
  });
});
