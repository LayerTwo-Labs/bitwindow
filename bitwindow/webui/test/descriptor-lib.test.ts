import { describe, expect, it } from 'vitest';
import {
  base58CheckDecode,
  base58CheckEncode,
  canonicalXpub,
  checksumError,
  descriptorChecksum,
  holdsPrivateKey,
  joinDescriptorPair,
  numsInternalKey,
  parseDescriptor,
  withChecksum,
} from '@/lib/descriptor';
import { reversion, tpubA, tpubB, tpubC, xprvA, xpubA } from './descriptor-keys';

describe('descriptorChecksum', () => {
  it('matches the BIP380 and Bitcoin Core vectors', () => {
    expect(descriptorChecksum('raw(deadbeef)')).toBe('89f8spxm');
    expect(descriptorChecksum('addr(mkmZxiEcEd8ZqjQWVZuC6so5dFMKEFpN2j)')).toBe('02wpgw69');
  });

  it('refuses a character that descriptors do not use', () => {
    expect(descriptorChecksum('wpkh(é)')).toBeNull();
  });
});

describe('checksumError', () => {
  it('passes a correct checksum and a descriptor with none', () => {
    expect(checksumError('raw(deadbeef)#89f8spxm')).toBeNull();
    expect(checksumError('raw(deadbeef)')).toBeNull();
  });

  it('finds a typo in the body or the checksum', () => {
    expect(checksumError('raw(deadbeee)#89f8spxm')).toMatch(/checksum is wrong/);
    expect(checksumError('raw(deadbeef)#89f8spxn')).toMatch(/checksum is wrong/);
  });
});

describe('base58', () => {
  it('round-trips an extended key and refuses a typo', () => {
    const payload = base58CheckDecode(xpubA);
    expect(payload?.length).toBe(78);
    expect(base58CheckEncode(payload as Uint8Array)).toBe(xpubA);
    expect(base58CheckDecode(`${xpubA.slice(0, -1)}9`)).toBeNull();
  });

  it('reads SLIP-0132 keys as xpub and tpub', () => {
    expect(canonicalXpub(reversion(xpubA, 0x04b24746))).toBe(xpubA);
    expect(canonicalXpub(reversion(xpubA, 0x02575483))).toBe(tpubA);
    expect(canonicalXpub(xprvA)).toBeNull();
  });
});

describe('holdsPrivateKey', () => {
  it('finds extended and WIF private keys only', () => {
    expect(holdsPrivateKey(`wpkh(${xprvA}/0/*)`)).toBe(true);
    expect(holdsPrivateKey('wpkh(cVpF924EspNh8KjYsfhgY96mmxvT6DgdWiTYMtMjuM74hJaU5psW)')).toBe(true);
    expect(holdsPrivateKey(`wpkh([d34db33f/84'/0'/0']${xpubA}/0/*)`)).toBe(false);
  });
});

describe('parseDescriptor', () => {
  it('reads a 2-of-3 wsh sortedmulti and keeps the key order', () => {
    const body = `wsh(sortedmulti(2,[aaaaaaaa/48'/1'/0'/2']${tpubB}/0/*,[bbbbbbbb/48h/1h/0h/2h]${tpubA}/<0;1>/*,${tpubC}/0/*))`;
    const policy = parseDescriptor(withChecksum(body));
    if (typeof policy === 'string') {
      throw new Error(policy);
    }
    expect(policy).toMatchObject({ multisig: true, scriptType: 'wsh', m: 2, n: 3 });
    expect(policy.keys.map((k) => k.xpub)).toEqual([tpubB, tpubA, tpubC]);
    expect(policy.keys[1]).toEqual({ xpub: tpubA, fingerprint: 'bbbbbbbb', originPath: "48'/1'/0'/2'" });
    expect(policy.keys[2]).toEqual({ xpub: tpubC, fingerprint: '', originPath: '' });
  });

  it('reads each script wrapper', () => {
    const k = `${tpubA}/0/*`;
    const two = `${tpubA}/0/*,${tpubB}/0/*`;
    const cases: [string, string, boolean][] = [
      [`wpkh(${k})`, 'wpkh', false],
      [`sh(wpkh(${k}))`, 'sh-wpkh', false],
      [`pkh(${k})`, 'pkh', false],
      [`tr(${k})`, 'tr', false],
      [`sh(wsh(sortedmulti(1,${two})))`, 'sh-wsh', true],
      [`sh(sortedmulti(2,${two}))`, 'sh', true],
      [`tr(${numsInternalKey},sortedmulti_a(1,${two}))`, 'tr', true],
    ];
    for (const [text, scriptType, multisig] of cases) {
      expect(parseDescriptor(text)).toMatchObject({ scriptType, multisig });
    }
  });

  it('enforces the m-of-n rules', () => {
    const two = `${tpubA}/0/*,${tpubB}/0/*`;
    expect(parseDescriptor(`wsh(sortedmulti(3,${two}))`)).toMatch(/threshold 3 does not fit 2 keys/);
    expect(parseDescriptor(`wsh(sortedmulti(0,${two}))`)).toMatch(/threshold 0/);
    expect(parseDescriptor(`wsh(sortedmulti(2))`)).toMatch(/needs a threshold and at least one key/);
  });

  it('refuses what it cannot read', () => {
    expect(parseDescriptor(`wpkh(${tpubA}/0/*)#aaaaaaaa`)).toMatch(/checksum is wrong/);
    expect(parseDescriptor(`wsh(multi(1,${tpubA}/0/*))`)).toMatch(/sortedmulti/);
    expect(parseDescriptor(`wpkh(${xprvA}/0/*)`)).toMatch(/private key/);
    expect(parseDescriptor(`wpkh(${tpubA}/1/2/0/*)`)).toMatch(/more steps/);
    expect(parseDescriptor(`wpkh(${tpubA.slice(0, -1)}9/0/*)`)).toMatch(/not a valid extended public key/);
    expect(parseDescriptor(`wpkh([zzzz/84']${tpubA}/0/*)`)).toMatch(/fingerprint/);
  });

  it('joins a receive and change pair, in either order', () => {
    const receive = withChecksum(`wpkh(${tpubA}/0/*)`);
    const change = withChecksum(`wpkh(${tpubA}/1/*)`);
    expect(joinDescriptorPair(`${change}\n${receive}`)).toEqual({ descriptor: `wpkh(${tpubA}/0/*)` });
    expect(joinDescriptorPair(`${receive} ${withChecksum(`wpkh(${tpubB}/1/*)`)}`)).toHaveProperty('error');
    expect(parseDescriptor(`receive:${receive} change:${change}`)).toMatchObject({ scriptType: 'wpkh', n: 1 });
  });
});
