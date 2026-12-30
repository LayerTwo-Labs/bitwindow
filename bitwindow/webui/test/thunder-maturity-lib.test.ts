import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { UtxoSchema } from '@/gen/web/v1/chain_pb';
import { toHex } from '@/lib/wallet/bytes';
import { bitnamesOutputMature, type MaturityHeights, thunderOutputMature } from '@/lib/wallet/thunder-maturity';

const l1Txid = new Uint8Array(32).fill(6);
const deposit = create(UtxoSchema, {
  height: 40,
  thunderOutpoint: { kind: { case: 'deposit', value: { txid: l1Txid, vout: 0 } } },
});
const coinbase = (height?: number) =>
  create(UtxoSchema, { height, thunderOutpoint: { kind: { case: 'coinbase', value: { txid: l1Txid, vout: 0 } } } });
const heights = (l1Tip: number, depositHeight?: number | null): MaturityHeights => ({
  l1Tip,
  thunderTip: 0,
  depositHeights: new Map(depositHeight === undefined ? [] : [[toHex(l1Txid.slice().reverse()), depositHeight]]),
});

describe('thunderOutputMature', () => {
  it('lets a deposit spend 50 mainchain blocks after its block, not 49', () => {
    expect(thunderOutputMature(deposit, heights(5391, 5342))).toBe(false);
    expect(thunderOutputMature(deposit, heights(5392, 5342))).toBe(true);
  });

  it('takes a deposit older than the read window as mature, and one with no height as immature', () => {
    expect(thunderOutputMature(deposit, heights(5392, null))).toBe(true);
    expect(thunderOutputMature(deposit, heights(5392))).toBe(false);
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
    bitnamesOutpoint: { kind: { case: 'deposit', value: { txid: l1Txid, vout: 0 } } },
  });
  const at = (l1Tip: number) => ({ ...heights(l1Tip, 5342), bitnamesTip: 0 });

  it('lets a deposit spend 50 mainchain blocks after its block, not 49', () => {
    expect(bitnamesOutputMature(bitnamesDeposit, at(5391))).toBe(false);
    expect(bitnamesOutputMature(bitnamesDeposit, at(5392))).toBe(true);
  });

  it('reads the BitNames outpoint, not the Thunder one', () => {
    expect(bitnamesOutputMature(deposit, at(5391))).toBe(true);
  });
});
