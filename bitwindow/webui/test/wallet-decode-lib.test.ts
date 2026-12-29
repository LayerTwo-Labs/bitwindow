import { describe, expect, it } from 'vitest';
import { DecodedForm } from '@/gen/walletmanager/v1/walletmanager_pb';
import { decodeRawTransaction } from '@/lib/wallet/decode';

const genesis =
  '01000000010000000000000000000000000000000000000000000000000000000000000000ffffffff4d04ffff001d0104455468652054696d65732030332f4a616e2f32303039204368616e63656c6c6f72206f6e206272696e6b206f66207365636f6e64206261696c6f757420666f722062616e6b73ffffffff0100f2052a01000000434104678afdb0fe5548271967f1a67130b7105cd6a828e03909a67962e0ea1f61deb649f6bc3f4cef38c4f35504e51ec112de5c384df7ba0b8d578a4c702b6bf11d5fac00000000';
const genesisTxid = '4a5e1e4baab89f3a32518a88c31bc87f618f76673e2cc77ab2127b7afdeda33b';

describe('decodeRawTransaction', () => {
  it('decodes the genesis coinbase with its txid, counts and value', () => {
    const tx = decodeRawTransaction(genesis);
    expect(tx.txid).toBe(genesisTxid);
    expect(tx.form).toBe(DecodedForm.RAW_TX);
    expect(tx.version).toBe(1);
    expect(tx.inputs).toHaveLength(1);
    expect(tx.inputs?.[0]).toMatchObject({ isCoinbase: true, prevVout: -1 });
    expect(tx.outputs).toHaveLength(1);
    expect(tx.totalOutputSats).toBe(5_000_000_000n);
    expect(tx.sizeBytes).toBe(204);
    expect(tx.vsizeVbytes).toBe(204);
  });

  it('keeps the txid of a SegWit transaction and counts its witness at a quarter', () => {
    const witness = '0102abcd';
    const segwit = `${genesis.slice(0, 8)}0001${genesis.slice(8, -8)}${witness}${genesis.slice(-8)}`;
    const tx = decodeRawTransaction(segwit, DecodedForm.TXID);
    expect(tx.txid).toBe(genesisTxid);
    expect(tx.inputs?.[0].witness).toEqual(['abcd']);
    expect(tx.weightWu).toBe(204 * 3 + 204 + 2 + 4);
    expect(tx.vsizeVbytes).toBe(Math.ceil((204 * 4 + 6) / 4));
  });

  it('refuses bytes after the lock time', () => {
    expect(() => decodeRawTransaction(`${genesis}00`)).toThrow('the raw transaction has bytes after its lock time');
  });
});
