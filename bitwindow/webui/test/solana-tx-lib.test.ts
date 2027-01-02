import { describe, expect, it } from 'vitest';
import { sendBody, simulateBody } from '@/lib/solana';
import { fromBase58, parseTransaction, signerIndex, simulationEffect, toBase58, withSignature } from '@/lib/solana-tx';

const address = 'HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk';

/** A v0 transaction with two signers, `other` first. It has no signatures yet. */
function v0Tx(other: Uint8Array, wallet: Uint8Array): Uint8Array {
  const message = [0x80, 2, 0, 1, 3, ...other, ...wallet, ...new Array(32).fill(0), ...new Array(32).fill(5), 1, 2, 1, 1, 0, 0];
  return Uint8Array.from([2, ...new Array(128).fill(0), ...message]);
}

describe('base58', () => {
  it('reads and writes a Solana address, with leading zero bytes as 1', () => {
    const key = fromBase58(address);
    expect(key).toHaveLength(32);
    expect(toBase58(key)).toBe(address);
    expect(fromBase58('1112')).toEqual(Uint8Array.of(0, 0, 0, 1));
    expect(toBase58(Uint8Array.of(0, 0, 0, 1))).toBe('1112');
    expect(() => fromBase58('0OIl')).toThrow();
  });
});

describe('Solana transaction', () => {
  const wallet = fromBase58(address);
  const other = new Uint8Array(32).fill(9);

  it('finds the signature slot of the wallet in a v0 transaction, and puts only that signature in', () => {
    const tx = parseTransaction(v0Tx(other, wallet));
    expect(tx.signatureOffsets).toEqual([1, 65]);
    expect(tx.message[0]).toBe(0x80);
    expect(signerIndex(tx, wallet)).toBe(1);
    expect(signerIndex(tx, new Uint8Array(32))).toBeUndefined();
    const signed = withSignature(tx, 1, new Uint8Array(64).fill(4));
    expect(signed.subarray(1, 65)).toEqual(new Uint8Array(64));
    expect(signed.subarray(65, 129)).toEqual(new Uint8Array(64).fill(4));
    expect(signed.subarray(129)).toEqual(tx.message);
  });

  it('refuses a transaction whose signature count differs from the message, and one that ends too soon', () => {
    const tx = v0Tx(other, wallet);
    expect(() => parseTransaction(Uint8Array.from([1, ...tx.subarray(129 - 64)]))).toThrow(/signature slot count/);
    expect(() => parseTransaction(tx.subarray(0, 200))).toThrow(/ends too soon/);
    expect(() => parseTransaction(Uint8Array.of())).toThrow(/ends too soon/);
  });
});

describe('simulation effect', () => {
  const result = {
    context: { apiVersion: '5.1.0-alpha.0', slot: 650 },
    value: {
      accounts: [{ data: ['', 'base64'], executable: false, lamports: 8_997_430, owner: '11111111111111111111111111111111', space: 0 }],
      err: null,
      fee: 10,
      preBalances: [9_997_440, 0, 1],
      postBalances: [8_997_430, 1_000_000, 1],
    },
  };

  it('is the change of the wallet account and the fee, in satoshis', () => {
    expect(simulationEffect(result, 0)).toEqual({ changeSats: -100_001n, feeSats: 1n });
  });

  it('counts a part of a satoshi that leaves the wallet as a whole one', () => {
    const odd = { value: { ...result.value, fee: 5, accounts: [{ lamports: 9_997_435 }] } };
    expect(simulationEffect(odd, 0)).toEqual({ changeSats: -1n, feeSats: 1n });
  });

  it('is undefined for a simulation with an error', () => {
    expect(simulationEffect({ value: { ...result.value, err: 'AccountNotFound' } }, 0)).toBeUndefined();
  });

  it('asks for the wallet account in a confirmed simulation, and sends with a confirmed preflight', () => {
    expect(JSON.parse(simulateBody('AQ==', address)).params).toEqual([
      'AQ==',
      { encoding: 'base64', commitment: 'confirmed', sigVerify: false, replaceRecentBlockhash: false, accounts: { encoding: 'base64', addresses: [address] } },
    ]);
    expect(JSON.parse(sendBody('AQ==')).params).toEqual(['AQ==', { encoding: 'base64', preflightCommitment: 'confirmed' }]);
  });
});
