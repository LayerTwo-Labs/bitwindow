// @vitest-environment node
import { readFile } from 'node:fs/promises';
import { beforeAll, describe, expect, it } from 'vitest';
import {
  buildL1Data,
  buildL1Send,
  l1Addresses,
  loadWalletCore,
  mnemonicGenerate,
  mnemonicValidate,
  parseThunderAddress,
  signL1,
  thunderDepositAddress,
  thunderTransfer,
  walletViewFromSeed,
} from '@/lib/wallet-core';

const mnemonic =
  'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

/** `WalletSeed { mnemonic }` message bytes. */
const walletSeed = Uint8Array.from([0x0a, mnemonic.length, ...new TextEncoder().encode(mnemonic)]);

/** Signet transaction with one input and one 100 000 sat output to `script`. */
function fundingTx(script: Uint8Array): Uint8Array<ArrayBuffer> {
  const value = new Uint8Array(8);
  new DataView(value.buffer).setBigUint64(0, 100_000n, true);
  return Uint8Array.from([
    ...[2, 0, 0, 0],
    1,
    ...new Uint8Array(32).fill(7),
    ...[0, 0, 0, 0],
    0,
    ...[0xff, 0xff, 0xff, 0xff],
    1,
    ...value,
    script.length,
    ...script,
    ...[0, 0, 0, 0],
  ]);
}

async function txid(raw: Uint8Array<ArrayBuffer>): Promise<Uint8Array> {
  const first = await crypto.subtle.digest('SHA-256', raw);
  return new Uint8Array(await crypto.subtle.digest('SHA-256', first));
}

beforeAll(async () => {
  const wasmPath = new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url);
  await loadWalletCore(await readFile(wasmPath));
});

describe('wallet-core', () => {
  it('makes valid mnemonics', () => {
    const words = mnemonicGenerate(12);
    expect(words.split(' ')).toHaveLength(12);
    expect(() => mnemonicValidate(words)).not.toThrow();
    expect(() => mnemonicValidate('abandon '.repeat(12).trim())).toThrow();
  });

  it('derives BIP84 addresses', () => {
    const view = walletViewFromSeed(mnemonic, '', 'ecash');
    expect(l1Addresses(view, false, 0, 2).map((a) => a.address)).toEqual([
      'bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu',
      'bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g',
    ]);
  });

  it('builds a data send at a fixed fee from a whole coin', () => {
    const view = walletViewFromSeed(mnemonic, '', 'ecash');
    const utxos = [{ txid: new Uint8Array(32).fill(7), vout: 0, valueSats: 100_000_000n, change: false, index: 0 }];
    const built = buildL1Data(view, utxos, new Uint8Array(20).fill(0xab), { sats: 6_886n }, 0);
    expect(built.preview.feeSats).toBe(6_886n);
    expect(built.preview.outputs.at(-1)?.valueSats).toBe(100_000_000n - 6_886n);
  });

  it('builds and signs a send and a deposit', async () => {
    const view = walletViewFromSeed(mnemonic, '', 'signet');
    const [receive] = l1Addresses(view, false, 0, 1);
    const prev = fundingTx(receive.scriptPubkey);
    const utxos = [{ txid: await txid(prev), vout: 0, valueSats: 100_000n, change: false, index: 0 }];

    const send = buildL1Send(
      view,
      utxos,
      [],
      [{ address: 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx', valueSats: 25_000n }],
      1,
      0,
    );
    const out = send.preview.outputs.reduce((sum, o) => sum + o.valueSats, 0n);
    expect(out + send.preview.feeSats).toBe(100_000n);
    expect(send.preview.outputs.at(-1)?.change).toBe(true);
    expect(signL1(send.psbt, walletSeed, [prev]).length).toBeGreaterThan(0);
    expect(() => signL1(send.psbt, walletSeed, [])).toThrow(/previous transaction/);

    for (const treasury of [
      [0xb4, 0x01, 9, 0x51],
      [0xb7, 0x01, 9, 0x51],
    ]) {
      const raw = fundingTx(Uint8Array.from(treasury));
      const ctip = { txid: await txid(raw), vout: 0, raw };
      const destination = 's9_2oc4iJyBmMLn9max1ceg3Qdjdm1g_322ddf';
      const deposit = buildL1Send(view, utxos, [{ slot: 9, ctip, destination, amountSats: 40_000n }], [], 1, 0);
      expect(Array.from(deposit.preview.outputs[0].scriptPubkey)).toEqual(treasury);
      expect(deposit.preview.outputs[1].address).toBeUndefined();
      expect(signL1(deposit.psbt, walletSeed, [prev]).length).toBeGreaterThan(0);

      const payment = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';
      const both = buildL1Send(
        view,
        utxos,
        [{ slot: 9, ctip, destination, amountSats: 40_000n }],
        [{ address: payment, valueSats: 25_000n }],
        1,
        0,
      );
      expect(Array.from(both.preview.outputs[0].scriptPubkey)).toEqual(treasury);
      expect(both.preview.outputs[0].valueSats).toBe(40_000n);
      expect(both.preview.outputs[1].scriptPubkey[0]).toBe(0x6a);
      expect(both.preview.outputs[2]).toMatchObject({ address: payment, valueSats: 25_000n });
      expect(both.preview.outputs[3].change).toBe(true);
      expect(both.preview.feeSats).toBe(both.preview.vsize);
      expect(signL1(both.psbt, walletSeed, [prev]).length).toBeGreaterThan(0);
    }
    const notTreasury = { txid: utxos[0].txid, vout: 0, raw: prev };
    const bad = [{ slot: 9, ctip: notTreasury, destination: '2oc4iJyBmMLn9max1ceg3Qdjdm1g', amountSats: 40_000n }];
    expect(() => buildL1Send(view, utxos, bad, [], 1, 0)).toThrow(/not a treasury script/);
  });

  it('signs a Thunder transfer', () => {
    const view = walletViewFromSeed(mnemonic, '', 'signet');
    const address = parseThunderAddress('3HUkLrWpbvLCHwCtUmVhewwRxzBv');
    expect(parseThunderAddress(thunderDepositAddress(address))).toEqual(address);
    expect(view.length).toBeGreaterThan(20_000);
    const tx = thunderTransfer(
      walletSeed,
      [
        {
          outpoint: { regular: { txid: new Uint8Array(32).fill(1), vout: 0 } },
          address,
          valueSats: 6_000n,
          addressIndex: 0,
        },
      ],
      [{ address: new Uint8Array(20).fill(9), valueSats: 5_000n }],
      100n,
      address,
    );
    const json = JSON.parse(new TextDecoder().decode(tx));
    expect(json.transaction.outputs).toHaveLength(2);
    expect(json.authorizations).toHaveLength(1);
  });
});
