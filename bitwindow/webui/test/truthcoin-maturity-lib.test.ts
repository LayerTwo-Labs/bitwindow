import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { UtxoSchema } from '@/gen/web/v1/chain_pb';
import type { WalletNetwork } from '@/lib/wallet-core';
import { toHex } from '@/lib/wallet/bytes';
import { type TruthcoinMaturityHeights, truthcoinDepositTxid, truthcoinOutputMature } from '@/lib/wallet/truthcoin-maturity';

const l1Txid = new Uint8Array(32).fill(7);
const deposit = create(UtxoSchema, {
  height: 40,
  truthcoinOutpoint: { kind: { case: 'deposit', value: { txid: l1Txid, vout: 0 } } },
});
const coinbase = (height?: number) =>
  create(UtxoSchema, { height, truthcoinOutpoint: { kind: { case: 'coinbase', value: { txid: l1Txid, vout: 0 } } } });
const heights = (network: WalletNetwork, l1Tip: number, depositHeight?: number | null): TruthcoinMaturityHeights => ({
  network,
  l1Tip,
  truthcoinTip: 0,
  depositHeights: new Map(depositHeight === undefined ? [] : [[toHex(l1Txid.slice().reverse()), depositHeight]]),
});

describe('truthcoinOutputMature', () => {
  it('lets a signet deposit spend 1 mainchain block after its block', () => {
    expect(truthcoinOutputMature(deposit, heights('signet', 5342, 5342))).toBe(false);
    expect(truthcoinOutputMature(deposit, heights('signet', 5343, 5342))).toBe(true);
  });

  it('lets a regtest deposit spend 50 mainchain blocks after its block, not 49', () => {
    expect(truthcoinOutputMature(deposit, heights('regtest', 5391, 5342))).toBe(false);
    expect(truthcoinOutputMature(deposit, heights('regtest', 5392, 5342))).toBe(true);
  });

  it('takes a deposit older than the read window as mature, and one with no height as immature', () => {
    expect(truthcoinOutputMature(deposit, heights('signet', 5392, null))).toBe(true);
    expect(truthcoinOutputMature(deposit, heights('signet', 5392))).toBe(false);
  });

  it('lets a coinbase spend in the 50th Truthcoin block after its block', () => {
    expect(truthcoinOutputMature(coinbase(10), { ...heights('signet', 0), truthcoinTip: 58 })).toBe(false);
    expect(truthcoinOutputMature(coinbase(10), { ...heights('signet', 0), truthcoinTip: 59 })).toBe(true);
    expect(truthcoinOutputMature(coinbase(), { ...heights('signet', 0), truthcoinTip: 1000 })).toBe(false);
  });

  it('takes a regular output as mature and names only deposit txids', () => {
    expect(truthcoinOutputMature(create(UtxoSchema, {}), heights('regtest', 0))).toBe(true);
    expect(truthcoinDepositTxid(deposit)).toBe(toHex(l1Txid.slice().reverse()));
    expect(truthcoinDepositTxid(coinbase(1))).toBeUndefined();
  });
});
