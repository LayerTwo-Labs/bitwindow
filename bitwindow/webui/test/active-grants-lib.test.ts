// @vitest-environment node

import { IDBFactory } from 'fake-indexeddb';
import { describe, expect, it, vi } from 'vitest';
import { findSidechain, type Sidechain, sidechainsByName } from '@/lib/connect/active';
import { type Grant, indexedDbGrants } from '@/lib/connect/grants';
import { type ConnectChain, type ConnectNetwork, type ConnectRequest, errorCode, parseRequest } from '@/lib/connect/protocol';
import { type ConnectDeps, handleRequest, type Prompt } from '@/lib/connect/service';

const site = 'https://sidepot.cash';
const identityKey = '01'.repeat(32);

const connect = (...chains: string[]): ConnectRequest => ({ method: 'connect', params: { chains } });
const address = (chain: ConnectChain): ConnectRequest => ({ method: 'getAddress', params: { chain } });
const pay = (chain: ConnectChain): ConnectRequest => ({ method: 'sendTransfer', params: { chain, to: 'receiver', amountSats: 1_000n } });
const thunder = (slot: number): Sidechain => ({ title: 'Thunder', slot });

function setup(active: Sidechain[], network: ConnectNetwork = 'signet') {
  const live = { active };
  const prompts: Prompt[] = [];
  const grants = indexedDbGrants('active-grants', new IDBFactory());
  const activeSidechains = vi.fn(async () => live.active);
  const newAddress = vi.fn(async () => 'address');
  const siteKeys = vi.fn(async () => new Uint8Array(32).fill(1));
  const preview = async () => ({ feeSats: 1n, totalSats: 1_001n });
  const wallet = { previewSend: vi.fn(preview), send: vi.fn(async () => 'wallet') };
  const siteWallet = { previewSend: vi.fn(preview), send: vi.fn(async () => 'site') };
  const onGrant = vi.fn();
  let whileAsked = () => {};
  const deps = {
    origin: site,
    network,
    walletId: 'w1',
    wallet: {
      ...wallet,
      connect: { ...siteWallet, activeSidechains, newAddress, siteKeys, watchSites: async () => {}, owns: () => false },
      feeRate: async () => 3,
    },
    grants,
    sites: { locked: (work: () => unknown) => work() },
    ask: async (prompt: Prompt) => {
      prompts.push(prompt);
      whileAsked();
      return true;
    },
    onGrant,
    now: () => 1,
  } as unknown as ConnectDeps;
  return {
    live,
    prompts,
    activeSidechains,
    newAddress,
    siteKeys,
    wallet,
    siteWallet,
    onGrant,
    call: (request: ConnectRequest) => handleRequest(deps, request),
    saved: async () => (await grants.get('w1', site))?.chains,
    save: (...chains: string[]) => grants.put({ origin: site, walletId: 'w1', chains, identityKey, createdAt: 1 } satisfies Grant),
    /** Sets the active list while the approve screen shows. */
    changeWhileAsked: (next: Sidechain[]) => {
      whileAsked = () => {
        live.active = next;
      };
    },
  };
}

const unsupported = { code: errorCode.chainUnsupported };
const unauthorized = { code: errorCode.unauthorized };

describe('active sidechains', () => {
  it('omits a duplicate title, an "l1" title, an empty title and a bad slot', () => {
    const list = [
      { title: ' BitNames ', slot: 0 },
      { title: 'Thunder', slot: 1 },
      { title: 'THUNDER', slot: 2 },
      { title: 'L1', slot: 3 },
      { title: ' ', slot: 4 },
      { title: 'High', slot: 256 },
      { title: 'Low', slot: -1 },
      { title: 'Part', slot: 1.5 },
    ];
    expect([...sidechainsByName(list)]).toEqual([['bitnames', { title: 'BitNames', slot: 0 }]]);
    expect(findSidechain(list, 'bitnames')).toEqual({ title: 'BitNames', slot: 0 });
    expect(findSidechain(list, 'sidepot')).toBeUndefined();
    for (const name of ['thunder', 'high', 'l1']) {
      expect(() => findSidechain(list, name)).toThrow('no single valid slot');
    }
  });
});

describe('connect with active chains', () => {
  it.each([
    ['signet', [{ title: 'BitNames', slot: 0 }, { title: 'BitAssets', slot: 4 }], ['l1', 'bitassets', 'bitnames']],
    ['ecash', [{ title: 'Sidepot', slot: 0 }, { title: 'Other Chain', slot: 200 }], ['l1', 'other chain', 'sidepot']],
  ] as const)('grants the sidechains of the %s enforcer', async (network, active, chains) => {
    const t = setup([...active], network);
    const all = ['BITNAMES', 'bitassets', 'SidePot', 'other chain', 'L1', 'l1'];
    expect(await t.call(connect(...all))).toEqual({ network, chains, identityKey });
    expect(t.prompts).toMatchObject([{ kind: 'connect', chains, sidechains: expect.arrayContaining([...active]) }]);
    expect(await t.saved()).toEqual(chains);
  });

  it('takes a long list and a long title from a site', () => {
    const chains = [...Array.from({ length: 256 }, (_, i) => `chain ${i}`), 'x'.repeat(255)];
    expect(parseRequest('connect', { chains })).toEqual(connect(...chains));
    expect(() => parseRequest('connect', { chains: [...chains, 'l1'] })).toThrow();
  });

  it('never takes a sidechain with the title "L1" as L1', async () => {
    const t = setup([{ title: 'L1', slot: 3 }]);
    await t.call(connect('l1', 'thunder'));
    expect(t.prompts).toEqual([{ kind: 'connect', chains: ['l1'] }]);
  });

  it('omits a title that two slots have', async () => {
    const t = setup([thunder(1), thunder(2)]);
    expect(await t.call(connect('l1', 'thunder'))).toMatchObject({ chains: ['l1'] });
    expect(await t.saved()).toEqual(['l1']);
  });

  it('refuses a connect to an inactive chain alone with no prompt', async () => {
    const t = setup([]);
    await expect(t.call(connect('thunder'))).rejects.toMatchObject(unsupported);
    expect(t.prompts).toEqual([]);
  });

  it.each([
    ['stops', []],
    ['moves to another slot', [thunder(4)]],
    ['gives its slot to another chain', [{ title: 'Sidepot', slot: 0 }]],
  ])('grants only L1 when Thunder %s during the approval', async (_, next) => {
    const t = setup([thunder(0)]);
    t.changeWhileAsked(next);
    expect(await t.call(connect('l1', 'thunder', 'sidepot'))).toMatchObject({ chains: ['l1'] });
    expect(await t.saved()).toEqual(['l1']);
    expect(t.onGrant).toHaveBeenCalledWith(expect.objectContaining({ chains: ['l1'] }));
  });

  it('stores nothing when Thunder alone stops during the approval', async () => {
    const t = setup([thunder(0)]);
    t.changeWhileAsked([]);
    await expect(t.call(connect('thunder'))).rejects.toMatchObject(unsupported);
    expect(t.siteKeys).not.toHaveBeenCalled();
    expect(await t.saved()).toBeUndefined();
  });
});

describe('a saved grant with active chains', () => {
  it('reads the live list on each connect', async () => {
    const t = setup([thunder(0)]);
    await t.save('l1', 'thunder');
    expect(await t.call(connect('l1'))).toMatchObject({ chains: ['l1', 'thunder'] });
    t.live.active = [];
    expect(await t.call(connect('l1', 'thunder'))).toMatchObject({ chains: ['l1'] });
    t.live.active = [thunder(4)];
    expect(await t.call(connect('thunder'))).toMatchObject({ chains: ['l1', 'thunder'] });
    expect(t.activeSidechains).toHaveBeenCalledTimes(3);
    expect(t.prompts).toEqual([]);
  });

  it('gives the next chain in a slot no access', async () => {
    const t = setup([thunder(0)]);
    await t.save('l1', 'thunder');
    t.live.active = [{ title: 'BitNames', slot: 0 }];
    await expect(t.call(address('bitnames'))).rejects.toMatchObject(unauthorized);
    await expect(t.call(address('thunder'))).rejects.toMatchObject(unsupported);
    expect(await t.call(connect('l1'))).toMatchObject({ chains: ['l1'] });
    await t.call(connect('bitnames'));
    expect(t.prompts).toEqual([{ kind: 'connect', chains: ['bitnames'], sidechains: [{ title: 'BitNames', slot: 0 }] }]);
    expect(t.onGrant).toHaveBeenCalledWith(expect.objectContaining({ chains: ['l1', 'bitnames'] }));
    expect(await t.call(address('bitnames'))).toEqual({ address: 'address' });
  });

  it('grants Sidepot access without payment actions', async () => {
    const t = setup([{ title: 'Sidepot', slot: 7 }]);
    await t.save('l1');
    expect(await t.call(connect('sidepot'))).toMatchObject({ chains: ['l1', 'sidepot'] });
    expect(t.siteKeys).not.toHaveBeenCalled();
    for (const params of [{ chain: 'sidepot' }, { chain: 'sidepot', to: 'a', amount: '1' }]) {
      expect(() => parseRequest('to' in params ? 'sendTransfer' : 'getAddress', params)).toThrow(expect.objectContaining(unsupported));
    }
  });
});

describe('addresses and payments on active chains', () => {
  it.each([
    ['thunder', 'Thunder', 'wallet'],
    ['bitnames', 'BitNames', 'site'],
    ['truthcoin', 'Truthcoin', 'site'],
  ] as const)('pays and gives an address on %s at slot 0', async (chain, title, sender) => {
    const t = setup([{ title, slot: 0 }]);
    await t.save(chain);
    expect(await t.call(address(chain))).toEqual({ address: 'address' });
    expect(await t.call(pay(chain))).toEqual({ txid: sender });
    expect(t.prompts).toMatchObject([{ kind: 'payment', chain, sidechain: { title, slot: 0 }, feeSats: 1n, totalSats: 1_001n }]);
    const [used, other] = sender === 'wallet' ? [t.wallet, t.siteWallet] : [t.siteWallet, t.wallet];
    expect(used.previewSend).toHaveBeenCalledOnce();
    expect(other.previewSend).not.toHaveBeenCalled();
    expect(other.send).not.toHaveBeenCalled();
  });

  it.each(['thunder', 'bitnames', 'truthcoin'] as const)('refuses %s while it is inactive', async (chain) => {
    const t = setup([]);
    await t.save('l1', chain);
    await expect(t.call(address(chain))).rejects.toMatchObject(unsupported);
    await expect(t.call(pay(chain))).rejects.toMatchObject(unsupported);
    expect(t.newAddress).not.toHaveBeenCalled();
    expect(t.prompts).toEqual([]);
  });

  it.each([
    ['thunder', 'Thunder'],
    ['bitnames', 'BitNames'],
    ['truthcoin', 'Truthcoin'],
  ] as const)('sends no %s payment when the chain stops or moves during the approval', async (chain, title) => {
    for (const next of [[], [{ title, slot: 4 }]]) {
      const t = setup([{ title, slot: 0 }]);
      await t.save(chain);
      t.changeWhileAsked(next);
      await expect(t.call(pay(chain))).rejects.toMatchObject(unsupported);
      expect(t.prompts).toHaveLength(1);
      expect(t.wallet.send).not.toHaveBeenCalled();
      expect(t.siteWallet.send).not.toHaveBeenCalled();
    }
  });

  it('refuses a sidechain but not L1 when the list does not load', async () => {
    const t = setup([thunder(0)]);
    await t.save('l1', 'thunder');
    t.activeSidechains.mockRejectedValue(new Error('no enforcer'));
    await expect(t.call(address('thunder'))).rejects.toMatchObject({ code: errorCode.internal });
    await expect(t.call(pay('thunder'))).rejects.toMatchObject({ code: errorCode.internal });
    expect(await t.call(address('l1'))).toEqual({ address: 'address' });
    expect(await t.call(pay('l1'))).toEqual({ txid: 'wallet' });
    expect(t.wallet.previewSend).toHaveBeenCalledWith('l1', 'receiver', 1_000n, 3);
    expect(t.wallet.send).toHaveBeenCalledWith('l1', 'receiver', 1_000n, 3);
  });
});
