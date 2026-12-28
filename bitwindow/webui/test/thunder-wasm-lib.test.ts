// @vitest-environment node
import { readFile } from 'node:fs/promises';
import { beforeAll, describe, expect, it } from 'vitest';
import {
  buildAndSignTransfer,
  buildAndSignWithdrawal,
  deriveKeys,
  formatAddress,
  loadThunderWasm,
  parseAddress,
  type ThunderUtxo,
} from '@/lib/thunder-wasm';

// BIP39 seed of "abandon ... about" with an empty passphrase.
const seed = Uint8Array.from(
  Buffer.from(
    '5eb00bbddcf069084889a8ab9155568165f5c453ccb85e70811aaed6f6da5fc19a5ac40b389cd370d086206dec8aa6c43daea6690f20ad3d8d48b2d2ce9e38e4',
    'hex',
  ),
);

const utxo = (address: string, sats: number): ThunderUtxo => ({
  outpoint: { Regular: { txid: '01'.repeat(32), vout: 0 } },
  output: { address, content: { Value: sats } },
});

beforeAll(async () => {
  const wasmPath = new URL('../src/gen/thunder-wasm/thunder_wasm_bg.wasm', import.meta.url);
  await loadThunderWasm(await readFile(wasmPath));
});

describe('thunder-wasm', () => {
  it('derives the same addresses as the node wallet', () => {
    expect([1, 2, 3].map((i) => deriveKeys(seed, i).address)).toEqual([
      '3HUkLrWpbvLCHwCtUmVhewwRxzBv',
      '2oc4iJyBmMLn9max1ceg3Qdjdm1g',
      'twB9xKaE8dQqNKbTMNaEWsBxonR',
    ]);
  });

  it('signs a transfer with change', () => {
    const own = deriveKeys(seed, 1).address;
    const change = deriveKeys(seed, 2).address;
    const signed = buildAndSignTransfer(seed, {
      inputs: [{ utxo: utxo(own, 10_000), keyIndex: 1 }],
      recipients: [{ address: 'twB9xKaE8dQqNKbTMNaEWsBxonR', valueSats: 6_000n }],
      feeSats: 100n,
      changeAddress: change,
    });
    expect(signed.txid).toMatch(/^[0-9a-f]{64}$/);
    expect(signed.transaction.authorizations).toHaveLength(1);
    expect((signed.transaction.transaction as { outputs: unknown[] }).outputs).toEqual([
      { address: 'twB9xKaE8dQqNKbTMNaEWsBxonR', content: { Value: 6_000 } },
      { address: change, content: { Value: 3_900 } },
    ]);
  });

  it('signs a withdrawal', () => {
    const own = deriveKeys(seed, 1).address;
    const signed = buildAndSignWithdrawal(seed, {
      inputs: [{ utxo: utxo(own, 10_000), keyIndex: 1 }],
      mainchainAddress: 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080',
      amountSats: 5_000n,
      feeSats: 100n,
      mainchainFeeSats: 1_000n,
      changeAddress: own,
    });
    expect((signed.transaction.transaction as { outputs: unknown[] }).outputs).toHaveLength(2);
  });

  it('rejects an input signed with the wrong key', () => {
    const own = deriveKeys(seed, 1).address;
    expect(() =>
      buildAndSignTransfer(seed, {
        inputs: [{ utxo: utxo(own, 10_000), keyIndex: 2 }],
        recipients: [{ address: own, valueSats: 1_000n }],
        feeSats: 100n,
        changeAddress: own,
      }),
    ).toThrow(/authorize/);
  });

  it('formats and parses deposit addresses', () => {
    const deposit = formatAddress('3HUkLrWpbvLCHwCtUmVhewwRxzBv');
    expect(deposit).toBe('s9_3HUkLrWpbvLCHwCtUmVhewwRxzBv_05c9a4');
    expect(parseAddress(deposit)).toBe('3HUkLrWpbvLCHwCtUmVhewwRxzBv');
    expect(() => parseAddress('s9_3HUkLrWpbvLCHwCtUmVhewwRxzBv_05c9a5')).toThrow(/checksum/);
  });

  it('rejects sats above the safe integer range', () => {
    const own = deriveKeys(seed, 1).address;
    expect(() =>
      buildAndSignTransfer(seed, {
        inputs: [{ utxo: utxo(own, 10_000), keyIndex: 1 }],
        recipients: [{ address: own, valueSats: 2n ** 60n }],
        feeSats: 0n,
        changeAddress: own,
      }),
    ).toThrow(RangeError);
  });
});
