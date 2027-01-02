// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create, type MessageInitShape, toBinary } from '@bufbuild/protobuf';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it, vi } from 'vitest';
import { ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { Chain, UtxoSchema, WalletTransactionSchema } from '@/gen/web/v1/chain_pb';
import { ConnectSiteSchema, UserDataItemSchema } from '@/gen/web/v1/user_data_pb';
import { WalletSeedSchema } from '@/gen/web/v1/wallet_data_pb';
import { WatchEventSchema } from '@/gen/web/v1/watch_pb';
import { accountLimit, addressGap, paymentAccount } from '@/lib/connect/accounts';
import { type Grant, indexedDbGrants } from '@/lib/connect/grants';
import { ConnectHost } from '@/lib/connect/host';
import {
  type ConnectRequest,
  channel,
  errorCode,
  parseSiteMessage,
  SiteError,
  signInText,
  siteOrigin,
  type WalletMessage,
} from '@/lib/connect/protocol';
import { type ConnectDeps, handleRequest, type Prompt } from '@/lib/connect/service';
import { siteRecords, vaultSiteAddresses } from '@/lib/connect/site-addresses';
import { fromBase58, parseTransaction } from '@/lib/solana-tx';
import { indexedDbChatKeys, indexedDbDeviceKeys, signIn, type VaultDeps } from '@/lib/wallet';
import { bitnamesAddressText } from '@/lib/wallet/browser-bitnames';
import { BrowserWallet, thunderAddressText, truthcoinAddressText } from '@/lib/wallet/browser-wallet';
import { fromBase64Url, toBase64, toHex } from '@/lib/wallet/bytes';
import { type BrowserWalletApi, InsufficientFunds, type SiteRecord } from '@/lib/wallet/types';
import type { SeedSource } from '@/lib/wallet/vault';
import {
  bitnamesEncryptionXpubkey,
  connectL1Addresses,
  connectSidechainAddresses,
  connectSiteAccount,
  connectSiteKey,
  connectThunderAddresses,
  l1Addresses,
  loadWalletCore,
  signSiteMessageBip322,
  solanaSign,
  thunderDepositAddress,
} from '@/lib/wallet-core';
import { accountWithWallet, FakeAuthenticator, WebApiDouble } from './web-api-double';

const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const site = 'https://sidepot.cash';
const otherSite = 'https://other.example';
const otherL1 = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

const message = (method: string, params: unknown, id = '1') => parseSiteMessage({ channel, type: 'request', id, method, params });

const refusal = (method: string, params: unknown) => {
  const parsed = message(method, params);
  return parsed?.kind === 'badRequest' ? parsed.error.code : parsed?.kind;
};

describe('connect protocol', () => {
  it('parses each method with typed fields', () => {
    expect(message('sendTransfer', { chain: 'l1', to: otherL1, amount: '25000' })).toEqual({
      kind: 'request',
      id: '1',
      request: { method: 'sendTransfer', params: { chain: 'l1', to: otherL1, amountSats: 25_000n } },
    });
    expect(message('signIn', { statement: 'Sign in to Sidepot', nonce: 'abcd1234' })?.kind).toBe('request');
    expect(message('signAddressMessage', { chain: 'l1', address: otherL1, message: 'line one\nline two' })?.kind).toBe('request');
    expect(parseSiteMessage({ channel, type: 'hello' })).toEqual({ kind: 'hello' });
  });

  it('refuses an unknown field, a missing field and a wrong type with -32602', () => {
    expect(refusal('getAddress', { chain: 'l1', extra: 1 })).toBe(errorCode.invalidParams);
    expect(refusal('getAddress', {})).toBe(errorCode.invalidParams);
    expect(refusal('getAddress', { chain: 9 })).toBe(errorCode.invalidParams);
    expect(refusal('getAddress', ['l1'])).toBe(errorCode.invalidParams);
    expect(refusal('signIn', { statement: 'a\u0007b', nonce: 'abcd1234' })).toBe(errorCode.invalidParams);
    expect(refusal('signIn', { statement: 'x', nonce: 'short' })).toBe(errorCode.invalidParams);
    expect(refusal('signAddressMessage', { chain: 'l1', address: otherL1, message: '' })).toBe(errorCode.invalidParams);
  });

  it('refuses a bad amount', () => {
    for (const amount of ['0', '-1', '+1', '01', '1.5', ' 1', '1e3', '9223372036854775808', 1000]) {
      expect(refusal('sendTransfer', { chain: 'l1', to: otherL1, amount })).toBe(errorCode.invalidParams);
    }
    expect(refusal('sendTransfer', { chain: 'l1', to: otherL1, amount: '9223372036854775807' })).toBe('request');
  });

  it('refuses an unknown method with 4200 and an unknown chain with 4901', () => {
    expect(refusal('signBytes', { hex: '00' })).toBe(errorCode.unsupportedMethod);
    expect(refusal('getAddress', { chain: 'zside' })).toBe(errorCode.chainUnsupported);
    expect(refusal('signAddressMessage', { chain: 'thunder', address: otherL1, message: 'x' })).toBe(errorCode.chainUnsupported);
  });

  it('ignores a message of another channel or with a bad id', () => {
    expect(parseSiteMessage({ channel: 'other/1', type: 'hello' })).toBeUndefined();
    expect(parseSiteMessage({ channel, type: 'request', id: '', method: 'connect', params: { chains: ['l1'] } })).toBeUndefined();
    expect(parseSiteMessage({ channel, type: 'request', id: 'x'.repeat(65), method: 'connect', params: { chains: ['l1'] } })).toBeUndefined();
    expect(parseSiteMessage('hello')).toBeUndefined();
  });

  it('allows https and http on localhost only', () => {
    expect(siteOrigin('https://sidepot.cash')).toBe('https://sidepot.cash');
    expect(siteOrigin('http://localhost:5173')).toBe('http://localhost:5173');
    expect(siteOrigin('http://sidepot.cash')).toBeUndefined();
    expect(siteOrigin('null')).toBeUndefined();
    expect(siteOrigin('https://sidepot.cash/')).toBeUndefined();
    expect(siteOrigin('file:///tmp')).toBeUndefined();
  });

  it('writes the sign-in text in the EIP-4361 layout', () => {
    const text = signInText({
      origin: 'https://sidepot.cash:8443',
      identityKey: 'ab'.repeat(32),
      statement: 'Sign in to Sidepot',
      network: 'signet',
      nonce: 'abcd1234',
      issuedAt: new Date('2027-01-01T12:00:00.123Z'),
    });
    expect(text).toBe(
      [
        'sidepot.cash:8443 wants you to sign in with your BitWindow key:',
        'ab'.repeat(32),
        '',
        'Sign in to Sidepot',
        '',
        'URI: https://sidepot.cash:8443',
        'Version: 1',
        'Network: signet',
        'Nonce: abcd1234',
        'Issued At: 2027-01-01T12:00:00Z',
        'Expiration Time: 2027-01-01T12:10:00Z',
      ].join('\n'),
    );
  });
});

class FakeWindow {
  readonly listeners = new Set<(event: { data: unknown; origin: string; source: unknown }) => void>();
  readonly sent: { message: WalletMessage; target: string }[] = [];
  readonly opener = { postMessage: (message: WalletMessage, target: string) => this.sent.push({ message, target }) };
  addEventListener(_type: string, listener: (event: { data: unknown; origin: string; source: unknown }) => void) {
    this.listeners.add(listener);
  }
  removeEventListener(_type: string, listener: (event: { data: unknown; origin: string; source: unknown }) => void) {
    this.listeners.delete(listener);
  }
  post(data: unknown, origin = site, source: unknown = this.opener) {
    for (const listener of this.listeners) {
      listener({ data, origin, source });
    }
  }
  responses() {
    return this.sent.flatMap(({ message, target }) => (message.type === 'response' ? [{ ...message, target }] : []));
  }
}

function startHost(handle: (origin: string, request: ConnectRequest) => Promise<never | { address: string }>) {
  const win = new FakeWindow();
  const host = new ConnectHost(win as unknown as Window, handle);
  host.start();
  return { win, host };
}

const getAddress = (id: string) => ({ channel, type: 'request', id, method: 'getAddress', params: { chain: 'l1' } });

describe('connect host', () => {
  it('says ready to any origin, then keeps the origin of the first hello', async () => {
    const handle = vi.fn(async () => ({ address: 'a' }));
    const { win, host } = startHost(handle);
    expect(win.sent).toEqual([{ message: { channel, type: 'ready' }, target: '*' }]);
    win.post({ channel, type: 'hello' });
    win.post({ channel, type: 'hello' }, otherSite);
    expect(host.origin()).toBe(site);
    win.post(getAddress('1'));
    await vi.waitFor(() => expect(win.responses()).toHaveLength(1));
    expect(win.responses()[0]).toMatchObject({ id: '1', result: { address: 'a' }, target: site });
    expect(handle).toHaveBeenCalledWith(site, { method: 'getAddress', params: { chain: 'l1' } });
  });

  it('ignores a wrong source and a wrong origin', async () => {
    const handle = vi.fn(async () => ({ address: 'a' }));
    const { win, host } = startHost(handle);
    win.post({ channel, type: 'hello' }, site, {});
    win.post({ channel, type: 'hello' }, 'http://sidepot.cash');
    expect(host.origin()).toBeUndefined();
    win.post({ channel, type: 'hello' });
    win.post(getAddress('1'), otherSite);
    win.post(getAddress('2'), site, {});
    win.post({ ...getAddress('3'), channel: 'other/1' });
    await new Promise((r) => setTimeout(r, 10));
    expect(handle).not.toHaveBeenCalled();
    expect(win.responses()).toEqual([]);
  });

  it('refuses a second open request with -32600', async () => {
    let finish: (value: { address: string }) => void = () => {};
    const { win } = startHost(
      () =>
        new Promise((resolve) => {
          finish = resolve;
        }),
    );
    win.post({ channel, type: 'hello' });
    win.post(getAddress('1'));
    win.post(getAddress('2'));
    expect(win.responses()).toMatchObject([{ id: '2', error: { code: errorCode.requestOpen } }]);
    finish({ address: 'a' });
    await vi.waitFor(() => expect(win.responses()).toHaveLength(2));
    expect(win.responses()[1]).toMatchObject({ id: '1', result: { address: 'a' } });
  });

  it('answers a bad request with its error, and hides an internal error', async () => {
    const { win } = startHost(async () => {
      throw new Error('tb1q secret detail');
    });
    win.post({ channel, type: 'hello' });
    win.post({ channel, type: 'request', id: '1', method: 'getAddress', params: { chain: 'l1', x: 1 } });
    win.post(getAddress('2'));
    await vi.waitFor(() => expect(win.responses()).toHaveLength(2));
    expect(win.responses()[0]).toMatchObject({ id: '1', error: { code: errorCode.invalidParams } });
    expect(win.responses()[1]).toMatchObject({ id: '2', error: { code: errorCode.internal, message: 'the wallet could not do the request' } });
  });

  it('answers an open request with 4900 when the popup closes', async () => {
    const { win, host } = startHost(() => new Promise(() => {}));
    win.post({ channel, type: 'hello' });
    win.post(getAddress('1'));
    host.stop();
    expect(win.responses()).toMatchObject([{ id: '1', error: { code: errorCode.disconnected } }]);
    win.post(getAddress('2'));
    expect(win.responses()).toHaveLength(1);
  });
});

describe('connect grants', () => {
  it('stores grants by wallet and origin', async () => {
    const grants = indexedDbGrants('test-grants', new IDBFactory());
    const grant: Grant = { origin: site, walletId: 'w1', chains: ['l1'], identityKey: 'ab'.repeat(32), createdAt: 1 };
    await grants.put(grant);
    await grants.put({ ...grant, walletId: 'w2' });
    await grants.put({ ...grant, origin: otherSite });
    expect(await grants.get('w1', site)).toEqual(grant);
    expect(await grants.get('w1', 'https://nobody.example')).toBeUndefined();
    expect((await grants.list('w1')).map((g) => g.origin).sort()).toEqual([otherSite, site]);
    await grants.delete('w1', site);
    expect(await grants.get('w1', site)).toBeUndefined();
    expect(await grants.get('w2', site)).toEqual({ ...grant, walletId: 'w2' });
  });
});

async function sha256d(raw: Uint8Array<ArrayBuffer>): Promise<Uint8Array<ArrayBuffer>> {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', await crypto.subtle.digest('SHA-256', raw)));
}

const seed = () => toBinary(WalletSeedSchema, create(WalletSeedSchema, { mnemonic }));
const siteL1 = (viewBytes: Uint8Array, origin: string, count: number) =>
  connectL1Addresses(viewBytes, origin, connectSiteAccount(viewBytes, seed(), origin), 0, count);
const startSlot = 9;
const siteThunder = (origin: string, index: number, slot = startSlot) => connectThunderAddresses(seed(), origin, index, 1, slot)[0];
const accountL1 = (viewBytes: Uint8Array, account: number, count: number) => siteL1(viewBytes, paymentAccount(account), count);
const accountThunder = (account: number, index: number, slot = startSlot) => siteThunder(paymentAccount(account), index, slot);

/** Makes the enforcer report Thunder at each of `slots`. */
function activate(server: WebApiDouble, ...slots: number[]) {
  server.sidechains = slots.map((slot) => create(ListSidechainsResponse_SidechainSchema, { slot, title: 'Thunder' }));
}

/** Pays `sats` to an L1 script. */
async function fundL1(server: WebApiDouble, script: Uint8Array, sats: bigint) {
  const value = new Uint8Array(8);
  new DataView(value.buffer).setBigUint64(0, sats, true);
  const raw = Uint8Array.from([2, 0, 0, 0, 1, ...new Uint8Array(32).fill(7), 0, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, 1, ...value, script.length, ...script, 0, 0, 0, 0]);
  const txid = await sha256d(raw);
  server.rawTransactions.set(toHex(txid), raw);
  server.utxos.push(create(UtxoSchema, { address: { chain: Chain.L1, value: script }, txid, vout: 0, valueSats: sats, height: 90 }));
}

function fundThunder(server: WebApiDouble, address: Uint8Array, sats: bigint) {
  const txid = new Uint8Array(32).fill(server.utxos.length + 1);
  server.utxos.push(
    create(UtxoSchema, {
      address: { chain: Chain.THUNDER, value: address },
      txid,
      vout: 0,
      valueSats: sats,
      height: 50,
      thunderOutpoint: { kind: { case: 'regular', value: { txid, vout: 0 } } },
    }),
  );
}

/** Sends the server state to the open Watch streams. */
function pushState(server: WebApiDouble) {
  const last = server.watchOpens.at(-1) ?? [];
  server.push(create(WatchEventSchema, { event: { case: 'state', value: server.state(last) } }));
}

/** The Solana RPC of the popup: a fixed simulation, and the transactions that it sent. */
function fakeSolana() {
  return {
    simulation: undefined as unknown,
    simulated: [] as { transaction: string; address: string }[],
    sent: [] as string[],
    async simulate(transaction: string, address: string) {
      this.simulated.push({ transaction, address });
      if (this.simulation === undefined) {
        throw new Error('the Solana RPC is not available');
      }
      return this.simulation;
    },
    async send(transaction: string) {
      this.sent.push(transaction);
      return '5VERv8NMvzbJMEkV8xnrLkEaWRtSz9CosKDYjCJjBRnbJLgp8uirBgmQpjKhoR4tjF3ZpRzrFmBV6UjKdiSZkQUW';
    },
  };
}

async function setup(network: ConnectDeps['network'] = 'signet') {
  const server = new WebApiDouble();
  const solana = fakeSolana();
  activate(server, startSlot);
  const auth = new FakeAuthenticator();
  const deps: VaultDeps = {
    transport: server.browser().transport,
    passkeys: auth,
    deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
    chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
  };
  const vault = await accountWithWallet(deps, 'Laptop', { name: 'Main', network: 'signet', mnemonic });
  const view = vault.wallets()[0];
  await fundL1(server, l1Addresses(view.viewBytes, false, 0, 1)[0].scriptPubkey, 100_000n);
  const wallet = await vault.openWallet(view.id);
  const grants = indexedDbGrants('bitwindow-connect', new IDBFactory());
  const prompts: Prompt[] = [];
  let answer = true;
  const depsFor = (origin: string): ConnectDeps => ({
    origin,
    network,
    solana,
    walletId: view.id,
    wallet,
    grants,
    sites: vaultSiteAddresses(vault, view.id),
    ask: async (prompt) => {
      prompts.push(prompt);
      return answer;
    },
    now: () => Date.parse('2027-01-01T12:00:00Z'),
  });
  const call = (request: ConnectRequest, origin = site, using: BrowserWalletApi = wallet) => handleRequest({ ...depsFor(origin), wallet: using }, request);
  const code = (request: ConnectRequest, origin = site) =>
    call(request, origin).then(
      () => 'resolved',
      (err: unknown) => (err instanceof SiteError ? err.code : err),
    );
  return {
    server,
    solana,
    auth,
    transport: deps.transport,
    vault,
    view,
    wallet,
    grants,
    prompts,
    call,
    code,
    record: (origin = site) => siteRecords(vault, view.id).find((r) => r.origin === origin),
    addRow: (value: MessageInitShape<typeof ConnectSiteSchema>) =>
      vault.putUserData(create(UserDataItemSchema, { item: { case: 'connectSite', value: create(ConnectSiteSchema, value) } }), { walletId: view.id }),
    /** The same wallet on another device of the account. */
    device: async () => {
      const other = await signIn({
        transport: server.browser().transport,
        passkeys: auth,
        deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
        chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
      });
      const opened = await other.openWallet(view.id);
      const otherGrants = indexedDbGrants('bitwindow-connect', new IDBFactory());
      return {
        vault: other,
        wallet: opened,
        call: (request: ConnectRequest, origin = site) =>
          handleRequest({ ...depsFor(origin), wallet: opened, grants: otherGrants, sites: vaultSiteAddresses(other, view.id) }, request),
      };
    },
    address: async (chain: 'l1' | 'thunder' = 'l1', origin = site) => ((await call(address(chain), origin)) as { address: string }).address,
    reject: () => {
      answer = false;
    },
    approve: () => {
      answer = true;
    },
  };
}

/**
 * Makes the first claim rows of two devices reach the server before either device reads the vault again. Two devices also
 * share no lock.
 */
function collide(...vaults: Awaited<ReturnType<typeof setup>>['vault'][]) {
  const locks = vi.spyOn(navigator.locks, 'request').mockImplementation(((_: string, work: () => unknown) => work()) as never);
  let release = () => {};
  const both = new Promise<void>((resolve) => {
    release = resolve;
  });
  let waiting = 0;
  const spies = vaults.map((vault) => {
    const refresh = vault.refresh.bind(vault);
    const put = vault.putUserData.bind(vault);
    let claimed = false;
    const refreshes = vi.spyOn(vault, 'refresh').mockImplementation(async () => {
      if (claimed && waiting < vaults.length) {
        waiting++;
        if (waiting === vaults.length) {
          release();
        }
        await both;
      }
      await refresh();
    });
    const puts = vi.spyOn(vault, 'putUserData').mockImplementation((item, options) => {
      claimed = true;
      return put(item, options);
    });
    return { refreshes, puts, deletes: vi.spyOn(vault, 'deleteUserData') };
  });
  return {
    deletes: () => spies.map((s) => s.deletes.mock.calls.length),
    restore: () => {
      locks.mockRestore();
      for (const s of spies) {
        s.refreshes.mockRestore();
        s.puts.mockRestore();
        s.deletes.mockRestore();
      }
    },
  };
}

const connect = (chains = ['l1', 'thunder']): ConnectRequest => ({ method: 'connect', params: { chains } });
const address = (chain: 'l1' | 'thunder' = 'l1'): ConnectRequest => ({ method: 'getAddress', params: { chain } });

describe('connect service', () => {
  it('connects once, with the SLIP-13 key of the origin, and asks again only for more chains', async () => {
    const t = await setup();
    try {
      const first = await t.call(connect(['l1', 'zside']));
      expect(t.prompts).toEqual([{ kind: 'connect', chains: ['l1'] }]);
      expect(first).toMatchObject({ network: 'signet', chains: ['l1'] });
      const again = await t.call(connect(['l1']));
      expect(again).toEqual(first);
      expect(t.prompts).toHaveLength(1);
      const prompts = t.auth.prompts;
      const more = await t.call(connect(['thunder']));
      expect(t.prompts).toHaveLength(2);
      expect(t.auth.prompts).toBe(prompts);
      expect(more).toEqual({ ...first, chains: ['l1', 'thunder'] });
      const other = await t.call(connect(['l1']), otherSite);
      expect('identityKey' in other && 'identityKey' in first && other.identityKey !== first.identityKey).toBe(true);
    } finally {
      t.wallet.close();
    }
  });

  it('gives 4001 on a reject and stores no grant', async () => {
    const t = await setup();
    try {
      t.reject();
      expect(await t.code(connect())).toBe(errorCode.userRejected);
      expect(await t.grants.get(t.view.id, site)).toBeUndefined();
      expect(await t.code(address())).toBe(errorCode.unauthorized);
    } finally {
      t.wallet.close();
    }
  });

  it('gives 4001 when the user closes the passkey prompt', async () => {
    const t = await setup();
    try {
      t.auth.cancelNext = true;
      expect(await t.code(connect())).toBe(errorCode.userRejected);
    } finally {
      t.wallet.close();
    }
  });

  it('gives 4901 for a connect with no supported chain and 4100 for a chain with no grant', async () => {
    const t = await setup();
    try {
      expect(await t.code(connect(['zside']))).toBe(errorCode.chainUnsupported);
      await t.call(connect(['l1']));
      expect(await t.code(address('thunder'))).toBe(errorCode.unauthorized);
    } finally {
      t.wallet.close();
    }
  });

  it('gives each site the addresses of its own payment account, in the order of the connects', async () => {
    const t = await setup();
    try {
      const receive = [await t.wallet.receiveAddress('l1'), await t.wallet.receiveAddress('thunder')];
      for (const origin of [otherSite, site, otherSite, 'https://third.example']) {
        await t.call(connect(), origin);
      }
      const prompts = t.auth.prompts;
      for (const [origin, account] of [[site, 1], [otherSite, 0], ['https://third.example', 2]] as const) {
        expect(t.record(origin)?.accountNumber).toBe(account);
        expect(await t.address('l1', origin)).toBe(accountL1(t.view.viewBytes, account, 1)[0].address);
        expect(await t.address('thunder', origin)).toBe(thunderAddressText(accountThunder(account, 0)));
      }
      expect(t.auth.prompts).toBe(prompts);
      expect([await t.wallet.receiveAddress('l1'), await t.wallet.receiveAddress('thunder')]).toEqual(receive);
      expect(t.record()).toMatchObject({ l1Count: 1, sidechainCount: 1 });
    } finally {
      t.wallet.close();
    }
  });

  it('gives a new address each time, with its own sequence on each chain, and watches all of them', async () => {
    const t = await setup();
    try {
      await t.call(connect());
      const l1 = accountL1(t.view.viewBytes, 0, 3);
      for (const a of l1) {
        expect(await t.address()).toBe(a.address);
      }
      expect(await t.address('thunder')).toBe(thunderAddressText(accountThunder(0, 0)));
      expect(t.record()).toMatchObject({ l1Count: 3, sidechainCount: 1 });
      await fundL1(t.server, l1[0].scriptPubkey, 5_000n);
      await fundL1(t.server, l1[2].scriptPubkey, 7_000n);
      fundThunder(t.server, accountThunder(0, 0), 6_000n);
      await vi.waitFor(async () => {
        pushState(t.server);
        expect((await t.wallet.balance('l1')).confirmedSats).toBe(112_000n);
        expect((await t.wallet.balance('thunder')).confirmedSats).toBe(6_000n);
      });
    } finally {
      t.wallet.close();
    }
  });

  it('gives different addresses to requests at the same time', async () => {
    const t = await setup();
    try {
      await t.call(connect());
      const given = await Promise.all(Array.from({ length: 5 }, () => t.address()));
      expect([...given].sort()).toEqual(accountL1(t.view.viewBytes, 0, 5).map((a) => a.address).sort());
    } finally {
      t.wallet.close();
    }
  });

  it.each(['l1', 'thunder'] as const)('stops after 5 %s addresses with no payment, and starts again after a payment', async (chain) => {
    const t = await setup();
    try {
      await t.call(connect());
      const count = chain === 'l1' ? 'l1Count' : 'sidechainCount';
      const pay = (index: number) =>
        chain === 'l1'
          ? fundL1(t.server, accountL1(t.view.viewBytes, 0, index + 1)[index].scriptPubkey, 5_000n + BigInt(index))
          : fundThunder(t.server, accountThunder(0, index), 5_000n);
      const text = (index: number) =>
        chain === 'l1' ? accountL1(t.view.viewBytes, 0, index + 1)[index].address : thunderAddressText(accountThunder(0, index));
      await t.addRow({ origin: site, accountNumber: 0, l1Account: t.record()?.l1Account, [count]: addressGap - 1, ...(chain === 'thunder' && { sidechain: chain, sidechainSlot: startSlot }) });
      const prompts = t.auth.prompts;
      expect(await t.address(chain)).toBe(text(addressGap - 1));
      const refused = await t.call(address(chain)).catch((err: unknown) => err);
      expect(refused).toMatchObject({ code: errorCode.limitExceeded, message: 'the last 5 addresses of this site have no confirmed payment' });
      expect(t.auth.prompts).toBe(prompts);
      expect(t.record()).toMatchObject({ [count]: addressGap });
      expect(await t.address(chain === 'l1' ? 'thunder' : 'l1')).toBeTruthy();

      await pay(1);
      expect(await t.address(chain)).toBe(text(addressGap));
      expect(await t.address(chain)).toBe(text(addressGap + 1));
      expect(await t.code(address(chain))).toBe(errorCode.limitExceeded);
      expect(t.auth.prompts).toBe(prompts + (chain === 'thunder' ? 1 : 0));
      await pay(addressGap + 1);
      expect(await t.address(chain)).toBe(text(addressGap + 2));
    } finally {
      t.wallet.close();
    }
  });

  it('gives no more than 256 payment accounts, and still gives an ID key at the limit', async () => {
    const t = await setup();
    try {
      for (let i = 0; i < accountLimit - 1; i++) {
        await t.addRow({ origin: `https://s${i}.example`, accountNumber: i });
      }
      await t.call(connect());
      expect(t.record()?.accountNumber).toBe(accountLimit - 1);
      expect(await t.address()).toBe(accountL1(t.view.viewBytes, accountLimit - 1, 1)[0].address);
      expect(await t.call(connect(), otherSite)).toMatchObject({ identityKey: toHex(connectSiteKey(seed(), otherSite)) });
      const prompts = t.auth.prompts;
      const refused = await t.call(address(), otherSite).catch((err: unknown) => err);
      expect(refused).toMatchObject({ code: errorCode.limitExceeded, message: 'the wallet has no free payment account' });
      expect(t.auth.prompts).toBe(prompts);
    } finally {
      t.wallet.close();
    }
  });

  it('opens site coins on a new device with no passkey prompt after the sign-in', async () => {
    const t = await setup();
    await t.call(connect());
    await t.address();
    await t.address('thunder');
    t.wallet.close();
    await fundL1(t.server, accountL1(t.view.viewBytes, 0, 1)[0].scriptPubkey, 5_000n);
    fundThunder(t.server, accountThunder(0, 0), 6_000n);
    const vault = await signIn({
      transport: t.server.browser().transport,
      passkeys: t.auth,
      deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
      chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
    });
    const prompts = t.auth.prompts;
    const wallet = await vault.openWallet(t.view.id);
    try {
      expect((await wallet.balance('l1')).confirmedSats).toBe(105_000n);
      expect((await wallet.balance('thunder')).confirmedSats).toBe(6_000n);
      expect(t.auth.prompts).toBe(prompts);
    } finally {
      wallet.close();
    }
  });

  it('gives two sites different accounts when two devices connect them at the same time', async () => {
    const t = await setup();
    const d = await t.device();
    // Two devices share no lock.
    const locks = vi.spyOn(navigator.locks, 'request').mockImplementation(((_: string, work: () => unknown) => work()) as never);
    try {
      await Promise.all([t.call(connect()), d.call(connect(), otherSite)]);
      await Promise.all([t.vault.refresh(), d.vault.refresh()]);
      const mine = siteRecords(d.vault, t.view.id).filter((r) => r.l1Account !== '');
      expect(mine.map((r) => r.origin).sort()).toEqual([otherSite, site]);
      expect(new Set(mine.map((r) => r.accountNumber)).size).toBe(2);
      const given = await Promise.all([t.address(), d.call(address(), otherSite)]);
      expect(given[0]).not.toBe((given[1] as { address: string }).address);
    } finally {
      locks.mockRestore();
      d.wallet.close();
      t.wallet.close();
    }
  });

  it('gives one site different addresses when two devices ask at the same time', async () => {
    const t = await setup();
    await t.call(connect());
    const d = await t.device();
    await d.call(connect());
    const locks = vi.spyOn(navigator.locks, 'request').mockImplementation(((_: string, work: () => unknown) => work()) as never);
    try {
      const given = new Set<string>();
      for (let i = 0; i < 5; i++) {
        given.add(await t.address());
        const count = t.record()?.l1Count ?? 0;
        await fundL1(t.server, accountL1(t.view.viewBytes, 0, count)[count - 1].scriptPubkey, 1_000n);
        const both = await Promise.all([t.address(), d.call(address())]);
        given.add(both[0]);
        given.add((both[1] as { address: string }).address);
      }
      expect(given.size).toBe(15);
      expect(t.record()?.accountNumber).toBe(0);
    } finally {
      locks.mockRestore();
      d.wallet.close();
      t.wallet.close();
    }
  });

  it('yields an account that another site claimed first, and an address that another device claimed first', async () => {
    const t = await setup();
    try {
      const store = vaultSiteAddresses(t.vault, t.view.id);
      const l1Account = connectSiteAccount(t.view.viewBytes, seed(), paymentAccount(0));
      expect(await store.claimAccount(otherSite, { accountNumber: 0, l1Account })).toBe(true);
      expect(await store.claimAccount(site, { accountNumber: 0, l1Account })).toBe(false);
      expect(t.record()).toBeUndefined();
      await t.call(connect());
      const own = siteRecords(t.vault, t.view.id).filter((r) => r.origin === site && r.l1Account !== '');
      expect(own.map((r) => r.accountNumber)).toEqual([1]);
      const update = { accountNumber: 1, l1Account: own[0].l1Account, l1Count: 1 };
      expect(await store.claimAddress(site, update)).toBe(true);
      const rows = t.vault.userData(t.view.id).length;
      expect(await store.claimAddress(site, update)).toBe(false);
      expect(t.vault.userData(t.view.id)).toHaveLength(rows);
      expect(await store.claimAddress(otherSite, { accountNumber: 0, l1Account, l1Count: 1 })).toBe(true);
    } finally {
      t.wallet.close();
    }
  });

  it('gives the fifth unpaid address to one of two devices that claim it at the same time', async () => {
    const t = await setup();
    await t.call(connect());
    await t.addRow({ origin: site, accountNumber: 0, l1Account: t.record()?.l1Account, l1Count: addressGap - 1 });
    const d = await t.device();
    await d.call(connect());
    const race = collide(t.vault, d.vault);
    try {
      const results = await Promise.allSettled([t.call(address()), d.call(address())]);
      expect(race.deletes().every((n) => n > 0)).toBe(true);
      const last = accountL1(t.view.viewBytes, 0, addressGap)[addressGap - 1].address;
      expect(results.flatMap((r) => (r.status === 'fulfilled' ? [r.value] : []))).toEqual([{ address: last }]);
      expect(results.flatMap((r) => (r.status === 'rejected' ? [r.reason.code] : []))).toEqual([errorCode.limitExceeded]);
      await t.vault.refresh();
      expect(t.record()).toMatchObject({ l1Count: addressGap, l1Given: [addressGap - 2, addressGap - 1] });
    } finally {
      race.restore();
      d.wallet.close();
      t.wallet.close();
    }
  });

  it('gives account 255 to one of two sites that claim it at the same time', async () => {
    const t = await setup();
    await Promise.all(Array.from({ length: accountLimit - 1 }, (_, i) => t.addRow({ origin: `https://s${i}.example`, accountNumber: i })));
    await t.vault.refresh();
    const d = await t.device();
    const race = collide(t.vault, d.vault);
    try {
      await Promise.all([t.call(connect()), d.call(connect(), otherSite)]);
      expect(race.deletes().every((n) => n > 0)).toBe(true);
      await t.vault.refresh();
      const last = siteRecords(t.vault, t.view.id).filter((r) => r.accountNumber === accountLimit - 1);
      expect(last).toHaveLength(1);
      expect(last[0].l1Account).not.toBe('');
    } finally {
      race.restore();
      d.wallet.close();
      t.wallet.close();
    }
  });

  it('gives no proof rights for a claim that does not hold, and takes the next address when a stopped device left one', async () => {
    const t = await setup();
    vi.spyOn(Math, 'random').mockReturnValue(0);
    try {
      await t.call(connect());
      const l1 = accountL1(t.view.viewBytes, 0, 2);
      await t.addRow({ origin: site, accountNumber: 0, l1Count: 1 });
      expect(t.record()).toMatchObject({ l1Count: 0 });
      expect(await t.address()).toBe(l1[1].address);
      expect(l1.map((a) => t.wallet.connect.gave(site, a.address))).toEqual([false, true]);
    } finally {
      vi.mocked(Math.random).mockRestore();
      t.wallet.close();
    }
  });

  it.each(['l1', 'thunder'] as const)('gives no %s address past the gap while the only payment is not in a block', async (chain) => {
    const t = await setup();
    const id = chain === 'l1' ? Chain.L1 : Chain.THUNDER;
    try {
      await t.call(connect());
      const given: string[] = [];
      for (let i = 0; i < addressGap; i++) {
        given.push(await t.address(chain));
      }
      const script = chain === 'l1' ? accountL1(t.view.viewBytes, 0, addressGap)[4].scriptPubkey : accountThunder(0, 4);
      if (chain === 'l1') {
        await fundL1(t.server, script, 5_000n);
      } else {
        fundThunder(t.server, script, 5_000n);
      }
      const coin = t.server.utxos.at(-1);
      if (coin === undefined) {
        throw new Error('no coin');
      }
      coin.height = undefined;
      expect(await t.code(address(chain))).toBe(errorCode.limitExceeded);
      coin.height = 91;
      given.push(await t.address(chain));
      expect(new Set(given).size).toBe(addressGap + 1);

      // The coin is spent, so only the history shows its payment.
      t.server.utxos.splice(t.server.utxos.indexOf(coin), 1);
      t.server.usedAddresses.add(`${id}:${toHex(script)}`);
      const tx = create(WalletTransactionSchema, { chain: id, txid: coin.txid });
      t.server.transactions = [tx];
      expect(await t.code(address(chain))).toBe(errorCode.limitExceeded);
      tx.height = 91;
      given.push(await t.address(chain));
      expect(new Set(given).size).toBe(addressGap + 2);
    } finally {
      t.wallet.close();
    }
  });

  it('opens account zero and skips an address that another device still claims', async () => {
    const t = await setup();
    try {
      await t.addRow({ origin: site, accountNumber: 0 });
      await t.addRow({ origin: otherSite, accountNumber: 1, l1Count: 1 });
      expect(t.record()).toMatchObject({ accountNumber: 0, l1Account: '', l1Count: 0 });
      await t.call(connect());
      await t.call(connect(), otherSite);
      for (const [origin, account, next] of [[site, 0, 0], [otherSite, 1, 1]] as const) {
        expect(t.record(origin)).toMatchObject({ accountNumber: account, l1Count: 0, l1Account: expect.stringMatching(/./) });
        const addresses = accountL1(t.view.viewBytes, account, next + 1);
        expect(t.wallet.connect.gave(origin, addresses[0].address)).toBe(false);
        expect(await t.address('l1', origin)).toBe(addresses[next].address);
        expect(t.wallet.connect.gave(origin, addresses[0].address)).toBe(next === 0);
      }
    } finally {
      t.wallet.close();
    }
  });

  it('ignores a payment to the keys of the site name', async () => {
    const t = await setup();
    try {
      const [named] = siteL1(t.view.viewBytes, site, 1);
      await fundL1(t.server, named.scriptPubkey, 5_000n);
      await t.call(connect());
      expect(siteRecords(t.vault, t.view.id).every((r) => r.origin === site && r.accountNumber === 0)).toBe(true);
      expect(t.wallet.connect.owns('l1', named.address)).toBe(false);
      expect((await t.wallet.balance('l1')).confirmedSats).toBe(100_000n);
    } finally {
      t.wallet.close();
    }
  });

  it('never gives an address with a payment that is not in a block', async () => {
    const t = await setup();
    try {
      await t.call(connect());
      const l1 = accountL1(t.view.viewBytes, 0, 3);
      await t.address();
      await fundL1(t.server, l1[1].scriptPubkey, 5_000n);
      for (const u of t.server.utxos.slice(-1)) {
        u.height = undefined;
      }
      expect(await t.address()).toBe(l1[2].address);
      expect((await t.wallet.balance('l1')).pendingSats).toBe(5_000n);
    } finally {
      t.wallet.close();
    }
  });

  it('refuses to pay an address that another device gave after this wallet read the vault', async () => {
    const t = await setup();
    await t.call(connect());
    const d = await t.device();
    try {
      await d.call(connect());
      const { address: to } = (await d.call(address())) as { address: string };
      expect(t.wallet.connect.owns('l1', to)).toBe(false);
      expect(await t.code({ method: 'sendTransfer', params: { chain: 'l1', to, amountSats: 1_000n } })).toBe(errorCode.invalidParams);
      expect(t.server.broadcasts).toHaveLength(0);
    } finally {
      d.wallet.close();
      t.wallet.close();
    }
  });

  it('gives no account that has a payment, and watches the coins of that account', async () => {
    const t = await setup();
    try {
      const paid = accountL1(t.view.viewBytes, 0, addressGap)[addressGap - 1];
      await fundL1(t.server, paid.scriptPubkey, 5_000n);
      fundThunder(t.server, accountThunder(1, 0), 6_000n);
      const prompts = t.auth.prompts;
      await t.call(connect());
      expect(t.auth.prompts).toBe(prompts + 1);
      expect(t.record()?.accountNumber).toBe(2);
      expect(await t.address()).toBe(accountL1(t.view.viewBytes, 2, 1)[0].address);
      expect((await t.wallet.balance('l1')).confirmedSats).toBe(105_000n);
      expect((await t.wallet.balance('thunder')).confirmedSats).toBe(6_000n);
      expect(t.wallet.connect.gave(site, paid.address)).toBe(false);
    } finally {
      t.wallet.close();
    }
  });

  it('keeps recovered accounts from sites, and spends their coins', async () => {
    const t = await setup();
    t.wallet.close();
    const recovered: SiteRecord[] = [0, 1, 3].map((accountNumber) => ({
      origin: paymentAccount(accountNumber),
      accountNumber,

      sidechain: 'thunder',
      sidechainSlot: startSlot,
      l1Account: connectSiteAccount(t.view.viewBytes, seed(), paymentAccount(accountNumber)),
      l1Count: 2,
      sidechainAddresses: connectThunderAddresses(seed(), paymentAccount(accountNumber), 0, addressGap, startSlot),
      sidechainCount: 1,
    }));
    const coin = accountL1(t.view.viewBytes, 0, 2)[1];
    await fundL1(t.server, coin.scriptPubkey, 50_000n);
    fundThunder(t.server, accountThunder(3, 0), 30_000n);
    const wallet: BrowserWalletApi = await BrowserWallet.open({
      seeds: t.vault as unknown as SeedSource,
      wallet: t.view,
      transport: t.transport,
      sites: () => [...siteRecords(t.vault, t.view.id), ...recovered],
    });
    try {
      expect((await wallet.balance('l1')).confirmedSats).toBe(150_000n);
      expect((await wallet.balance('thunder')).confirmedSats).toBe(30_000n);
      const call = (request: ConnectRequest, origin: string) => t.call(request, origin, wallet);
      for (const [origin, account] of [[site, 2], [otherSite, 4]] as const) {
        await call(connect(), origin);
        expect(await call(address(), origin)).toEqual({ address: accountL1(t.view.viewBytes, account, 1)[0].address });
        expect(await call(address('thunder'), origin)).toEqual({ address: thunderAddressText(accountThunder(account, 0)) });
        expect(wallet.connect.gave(origin, coin.address)).toBe(false);
      }
      const prove: ConnectRequest = { method: 'signAddressMessage', params: { chain: 'l1', address: coin.address, message: 'I own this' } };
      await expect(call(prove, site)).rejects.toMatchObject({ code: errorCode.unauthorized });
      expect(wallet.connect.owns('l1', coin.address)).toBe(true);
      await wallet.send('l1', otherL1, 140_000n, 1);
      expect(t.server.broadcasts.at(-1)?.chain).toBe(Chain.L1);
      await wallet.send('thunder', thunderAddressText(new Uint8Array(20).fill(5)), 25_000n);
      expect(t.server.broadcasts).toHaveLength(2);
    } finally {
      wallet.close();
    }
  });

  it('refuses a proof for an address of the account that the wallet did not give', async () => {
    const t = await setup();
    try {
      await t.call(connect());
      const l1 = accountL1(t.view.viewBytes, 0, 4);
      expect(await t.address()).toBe(l1[0].address);
      await fundL1(t.server, l1[2].scriptPubkey, 5_000n);
      expect(await t.address()).toBe(l1[3].address);
      expect((await t.wallet.balance('l1')).confirmedSats).toBe(105_000n);
      expect(l1.map((a) => t.wallet.connect.gave(site, a.address))).toEqual([true, false, false, true]);
    } finally {
      t.wallet.close();
    }
  });

  it('spends the coins of two sites together with wallet coins', async () => {
    const t = await setup();
    try {
      await t.call(connect());
      await t.call(connect(), otherSite);
      await fundL1(t.server, accountL1(t.view.viewBytes, 0, 1)[0].scriptPubkey, 50_000n);
      await fundL1(t.server, accountL1(t.view.viewBytes, 1, 1)[0].scriptPubkey, 40_000n);
      fundThunder(t.server, accountThunder(0, 0), 20_000n);
      fundThunder(t.server, accountThunder(1, 0), 30_000n);
      for (const origin of [site, otherSite]) {
        await t.address('l1', origin);
        await t.address('thunder', origin);
      }
      expect((await t.wallet.balance('l1')).confirmedSats).toBe(190_000n);
      await t.wallet.send('l1', otherL1, 185_000n, 1);
      expect(t.server.broadcasts.at(-1)?.chain).toBe(Chain.L1);
      await t.wallet.send('thunder', thunderAddressText(new Uint8Array(20).fill(5)), 48_000n);
      const sent = JSON.parse(new TextDecoder().decode(t.server.broadcasts.at(-1)?.raw));
      expect(JSON.stringify(sent)).toContain('48000');
      expect(t.server.broadcasts).toHaveLength(2);
    } finally {
      t.wallet.close();
    }
  });

  it('refuses after the approval to pay any address of the wallet, also one of another site', async () => {
    const t = await setup();
    try {
      await t.call(connect());
      await t.call(connect(), otherSite);
      fundThunder(t.server, t.view.view.thunderAddresses[0], 50_000n);
      pushState(t.server);
      await vi.waitFor(async () => expect((await t.wallet.balance('thunder')).confirmedSats).toBe(50_000n));
      for (const chain of ['l1', 'thunder'] as const) {
        for (const to of [await t.address(chain), await t.address(chain, otherSite), await t.wallet.receiveAddress(chain)]) {
          const asked = t.prompts.length;
          expect(await t.code({ method: 'sendTransfer', params: { chain, to, amountSats: 1_000n } })).toBe(errorCode.invalidParams);
          expect(t.prompts.slice(asked)).toMatchObject([{ kind: 'payment', to }]);
        }
      }
      expect(t.server.broadcasts).toHaveLength(0);
    } finally {
      t.wallet.close();
    }
  });

  it('knows a Thunder address of the wallet in its deposit form', async () => {
    const t = await setup();
    try {
      const mine = t.view.view.thunderAddresses[0];
      expect(t.wallet.connect.owns('thunder', thunderDepositAddress(mine))).toBe(true);
      expect(t.wallet.connect.owns('thunder', thunderAddressText(mine))).toBe(true);
      expect(t.wallet.connect.owns('thunder', 'not an address')).toBe(false);
    } finally {
      t.wallet.close();
    }
  });

  it('signs in with the site key over the text that the wallet writes', async () => {
    const t = await setup();
    try {
      const { identityKey } = (await t.call(connect())) as { identityKey: string };
      const result = (await t.call({ method: 'signIn', params: { statement: 'Sign in to Sidepot', nonce: 'abcd1234' } })) as {
        text: string;
        signature: string;
      };
      expect(result.text).toBe(
        signInText({
          origin: site,
          identityKey,
          statement: 'Sign in to Sidepot',
          network: 'signet',
          nonce: 'abcd1234',
          issuedAt: new Date('2027-01-01T12:00:00Z'),
        }),
      );
      expect(result.signature).toMatch(/^[0-9a-f]{128}$/);
      expect(t.prompts.at(-1)).toEqual({ kind: 'signIn', statement: 'Sign in to Sidepot', text: result.text });
      const key = connectSiteKey(seed(), site);
      expect(identityKey).toBe(toHex(key));
      expect(await t.code({ method: 'signIn', params: { statement: 'x', nonce: 'abcd1234' } }, otherSite)).toBe(errorCode.unauthorized);
    } finally {
      t.wallet.close();
    }
  });

  it('proves only an address that the wallet gave to the site', async () => {
    const t = await setup();
    try {
      await t.call(connect());
      await t.call(connect(), otherSite);
      const { address: given } = (await t.call(address())) as { address: string };
      const { address: theirs } = (await t.call(address(), otherSite)) as { address: string };
      const [first] = l1Addresses(t.view.viewBytes, false, 0, 1);
      const prove = (addr: string): ConnectRequest => ({
        method: 'signAddressMessage',
        params: { chain: 'l1', address: addr, message: 'I own this' },
      });
      const proof = (await t.call(prove(given))) as { signature: string };
      expect(proof.signature).toBe(signSiteMessageBip322(t.view.viewBytes, seed(), paymentAccount(0), 0, 'I own this'));
      expect(t.prompts.at(-1)).toEqual({ kind: 'signMessage', address: given, message: 'I own this' });
      const asked = t.prompts.length;
      expect(await t.code(prove(theirs))).toBe(errorCode.unauthorized);
      expect(await t.code(prove(first.address))).toBe(errorCode.unauthorized);
      expect(await t.code(prove(otherL1))).toBe(errorCode.unauthorized);
      expect(t.prompts).toHaveLength(asked);
    } finally {
      t.wallet.close();
    }
  });

  it('pays after the approval, and refuses an address of the wallet', async () => {
    const t = await setup();
    try {
      await t.call(connect());
      const own = await t.wallet.receiveAddress('l1');
      expect(await t.code({ method: 'sendTransfer', params: { chain: 'l1', to: own, amountSats: 1_000n } })).toBe(errorCode.invalidParams);
      expect(t.prompts.at(-1)).toMatchObject({ kind: 'payment', to: own });
      const pay: ConnectRequest = { method: 'sendTransfer', params: { chain: 'l1', to: otherL1, amountSats: 25_000n } };
      t.reject();
      expect(await t.code(pay)).toBe(errorCode.userRejected);
      expect(t.server.broadcasts).toHaveLength(0);
      t.approve();
      const { txid } = (await t.call(pay)) as { txid: string };
      expect(txid).toMatch(/^[0-9a-f]{64}$/);
      expect(t.server.broadcasts).toHaveLength(1);
      const prompt = t.prompts.at(-1);
      expect(prompt).toMatchObject({ kind: 'payment', chain: 'l1', to: otherL1, amountSats: 25_000n });
      expect(prompt?.kind === 'payment' && prompt.totalSats === 25_000n + prompt.feeSats).toBe(true);
      expect(await t.code({ method: 'sendTransfer', params: { chain: 'l1', to: otherL1, amountSats: 10_000_000n } })).toBe(errorCode.internal);
    } finally {
      t.wallet.close();
    }
  });

  describe('Thunder slot', () => {
    const records = (t: Awaited<ReturnType<typeof setup>>) => siteRecords(t.vault, t.view.id).filter((r) => r.origin === site);
    const thunderText = (index: number, slot: number) => thunderAddressText(accountThunder(0, index, slot));

    it('moves new addresses to the slot of the enforcer, also slots 0 and 1, and spends the coins of each slot', async () => {
      const t = await setup();
      try {
        await t.call(connect());
        expect(await t.address('thunder')).toBe(thunderText(0, 9));
        expect(await t.address()).toBe(accountL1(t.view.viewBytes, 0, 1)[0].address);
        activate(t.server, 0);
        expect(await t.address('thunder')).toBe(thunderText(0, 0));
        activate(t.server, 1);
        expect(await t.address('thunder')).toBe(thunderText(0, 1));
        activate(t.server, 42);
        expect(await t.address('thunder')).toBe(thunderText(0, 42));
        activate(t.server, 9);
        expect(await t.address('thunder')).toBe(thunderText(1, 9));
        expect(await t.address()).toBe(accountL1(t.view.viewBytes, 0, 2)[1].address);
        expect(records(t).map((r) => [r.accountNumber, r.sidechain, r.sidechainSlot, r.sidechainCount, r.l1Count])).toEqual([
          [0, 'thunder', 9, 2, 2],
          [0, 'thunder', 0, 1, 2],
          [0, 'thunder', 1, 1, 2],
          [0, 'thunder', 42, 1, 2],
        ]);
        for (const slot of [9, 0, 1, 42]) {
          fundThunder(t.server, accountThunder(0, 0, slot), 10_000n);
        }
        await vi.waitFor(async () => {
          pushState(t.server);
          expect((await t.wallet.balance('thunder')).confirmedSats).toBe(40_000n);
        });
        await t.wallet.send('thunder', thunderAddressText(new Uint8Array(20).fill(5)), 35_000n);
        expect(t.server.broadcasts.at(-1)?.chain).toBe(Chain.THUNDER);
      } finally {
        t.wallet.close();
      }
    });

    it('gives no address of a slot that Thunder left during the claim', async () => {
      const t = await setup();
      try {
        await t.call(connect());
        const put = t.vault.putUserData.bind(t.vault);
        vi.spyOn(t.vault, 'putUserData').mockImplementation((item, options) => {
          activate(t.server, 3);
          return put(item, options);
        });
        expect(await t.address('thunder')).toBe(thunderText(0, 3));
      } finally {
        t.wallet.close();
      }
    });

    it('gives L1 addresses but no Thunder address while Thunder is not active', async () => {
      const t = await setup();
      activate(t.server);
      try {
        await t.call(connect());
        expect(await t.address()).toBe(accountL1(t.view.viewBytes, 0, 1)[0].address);
        expect(await t.code(address('thunder'))).toBe(errorCode.unauthorized);
        expect(records(t)).toMatchObject([{ accountNumber: 0, sidechainAddresses: [] }]);
        expect(t.record()?.sidechainSlot).toBeUndefined();
        activate(t.server, 7);
        await t.call(connect(['thunder']));
        expect(await t.address('thunder')).toBe(thunderText(0, 7));
        activate(t.server);
        expect(await t.code(address('thunder'))).toBe(errorCode.chainUnsupported);
      } finally {
        t.wallet.close();
      }
    });

    it.each([0, 1])('gives no account with a Thunder payment at slot %i, and spends its coins', async (slot) => {
      const t = await setup();
      activate(t.server, slot);
      try {
        fundThunder(t.server, accountThunder(0, 4, slot), 10_000n);
        await t.call(connect());
        expect(t.record()?.accountNumber).toBe(1);
        expect(await t.address('thunder')).toBe(thunderAddressText(accountThunder(1, 0, slot)));
        expect((await t.wallet.balance('thunder')).confirmedSats).toBe(10_000n);
        await t.wallet.send('thunder', thunderAddressText(new Uint8Array(20).fill(5)), 9_000n);
        expect(t.server.broadcasts.at(-1)?.chain).toBe(Chain.THUNDER);
      } finally {
        t.wallet.close();
      }
    });

    it('gives no Thunder address while two slots have the Thunder title', async () => {
      const t = await setup();
      try {
        await t.call(connect());
        activate(t.server, 9, 10);
        expect(await t.code(address('thunder'))).toBe(errorCode.internal);
        expect(await t.address()).toBeTruthy();
      } finally {
        t.wallet.close();
      }
    });
  });

  describe.each(['bitnames', 'truthcoin'] as const)('payments on %s', (chain) => {
    const id = { bitnames: Chain.BITNAMES, truthcoin: Chain.TRUTHCOIN }[chain];
    const text = { bitnames: bitnamesAddressText, truthcoin: truthcoinAddressText }[chain];
    const key = (account: number, index: number, slot: number) => connectSidechainAddresses(seed(), paymentAccount(account), index, 1, slot, chain)[0];
    const stranger = new Uint8Array(20).fill(5);

    /** Makes the enforcer report Thunder at slot 9 and `chain` at `slot`. */
    const list = (server: WebApiDouble, slot?: number) => {
      server.sidechains = [[9, 'Thunder'] as const, ...(slot === undefined ? [] : [[slot, ` ${chain.toUpperCase()} `] as const])].map(
        ([n, title]) => create(ListSidechainsResponse_SidechainSchema, { slot: n, title }),
      );
    };
    const pay = (server: WebApiDouble, address: Uint8Array, sats: bigint) => {
      const txid = new Uint8Array(32).fill(server.utxos.length + 1);
      const outpoint = { kind: { case: 'regular' as const, value: { txid, vout: 0 } } };
      server.utxos.push(
        create(UtxoSchema, {
          address: { chain: id, value: address },
          txid,
          vout: 0,
          valueSats: sats,
          height: 50,
          ...(chain === 'bitnames' ? { bitnamesOutpoint: outpoint } : { truthcoinOutpoint: outpoint }),
        }),
      );
    };
    const open = async (slot?: number) => {
      const t = await setup();
      list(t.server, slot);
      const sites = vaultSiteAddresses(t.vault, t.view.id);
      const give = (c: 'l1' | 'thunder' | typeof chain = chain, origin = site) =>
        sites.locked(() => t.wallet.connect.newAddress(origin, c, sites));
      const balance = () => (chain === 'bitnames' ? t.wallet.bitnames.balance() : t.wallet.truthcoinBalance());
      const received = (sats: bigint) =>
        vi.waitFor(async () => {
          pushState(t.server);
          expect((await balance()).confirmedSats).toBe(sats);
        });
      return { ...t, give, received };
    };

    it('has its own sequence for each site and chain, with one prompt', async () => {
      const t = await open(0);
      try {
        await t.call(connect());
        await t.call(connect(), otherSite);
        const prompts = t.auth.prompts;
        expect([await t.give(), await t.give()]).toEqual([text(key(0, 0, 0)), text(key(0, 1, 0))]);
        expect(await t.give(chain, otherSite)).toBe(text(key(1, 0, 0)));
        expect(await t.give('thunder')).toBe(thunderAddressText(accountThunder(0, 0)));
        expect(await t.give('l1')).toBe(accountL1(t.view.viewBytes, 0, 1)[0].address);
        expect(t.auth.prompts).toBe(prompts);
        expect(t.wallet.connect.owns(chain, text(key(0, 1, 0)))).toBe(true);
        expect(t.wallet.connect.owns(chain, text(stranger))).toBe(false);
        expect(t.wallet.connect.owns(chain, 'not an address')).toBe(false);
        expect(await t.wallet.connect.activeSidechains()).toEqual([
          { title: 'Thunder', slot: 9 },
          { title: ` ${chain.toUpperCase()} `, slot: 0 },
        ]);
      } finally {
        t.wallet.close();
      }
    });

    it('stops after 5 addresses with no payment, and starts again after a payment', async () => {
      const t = await open(2);
      try {
        for (let i = 0; i < addressGap; i++) {
          await t.give();
        }
        await expect(t.give()).rejects.toMatchObject({ code: errorCode.limitExceeded });
        expect(await t.give('thunder')).toBeTruthy();
        pay(t.server, key(0, 3, 2), 5_000n);
        expect(await t.give()).toBe(text(key(0, addressGap, 2)));
      } finally {
        t.wallet.close();
      }
    });

    it('gives no address while the chain is not active', async () => {
      const t = await open();
      try {
        await t.call(connect());
        await expect(t.give()).rejects.toMatchObject({ code: errorCode.chainUnsupported });
        list(t.server, 200);
        expect(await t.give()).toBe(text(key(0, 0, 200)));
        list(t.server);
        await expect(t.give()).rejects.toMatchObject({ code: errorCode.chainUnsupported });
      } finally {
        t.wallet.close();
      }
    });

    it('moves new addresses to a new slot, and sends the coins of both slots at the fee of the preview', async () => {
      const t = await open(2);
      try {
        expect(await t.give()).toBe(text(key(0, 0, 2)));
        const put = t.vault.putUserData.bind(t.vault);
        const puts = vi.spyOn(t.vault, 'putUserData').mockImplementation((item, options) => {
          list(t.server, 42);
          return put(item, options);
        });
        expect(await t.give()).toBe(text(key(0, 0, 42)));
        puts.mockRestore();
        pay(t.server, key(0, 0, 2), 20_000n);
        pay(t.server, key(0, 0, 42), 30_000n);
        await t.received(50_000n);

        const preview = await t.wallet.connect.previewSend(chain, text(stranger), 45_000n);
        expect(preview.feeSats).toBeGreaterThan(0n);
        expect(preview).toMatchObject({ totalSats: 45_000n + preview.feeSats, changeSats: 5_000n - preview.feeSats });
        expect(await t.wallet.connect.send(chain, text(stranger), 45_000n)).toMatch(/^[0-9a-f]{64}$/);
        const sent = t.server.broadcasts.at(-1);
        expect(sent?.chain).toBe(id);
        const tx = JSON.stringify(JSON.parse(new TextDecoder().decode(sent?.raw)));
        expect(tx).toContain('45000');
        expect(tx).toContain(`${preview.changeSats}`);
        await expect(t.wallet.connect.previewSend(chain, text(stranger), 45_000n)).rejects.toThrow(InsufficientFunds);
      } finally {
        t.wallet.close();
      }
    });

    it('gives an address and pays through the site service, but not to an address of the wallet', async () => {
      const t = await open(2);
      try {
        await t.call(connect([chain]));
        const ask: ConnectRequest = { method: 'getAddress', params: { chain } };
        const { address: given } = (await t.call(ask)) as { address: string };
        expect(given).toBe(text(key(0, 0, 2)));
        pay(t.server, key(0, 0, 2), 30_000n);
        await t.received(30_000n);
        const transfer = (to: string): ConnectRequest => ({ method: 'sendTransfer', params: { chain, to, amountSats: 10_000n } });
        expect(await t.code(transfer(given))).toBe(errorCode.invalidParams);
        expect(t.server.broadcasts).toHaveLength(0);
        expect(await t.call(transfer(text(stranger)))).toMatchObject({ txid: expect.stringMatching(/^[0-9a-f]{64}$/) });
        expect(t.server.broadcasts.at(-1)?.chain).toBe(id);
      } finally {
        t.wallet.close();
      }
    });

    it('watches and spends coins of a wallet that opens again', async () => {
      const t = await open(13);
      await t.give();
      t.wallet.close();
      pay(t.server, key(0, 0, 13), 30_000n);
      const wallet = await t.vault.openWallet(t.view.id);
      try {
        await wallet.connect.send(chain, text(stranger), 10_000n);
        expect(t.server.broadcasts.at(-1)?.chain).toBe(id);
      } finally {
        wallet.close();
      }
    });

    it('watches and spends the coins of a recovered account, and gives its number to no site', async () => {
      const t = await open(2);
      t.wallet.close();
      const origin = paymentAccount(0);
      const recovered: SiteRecord = {
        origin,
        accountNumber: 0,

        l1Account: connectSiteAccount(t.view.viewBytes, seed(), origin),
        l1Count: 0,
        sidechain: chain,
        sidechainSlot: 2,
        sidechainAddresses: connectSidechainAddresses(seed(), origin, 0, addressGap, 2, chain),
        sidechainCount: 1,
      };
      pay(t.server, key(0, 0, 2), 30_000n);
      const wallet: BrowserWalletApi = await BrowserWallet.open({
        seeds: t.vault as unknown as SeedSource,
        wallet: t.view,
        transport: t.transport,
        sites: () => [...siteRecords(t.vault, t.view.id), recovered],
      });
      try {
        const sites = vaultSiteAddresses(t.vault, t.view.id);
        expect(await sites.locked(() => wallet.connect.newAddress(site, chain, sites))).toBe(text(key(1, 0, 2)));
        await wallet.connect.send(chain, text(stranger), 20_000n);
        expect(t.server.broadcasts.at(-1)?.chain).toBe(id);
      } finally {
        wallet.close();
      }
    });
  });

  it('keeps site coins out of BitNames messages, which sign with no seed', async () => {
    const t = await setup();
    t.server.sidechains = [create(ListSidechainsResponse_SidechainSchema, { slot: 2, title: 'BitNames' })];
    try {
      const sites = vaultSiteAddresses(t.vault, t.view.id);
      await sites.locked(() => t.wallet.connect.newAddress(site, 'bitnames', sites));
      await t.wallet.bitnames.receiveAddress();
      const own = t.vault.wallet(t.view.id).view.bitnamesAddresses;
      const add = (value: Uint8Array, valueSats: bigint, bitname?: Uint8Array) => {
        const txid = new Uint8Array(32).fill(t.server.utxos.length + 1);
        t.server.utxos.push(
          create(UtxoSchema, {
            address: { chain: Chain.BITNAMES, value },
            txid,
            vout: 0,
            valueSats,
            height: 50,
            bitnamesOutpoint: { kind: { case: 'regular', value: { txid, vout: 0 } } },
            bitname: bitname && { kind: { case: 'nameHash', value: bitname } },
          }),
        );
      };
      const nameHash = new Uint8Array(32).fill(8);
      add(own[0], 0n, nameHash);
      add(own[1], 10_000n);
      add(connectSidechainAddresses(seed(), paymentAccount(0), 0, 1, 2, 'bitnames')[0], 90_000n);
      await vi.waitFor(async () => {
        pushState(t.server);
        expect((await t.wallet.bitnames.balance()).confirmedSats).toBe(100_000n);
      });
      const from = { name: 'mine', nameHash: toHex(nameHash) };
      const to = { name: 'theirs', nameHash: toHex(new Uint8Array(32).fill(9)), owner: own[2], encryptionKey: bitnamesEncryptionXpubkey(seed(), 2) };
      await expect(t.wallet.bitnames.sendMessage({ from, to, text: 'hi', amountSats: 20_000n, feeSats: 1_000n })).rejects.toThrow(InsufficientFunds);
      await t.wallet.bitnames.sendMessage({ from, to, text: 'hi', amountSats: 2_000n, feeSats: 1_000n });
      expect(t.server.broadcasts.at(-1)?.chain).toBe(Chain.BITNAMES);
    } finally {
      t.wallet.close();
    }
  });
});

describe('connect Solana', () => {
  const solanaAddress = 'HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk';
  const walletKey = fromBase58(solanaAddress);

  /** A legacy transaction with one instruction, which `payer` signs and pays for. It has no signature yet. */
  const solanaTx = (payer: Uint8Array) =>
    Uint8Array.from([1, ...new Array(64).fill(0), 1, 0, 1, 2, ...payer, ...new Array(32).fill(0), ...new Array(32).fill(7), 1, 1, 1, 0, 0]);

  /** A simulation in which the wallet pays 2,502,570 lamports and a fee of 10. */
  const simulation = {
    context: { apiVersion: '5.1.0-alpha.0', slot: 650 },
    value: {
      err: null,
      fee: 10,
      accounts: [{ lamports: 7_497_420, owner: '11111111111111111111111111111111', data: ['', 'base64'], executable: false, space: 0 }],
      preBalances: [10_000_000, 0],
      postBalances: [7_497_420, 2_502_570],
      logs: [],
    },
  };

  async function solanaSetup(network: ConnectDeps['network'] = 'ecash') {
    const t = await setup(network);
    t.server.sidechains = [create(ListSidechainsResponse_SidechainSchema, { slot: 8, title: 'Solana' })];
    return t;
  }

  async function granted() {
    const t = await solanaSetup();
    await t.call({ method: 'connect', params: { chains: ['solana'] } });
    return t;
  }

  it('grants Solana by slot 8 on eCash only, and gives the address of the wallet key', async () => {
    const t = await granted();
    expect(t.prompts).toEqual([{ kind: 'connect', chains: ['solana'], sidechains: [{ title: 'Solana', slot: 8 }] }]);
    expect(await t.call({ method: 'getSolanaAccount', params: {} })).toEqual({ address: solanaAddress });
    expect(await t.code({ method: 'getSolanaAccount', params: {} }, otherSite)).toBe(errorCode.unauthorized);

    const signet = await solanaSetup('signet');
    expect(await signet.code({ method: 'connect', params: { chains: ['solana'] } })).toBe(errorCode.chainUnsupported);
  });

  it('shows the balance change and the fee of the simulation, and signs the message of the transaction after the approval', async () => {
    const t = await granted();
    t.solana.simulation = simulation;
    const tx = solanaTx(walletKey);
    const { transaction } = (await t.call({ method: 'signSolanaTransaction', params: { transaction: tx } })) as { transaction: string };
    expect(t.solana.simulated).toEqual([{ transaction: toBase64(tx), address: solanaAddress }]);
    expect(t.prompts.at(-1)).toEqual({ kind: 'solanaTransaction', effect: { changeSats: -250_258n, feeSats: 1n } });
    const signed = fromBase64Url(transaction);
    const parsed = parseTransaction(tx);
    expect(signed.subarray(1, 65)).toEqual(solanaSign(seed(), parsed.message));
    expect(signed.subarray(65)).toEqual(tx.subarray(65));
    expect(t.solana.sent).toEqual([]);
  });

  it('sends the signed transaction for signAndSend, and returns its signature', async () => {
    const t = await granted();
    t.solana.simulation = simulation;
    const result = await t.call({ method: 'signAndSendSolanaTransaction', params: { transaction: solanaTx(walletKey) } });
    expect(t.solana.sent).toHaveLength(1);
    expect(fromBase64Url(t.solana.sent[0]).subarray(1, 65)).toEqual(solanaSign(seed(), parseTransaction(solanaTx(walletKey)).message));
    expect(result).toEqual({ signature: '5VERv8NMvzbJMEkV8xnrLkEaWRtSz9CosKDYjCJjBRnbJLgp8uirBgmQpjKhoR4tjF3ZpRzrFmBV6UjKdiSZkQUW' });
  });

  it('shows a failed simulation, and never signs it', async () => {
    const t = await granted();
    t.solana.simulation = { ...simulation, value: { ...simulation.value, err: { InstructionError: [0, 'Custom'] } } };
    expect(await t.code({ method: 'signSolanaTransaction', params: { transaction: solanaTx(walletKey) } })).toBe(errorCode.userRejected);
    expect(t.prompts.at(-1)).toEqual({ kind: 'solanaTransaction', effect: undefined });

    t.solana.simulation = undefined;
    expect(await t.code({ method: 'signAndSendSolanaTransaction', params: { transaction: solanaTx(walletKey) } })).toBe(errorCode.userRejected);
    expect(t.prompts.at(-1)).toEqual({ kind: 'solanaTransaction', effect: undefined });
    expect(t.solana.sent).toEqual([]);
  });

  it('refuses a transaction that the wallet key does not sign, with no prompt', async () => {
    const t = await granted();
    t.solana.simulation = simulation;
    const prompts = t.prompts.length;
    expect(await t.code({ method: 'signSolanaTransaction', params: { transaction: solanaTx(new Uint8Array(32).fill(3)) } })).toBe(
      errorCode.invalidParams,
    );
    expect(await t.code({ method: 'signSolanaTransaction', params: { transaction: Uint8Array.of(1, 2) } })).toBe(errorCode.invalidParams);
    expect(t.prompts).toHaveLength(prompts);
  });

  it('signs a text message on the sign-message screen with the Solana key', async () => {
    const t = await granted();
    const result = await t.call({ method: 'signSolanaMessage', params: { message: 'Sign in to the DEX' } });
    expect(t.prompts.at(-1)).toEqual({ kind: 'signMessage', address: solanaAddress, message: 'Sign in to the DEX' });
    expect(result).toEqual({ signature: toBase64(solanaSign(seed(), new TextEncoder().encode('Sign in to the DEX'))) });
  });

  it('parses Solana requests from base64, and refuses bad base64 and non-text messages', () => {
    expect(message('signSolanaTransaction', { transaction: 'AQID' })).toMatchObject({
      kind: 'request',
      request: { method: 'signSolanaTransaction', params: { transaction: Uint8Array.of(1, 2, 3) } },
    });
    expect(message('signSolanaMessage', { message: 'aGk=' })).toMatchObject({ request: { params: { message: 'hi' } } });
    expect(message('getSolanaAccount', {})).toMatchObject({ request: { method: 'getSolanaAccount', params: {} } });
    expect(refusal('signSolanaTransaction', { transaction: 'A-B_' })).toBe(errorCode.invalidParams);
    expect(refusal('signSolanaTransaction', { transaction: 'A'.repeat(1648) })).toBe(errorCode.invalidParams);
    expect(refusal('signSolanaMessage', { message: '/w==' })).toBe(errorCode.invalidParams);
    expect(refusal('signSolanaMessage', { message: 'AA==' })).toBe(errorCode.invalidParams);
    expect(refusal('getSolanaAccount', { x: 1 })).toBe(errorCode.invalidParams);
  });
});
