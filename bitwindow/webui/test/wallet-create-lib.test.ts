import { createClient, createRouterTransport } from '@connectrpc/connect';
import { describe, expect, it } from 'vitest';
import { NodeMode, WalletManagerService, WalletType } from '@/gen/walletmanager/v1/walletmanager_pb';
import { withChecksum } from '@/lib/descriptor';
import {
  addKey,
  changeQuorum,
  changeScript,
  coldcardConfig,
  coreImportCommand,
  defaultProvider,
  descriptorPreview,
  effectiveProvider,
  emptyKeystore,
  importDescriptor,
  importMultisigConfig,
  type Keystore,
  keysError,
  keystoreFromRaw,
  maxCosigners,
  keystoresFromPolicy,
  parseKeyFile,
  type Quorum,
  quorumLabel,
  removeKey,
  replaceKey,
} from '@/lib/wallet-create';
import { tpubA, tpubB, tpubC, xprvA } from './descriptor-keys';

const one: Quorum = { m: 1, n: 1, scriptType: 'wpkh', keystores: [emptyKeystore(0)], selected: 0 };
const key = (xpub: string, extra: Partial<Keystore> = {}): Keystore => ({ owner: 'Key', xpub, derivationPath: '', ...extra });

describe('quorum rules', () => {
  it('makes a second key a 2-of-2 native segwit multisig and selects it', () => {
    const q = addKey(one);
    expect(q).toMatchObject({ m: 2, n: 2, scriptType: 'wsh', selected: 1 });
    expect(q.keystores.map((k) => k.owner)).toEqual(['Key 1', 'Key 2']);
    expect(addKey(q)).toMatchObject({ m: 2, n: 3, scriptType: 'wsh' });
  });

  it('stops at the most cosigners', () => {
    let q = one;
    for (let i = 0; i < 20; i++) {
      q = addKey(q);
    }
    expect(q.n).toBe(maxCosigners);
  });

  it('keeps m between 1 and n', () => {
    const q = addKey(addKey(one));
    expect(changeQuorum(q, 5, 3).m).toBe(3);
    expect(changeQuorum(q, 0, 3).m).toBe(1);
    expect(changeQuorum(q, 2, 99).n).toBe(maxCosigners);
  });

  it('turns back to single-sig at one key and renames the default names', () => {
    let q = addKey(addKey(one));
    q = { ...q, keystores: q.keystores.map((k, i) => (i === 2 ? { ...k, owner: 'Alice' } : k)) };
    q = removeKey(q, 0);
    expect(q.keystores.map((k) => k.owner)).toEqual(['Key 1', 'Alice']);
    expect(q).toMatchObject({ m: 2, n: 2, scriptType: 'wsh' });
    q = removeKey(q, 1);
    expect(q).toMatchObject({ m: 1, n: 1, scriptType: 'wpkh', selected: 0 });
    expect(removeKey(q, 0)).toBe(q);
  });

  it('marks held keys to derive again when the script changes', () => {
    const q: Quorum = {
      ...addKey(one),
      keystores: [key(tpubA, { mnemonic: 'seed', derivationPath: "m/48'/1'/0'/2'" }), key(tpubB, { originPath: "48'/1'/0'/2'" })],
    };
    const next = changeScript(q, 'sh-wsh');
    expect(next.keystores[0]).toMatchObject({ stale: true, derivationPath: '' });
    expect(next.keystores[1].stale).toBeUndefined();
  });

  it('labels the quorum', () => {
    expect(quorumLabel(2, 3)).toBe('Require 2 signatures to move funds, out of 3 keys total');
    expect(quorumLabel(1, 1)).toBe('Require 1 signature to move funds, out of 1 key total');
  });
});

describe('keysError', () => {
  it('needs every slot filled with a different key', () => {
    expect(keysError([key(tpubA), key('')])).toBe('Add a key to every cosigner slot');
    expect(keysError([key(tpubA), key(tpubA)])).toBe('Each cosigner must use a different key');
    expect(keysError([key(tpubA), key(tpubB)])).toBeNull();
  });
});

describe('descriptorPreview', () => {
  it('builds the policy with origins and slot names', () => {
    const q: Quorum = {
      m: 2,
      n: 3,
      scriptType: 'wsh',
      selected: 0,
      keystores: [key(tpubA, { fingerprint: 'aaaaaaaa', originPath: "48'/1'/0'/2'" }), key(tpubB), { ...emptyKeystore(2) }],
    };
    expect(descriptorPreview(q)).toBe(`wsh(sortedmulti(2,[aaaaaaaa/48'/1'/0'/2']${tpubA},${tpubB},Key3))`);
    expect(descriptorPreview({ ...q, scriptType: 'sh-wsh' })).toMatch(/^sh\(wsh\(sortedmulti\(2,/);
    expect(descriptorPreview({ ...q, scriptType: 'tr' })).toMatch(/^tr\(50929b74.*,sortedmulti_a\(2,/);
    expect(descriptorPreview({ ...one, scriptType: 'pkh', keystores: [key(tpubA)] })).toBe(`pkh(${tpubA})`);
  });
});

describe('provider', () => {
  it('falls back to Electrum where Bitcoin Core cannot serve', () => {
    expect(defaultProvider(NodeMode.FULL)).toBe('core');
    expect(defaultProvider(NodeMode.LIGHT)).toBe('electrum');
    expect(effectiveProvider('core', false, 'tr', true)).toBe('electrum');
    expect(effectiveProvider('core', true, 'tr', true)).toBe('core');
    expect(effectiveProvider('core', false, 'wsh', false)).toBe('electrum');
  });
});

describe('keys from text and files', () => {
  it('reads a pasted key with its origin', () => {
    expect(keystoreFromRaw(`[d34db33f/48'/1'/0'/2']${tpubA}`, 'Bob', 'xpub')).toMatchObject({
      owner: 'Bob',
      xpub: tpubA,
      fingerprint: 'd34db33f',
      originPath: "48'/1'/0'/2'",
      derivationPath: "m/48'/1'/0'/2'",
    });
    expect(keystoreFromRaw('not a key', 'Bob', 'xpub')).toBeNull();
  });

  it('drops the private key of a replaced public key', () => {
    expect(replaceKey(key(tpubA, { xprv: xprvA }), tpubB)).toMatchObject({ xpub: tpubB, xprv: undefined });
  });

  it('picks the key of the policy out of a Coldcard export', () => {
    const file = JSON.stringify({
      xfp: 'ABCD1234',
      bip84: { xpub: tpubA, deriv: "m/84'/1'/0'", name: 'p2wpkh' },
      bip48_2: { xpub: tpubB, deriv: "m/48'/1'/0'/2'", name: 'p2wsh' },
    });
    expect(parseKeyFile(file, 'wsh', 'Key 2')).toMatchObject({ xpub: tpubB, fingerprint: 'ABCD1234', originPath: "48'/1'/0'/2'" });
    expect(parseKeyFile(file, 'wpkh', 'Key 2')).toMatchObject({ xpub: tpubA });
    expect(parseKeyFile('{broken', 'wsh', 'Key 2')).toBeNull();
  });
});

describe('keystoresFromPolicy', () => {
  it('keeps a known key and gives it the origin it lacks', () => {
    const held = key(tpubA, { mnemonic: 'words', fingerprint: '11111111', originPath: "48'/1'/0'/2'" });
    const [a, b] = keystoresFromPolicy(
      [
        { xpub: tpubA, fingerprint: '22222222', originPath: "48'/1'/9'/2'" },
        { xpub: tpubB, fingerprint: '33333333', originPath: "48'/1'/0'/2'" },
      ],
      [held, key(tpubB, { owner: 'Bob' })],
    );
    expect(a).toBe(held);
    expect(b).toMatchObject({ owner: 'Bob', fingerprint: '33333333', originPath: "48'/1'/0'/2'", derivationPath: "m/48'/1'/0'/2'" });
  });
});

describe('export', () => {
  it('writes the Coldcard file and the Core import command', () => {
    const keys = [key(tpubA, { fingerprint: 'aaaaaaaa', originPath: "48'/1'/0'/2'" }), key(tpubB, { fingerprint: 'bbbbbbbb' })];
    expect(coldcardConfig(2, 2, 'wsh', keys, 'my wallet!')).toBe(
      `# Coldcard Multisig setup file\nName: mywallet\nPolicy: 2 of 2\nFormat: P2WSH\n\nDerivation: m/48'/1'/0'/2'\nAAAAAAAA: ${tpubA}\nBBBBBBBB: ${tpubB}\n`,
    );
    expect(coldcardConfig(2, 2, 'tr', keys, 'w')).toBeNull();
    expect(coldcardConfig(2, 2, 'wsh', [key(tpubA), key(tpubB)], 'w')).toBeNull();
    expect(coreImportCommand({ receiveDescriptor: 'R', changeDescriptor: 'C', rescanFrom: 7n })).toBe(
      `importdescriptors '[{"desc":"R","active":true,"internal":false,"timestamp":7,"range":[0,999]},{"desc":"C","active":true,"internal":true,"timestamp":7,"range":[0,999]}]'`,
    );
  });
});

type Call = { method: string; req: Record<string, unknown>; header: string | null };

function fakeWallet(policy: Record<string, unknown> = {}) {
  const calls: Call[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      validateDescriptor(req, ctx) {
        calls.push({ method: 'validate', req: { ...req }, header: ctx.requestHeader.get('X-Wallet-Password') });
        return policy;
      },
      parseMultisigConfig(req) {
        calls.push({ method: 'config', req: { ...req }, header: null });
        return { m: 2, n: 2, scriptType: '', cosigners: [{ xpub: tpubA }, { xpub: tpubB }] };
      },
      createMultisigWallet(req, ctx) {
        calls.push({ method: 'multisig', req: { ...req }, header: ctx.requestHeader.get('X-Wallet-Password') });
        return { walletId: 'm', receiveDescriptor: 'r', changeDescriptor: 'c' };
      },
      generateWallet(req, ctx) {
        calls.push({ method: 'generate', req: { ...req }, header: ctx.requestHeader.get('X-Wallet-Password') });
        return { walletId: 'g' };
      },
      createElectrumWallet(req) {
        calls.push({ method: 'electrum', req: { ...req }, header: null });
        return { walletId: 'e' };
      },
      createWatchOnlyWallet(req, ctx) {
        calls.push({ method: 'watch', req: { ...req }, header: ctx.requestHeader.get('X-Wallet-Password') });
        return { walletId: 'w' };
      },
    });
  });
  return { calls, client: createClient(WalletManagerService, transport) };
}

const opts = (provider: 'core' | 'electrum') => ({
  taken: ['wallet1'],
  provider,
  callOptions: { headers: { 'X-Wallet-Password': 'cGFzcw==' } },
});

describe('importDescriptor', () => {
  it('makes no call for a wrong checksum', async () => {
    const w = fakeWallet();
    await expect(importDescriptor(w.client, `wpkh(${tpubA}/0/*)#aaaaaaaa`, opts('core'))).rejects.toThrow(/checksum is wrong/);
    expect(w.calls).toEqual([]);
  });

  it('makes a multisig wallet with the private keys and the password on each call', async () => {
    const w = fakeWallet({
      multisig: true,
      scriptType: 'wsh',
      m: 2,
      n: 3,
      keys: [{ xpub: tpubA, fingerprint: 'aaaaaaaa', originPath: "48'/1'/0'/2'", xprv: xprvA }, { xpub: tpubB }, { xpub: tpubC }],
    });
    const made = await importDescriptor(w.client, 'wsh(sortedmulti(2,...))', opts('core'));
    expect(made.name).toBe('wallet2');
    expect(w.calls.map((c) => [c.method, c.header])).toEqual([
      ['validate', 'cGFzcw=='],
      ['multisig', 'cGFzcw=='],
    ]);
    const req = w.calls[1].req as { m: number; n: number; walletType: WalletType; cosigners: { xpub: string; xprv: string }[] };
    expect(req).toMatchObject({ m: 2, n: 3, walletType: WalletType.BITCOIN_CORE });
    expect(req.cosigners.map((c) => [c.xpub, c.xprv])).toEqual([
      [tpubA, xprvA],
      [tpubB, ''],
      [tpubC, ''],
    ]);
  });

  it('keeps a private single-sig descriptor as a spending wallet', async () => {
    const w = fakeWallet({ scriptType: 'wpkh', m: 1, n: 1, keys: [{ xpub: tpubA, xprv: xprvA }], descriptor: 'D' });
    await importDescriptor(w.client, withChecksum(`wpkh(${xprvA}/0/*)`), opts('core'));
    expect(w.calls[1]).toMatchObject({ method: 'generate', req: { name: 'wallet2', privateDescriptor: 'D' } });
  });

  it('watches a public single-sig descriptor', async () => {
    const core = fakeWallet({ scriptType: 'sh-wpkh', m: 1, n: 1, keys: [{ xpub: tpubA }], descriptor: 'D' });
    await importDescriptor(core.client, 'D', opts('core'));
    expect(core.calls[1]).toMatchObject({ method: 'watch', req: { xpubOrDescriptor: 'D' } });
    const electrum = fakeWallet({ scriptType: 'sh-wpkh', m: 1, n: 1, keys: [{ xpub: tpubA }], descriptor: 'D' });
    await importDescriptor(electrum.client, 'D', opts('electrum'));
    expect(electrum.calls[1]).toMatchObject({ method: 'electrum', req: { xpubOrDescriptor: 'D', scriptType: 'nested-segwit' } });
  });

  it('makes a native segwit multisig from a config file with no script type', async () => {
    const w = fakeWallet();
    const made = await importMultisigConfig(w.client, 'Policy: 2 of 2', opts('electrum'));
    expect(made.multisig?.created.walletId).toBe('m');
    expect(w.calls[1].req).toMatchObject({ scriptType: 'wsh', walletType: WalletType.ELECTRUM });
  });
});
