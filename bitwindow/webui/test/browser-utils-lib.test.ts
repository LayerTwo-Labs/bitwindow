import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { ConvertFormat } from '@/gen/utils/v1/utils_pb';
import { calculateMerkleTree, convert, ripemd160 } from '@/lib/wallet/browser-utils';
import { toHex } from '@/lib/wallet/bytes';
import type { WalletNetwork } from '@/lib/wallet-core';

type FrontendCase = {
  input: string;
  format: string;
  network: string;
  detected: string;
  error: boolean;
  encodings: string[][];
  hashes: string[][];
  keys: string[][];
};

const formats: Record<string, ConvertFormat> = {
  auto: ConvertFormat.AUTO,
  hex: ConvertFormat.HEX,
  base64: ConvertFormat.BASE64,
  base58: ConvertFormat.BASE58,
  base58check: ConvertFormat.BASE58CHECK,
  bech32: ConvertFormat.BECH32,
  ascii: ConvertFormat.ASCII,
  wif: ConvertFormat.WIF,
  passphrase: ConvertFormat.PASSPHRASE,
};

const networks: Record<string, WalletNetwork> = { mainnet: 'ecash', ecash: 'ecash', signet: 'signet', regtest: 'regtest' };

const pairs = (rows: { label?: string; value?: string }[] | undefined) => (rows ?? []).map((r) => [r.label, r.value]);
const withoutReason = (rows: (string | undefined)[][]) =>
  rows.map((r) => (r[0] === 'Public key' && r[1]?.startsWith('not derivable') ? [r[0], 'not derivable'] : r));

const block100000 = [
  '8c14f0db3df150123e6f3dbbf30f8b955a8249b62ac1d1ff16284aefa3d06d87',
  'fff2525b8931402dd09222c50775608f75787bd2b87e56995a7bdd30f79702c4',
  '6359f0868171b1d194cbee1af2f16ea598ae8fad666d9b012c8ed2b79a236ec4',
  'e9a66845e05d5abc0ad04ec80f774a7e585c6e8db975962d069a522137b80c1d',
];

describe('calculateMerkleTree', () => {
  it('gives the root of mainnet block 100000', () => {
    const tree = calculateMerkleTree(block100000, true);
    expect(tree.merkleRoot).toBe('f3e94742aca4b5ef85488dc37c06c3282295ffec960994b2c0d5ac2a25a95766');
    expect(tree.levels?.map((l) => l.hashes?.length)).toEqual([4, 2, 1]);
    expect(tree.formattedText).toContain('Level 2 Merkle Root:\n     f3e94742aca4b5ef85488dc37c06c3282295ffec960994b2c0d5ac2a25a95766 \n\n');
    expect(tree.formattedText).toContain('Level 0 (TxID):\n');
    expect(tree.formattedText).toContain('\nRCB: ');
    expect(calculateMerkleTree(block100000, false).formattedText).not.toContain('RCB:');
  });

  it('pairs the last hash of an odd level with itself', () => {
    const three = calculateMerkleTree(block100000.slice(0, 3), true);
    const four = calculateMerkleTree([...block100000.slice(0, 3), block100000[2]], true);
    expect(three.merkleRoot).toBe(four.merkleRoot);
  });

  it('gives one txid as its own root, and refuses no txids and bad hex', () => {
    const one = calculateMerkleTree([block100000[0]], true);
    expect(one.merkleRoot).toBe(block100000[0]);
    expect(one.formattedText).toContain(block100000[0]);
    expect(() => calculateMerkleTree([], true)).toThrow('no transactions provided');
    expect(() => calculateMerkleTree(['zz'], true)).toThrow('invalid txid hex: zz');
  });
});

describe('convert', () => {
  it('hashes RIPEMD-160 as the reference vectors', () => {
    expect(toHex(ripemd160(new TextEncoder().encode('')))).toBe('9c1185a5c5e9fc54612808977ee8f548b2258d31');
    expect(toHex(ripemd160(new TextEncoder().encode('abc')))).toBe('8eb208f7e05d987a9b044a8e98c6b087f15a0bfc');
  });

  it('gives the keys of secret 1', () => {
    const keys = Object.fromEntries(
      pairs(convert('0000000000000000000000000000000000000000000000000000000000000001', ConvertFormat.HEX, 'ecash').keys),
    );
    expect(keys['Public key (compressed)']).toBe('0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798');
    expect(keys['WIF (compressed)']).toBe('KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn');
    expect(keys['P2PKH address']).toBe('1BgGZ9tcN4rm9KBzDn7KprQz87SZ26SAMH');
    expect(keys['P2WPKH address']).toBe('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4');
  });

  it('gives what the server converter gives for each case of its test data', () => {
    const cases: FrontendCase[] = JSON.parse(readFileSync('../server/engines/testdata/converter_frontend.json', 'utf8'));
    expect(cases.length).toBeGreaterThan(0);
    for (const c of cases) {
      const name = `${c.network} ${c.format} ${c.input}`;
      const got = convert(c.input, formats[c.format], networks[c.network]);
      expect(got.detected, name).toBe(formats[c.detected]);
      expect(Boolean(got.error), `${name}: ${got.error}`).toBe(c.error);
      expect(pairs(got.encodings), name).toEqual(c.encodings);
      expect(pairs(got.hashes), name).toEqual(c.hashes);
      expect(withoutReason(pairs(got.keys)), name).toEqual(withoutReason(c.keys));
    }
  });
});
