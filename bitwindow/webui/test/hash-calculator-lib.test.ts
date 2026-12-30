import { describe, expect, it } from 'vitest';
import { flipBytes, hashRows, hexError, hexToBin, hmacRows, inputError } from '@/lib/hash-calculator';
import { hmacSha256, hmacSha512, ripemd160, sha512 } from '@/lib/hashes';
import { toHex } from '@/lib/wallet/bytes';

const text = (s: string) => new TextEncoder().encode(s);
const value = (rows: { label: string; value: string | null }[], label: string) => rows.find((r) => r.label === label)?.value;

describe('hashes', () => {
  it('calculates SHA-512 test vectors', () => {
    expect(toHex(sha512(text('')))).toBe(
      'cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e',
    );
    expect(toHex(sha512(text('abc')))).toBe(
      'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f',
    );
    expect(toHex(sha512(text('abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu')))).toBe(
      '8e959b75dae313da8cf4f72814fc143f8f7779c6eb9f7fa17299aeadb6889018501d289e4900f7e4331b99dec4b5433ac7d329eeb6dd26545e96e55b874be909',
    );
  });

  it('calculates RIPEMD-160 test vectors', () => {
    expect(toHex(ripemd160(text('')))).toBe('9c1185a5c5e9fc54612808977ee8f548b2258d31');
    expect(toHex(ripemd160(text('abc')))).toBe('8eb208f7e05d987a9b044a8e98c6b087f15a0bfc');
    expect(toHex(ripemd160(text('message digest')))).toBe('5d0689ef49d2fae572b881b123a85ffa21595f36');
    expect(toHex(ripemd160(text('1234567890'.repeat(8))))).toBe('9b752e45573d4b39f4dbd3323cab82bf63326bfb');
  });

  it('calculates RFC 4231 HMAC vectors', () => {
    const data = text('what do ya want for nothing?');
    expect(toHex(hmacSha256(text('Jefe'), data))).toBe('5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843');
    expect(toHex(hmacSha512(text('Jefe'), data))).toBe(
      '164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea2505549758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737',
    );
    const longKey = new Uint8Array(131).fill(0xaa);
    const longData = text('Test Using Larger Than Block-Size Key - Hash Key First');
    expect(toHex(hmacSha256(longKey, longData))).toBe('60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54');
    expect(toHex(hmacSha512(longKey, longData))).toBe(
      '80b24263c7c1a3ebb71493c1dd7be8b49b46d1f41b4aeec1121b013783f8f3526b56d037e05f2598bd0fd2215d6a1e5295e64f73f63f0aec8b915a985d786598',
    );
  });
});

describe('hash calculator', () => {
  it('shows labels with no values for empty input', () => {
    const rows = hashRows('', '', false, false);
    expect(rows.map((r) => r.label)).toEqual([
      'SHA256D',
      'Hash160 - RIPEMD160(SHA256)',
      'RIPEMD160',
      'SHA256',
      'SHA512',
      'Decode',
      'Hex',
      'Bin',
    ]);
    expect(rows.every((r) => r.value === null)).toBe(true);
  });

  it('hashes the UTF-8 bytes of text', () => {
    const rows = hashRows('abc', '', false, false);
    expect(value(rows, 'SHA256D')).toBe('4f8b42c22dd3729b519ba6f68d2da7cc5b2d606d05daed5ad5128cc03e6c6358');
    expect(value(rows, 'SHA256')).toBe('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    expect(value(rows, 'Hash160 - RIPEMD160(SHA256)')).toBe('bb1be98c142444d7a56aa3981c3942a978e4dc33');
    expect(value(rows, 'Decode')).toBe('abc');
    expect(value(rows, 'Hex')).toBe('616263');
    expect(value(rows, 'Bin')).toBe('011000010110001001100011');
    expect(rows[0].binary).toBe(hexToBin('4f8b42c22dd3729b519ba6f68d2da7cc5b2d606d05daed5ad5128cc03e6c6358'));
  });

  it('hashes the bytes of hex', () => {
    const rows = hashRows('616263', '', true, false);
    expect(value(rows, 'SHA256')).toBe('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    expect(value(rows, 'Decode')).toBe('abc');
    expect(value(rows, 'Hex')).toBe('616263');
  });

  it('checks hex', () => {
    expect(hexError('abc')).toBe('Invalid length');
    expect(hexError('zz')).toBe('Invalid hex');
    expect(hexError('AbCd')).toBe('');
    expect(inputError('zz', '', true, false)).toBe('Input: Invalid hex');
    expect(inputError('ab', 'a', true, true)).toBe('Key: Invalid length');
    expect(inputError('zz', '', false, false)).toBe('');
    expect(hashRows('zz', '', true, false).every((r) => r.value === null)).toBe(true);
  });

  it('flips bytes', () => {
    expect(flipBytes('0102ab')).toBe('ab0201');
    expect(flipBytes('012')).toBeNull();
  });

  it('calculates HMAC rows', () => {
    expect(hmacRows('x', '', false).map((r) => r.value)).toEqual([null, null]);
    const rows = hmacRows('what do ya want for nothing?', 'Jefe', false);
    expect(rows[0]).toMatchObject({ label: 'HMAC-SHA256', value: '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843' });
    expect(hmacRows('4869205468657265', '0b'.repeat(20), true)[0].value).toBe(
      'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7',
    );
    expect(hmacRows('zz', 'ab', true).map((r) => r.value)).toEqual(['', '']);
  });
});
