// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create, fromBinary, toBinary } from '@bufbuild/protobuf';
import { Code, ConnectError, createClient, createRouterTransport } from '@connectrpc/connect';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it } from 'vitest';
import { DrivechainService, type ListSidechainsResponse_Sidechain, ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Chain, ChainService, GetWalletStateRequestSchema, UtxoSchema } from '@/gen/web/v1/chain_pb';
import type { ConnectSite } from '@/gen/web/v1/user_data_pb';
import { WalletSeedSchema, WalletViewSchema } from '@/gen/web/v1/wallet_data_pb';
import { accountLimit, activePaymentSlots, addressGap, type PaymentSidechain, paymentAccount, paymentSidechain } from '@/lib/connect/accounts';
import { recoveredSiteRecords, recoverSites } from '@/lib/connect/recovery';
import { publicReadClient } from '@/lib/wallet';
import { bitnamesAddressText } from '@/lib/wallet/browser-bitnames';
import { browserNodeProcedures, browserNodeTransport } from '@/lib/wallet/browser-node';
import { thunderAddressText, truthcoinAddressText } from '@/lib/wallet/browser-wallet';
import { toHex } from '@/lib/wallet/bytes';
import { indexedDbChatKeys, indexedDbDeviceKeys } from '@/lib/wallet/crypto';
import { solveAccountChallenge } from '@/lib/wallet/account-pow-search';
import { PublicSession } from '@/lib/wallet/public-session';
import { publicNodeTransport } from '@/lib/wallet/public-transport';
import type { VaultDeps } from '@/lib/wallet/vault';
import {
  connectL1Addresses,
  connectSidechainAddresses,
  connectSiteAccount,
  loadWalletCore,
  walletViewFromSeed,
} from '@/lib/wallet-core';
import { createWalletFromSeed } from '@/lib/wallet-setup';
import { accountWithWallet, containsBytes, FakeAuthenticator, newAccount, WebApiDouble } from './web-api-double';

const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const walletSeed = toBinary(WalletSeedSchema, create(WalletSeedSchema, { mnemonic }));
let view: Uint8Array;

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
  view = walletViewFromSeed(mnemonic, '', 'signet');
});

const slots = { thunder: 42, bitnames: 0, truthcoin: 255 };
const sidechainOf = { [Chain.THUNDER]: 'thunder', [Chain.BITNAMES]: 'bitnames', [Chain.TRUTHCOIN]: 'truthcoin' } as const;
const addressText = { thunder: thunderAddressText, bitnames: bitnamesAddressText, truthcoin: truthcoinAddressText };
type PaidChain = Chain.L1 | keyof typeof sidechainOf;

const sidechain = (title: string, slot: number) => create(ListSidechainsResponse_SidechainSchema, { title, slot });

/** A server whose enforcer has `names` active in `slots`, and a chain with no payment accounts in slot 9. */
function activeServer(...names: PaymentSidechain[]): WebApiDouble {
  const server = new WebApiDouble();
  server.sidechains = [sidechain('CoinShift', 9), ...names.map((name) => sidechain(name, slots[name]))];
  return server;
}

const sidechainAddresses = (name: PaymentSidechain, origin: string, start: number, count: number) =>
  connectSidechainAddresses(walletSeed, origin, start, count, slots[name], name);

const row = (s: ConnectSite) => [s.accountNumber, s.sidechain, s.sidechainSlot, s.l1Count, s.sidechainCount];

const l1Account = (origin: string) => connectSiteAccount(view, walletSeed, origin);

/** The address of account `origin` at `index`, from the wallet core. */
function paid(chain: PaidChain, origin: string, index: number): { value: Uint8Array; text: string } {
  if (chain !== Chain.L1) {
    const [value] = sidechainAddresses(sidechainOf[chain], origin, index, 1);
    return { value, text: addressText[sidechainOf[chain]](value) };
  }
  const [a] = connectL1Addresses(view, origin, l1Account(origin), index, 1);
  return { value: a.scriptPubkey, text: a.address };
}

/** An address whose outputs are all spent. */
function spent(server: WebApiDouble, chain: PaidChain, origin: string, index: number) {
  server.usedAddresses.add(`${chain}:${toHex(paid(chain, origin, index).value)}`);
}

function coin(server: WebApiDouble, chain: PaidChain, origin: string, index: number, valueSats: bigint) {
  const txid = crypto.getRandomValues(new Uint8Array(32));
  server.utxos.push(
    create(UtxoSchema, {
      address: { chain, value: paid(chain, origin, index).value },
      txid,
      vout: 0,
      valueSats,
      height: 90,
      ...(chain !== Chain.L1 && { [`${sidechainOf[chain]}Outpoint`]: { kind: { case: 'regular', value: { txid, vout: 0 } } } }),
    }),
  );
}

const method = ChainService.method.getWalletState;

/** `server` behind a transport that records the addresses of each GetWalletState call. */
function counted(server: WebApiDouble) {
  const { transport } = server.browser();
  const batches: { chain: Chain; value: Uint8Array }[][] = [];
  const counting: typeof transport = {
    unary: (m, signal, timeoutMs, header, input, values) => {
      if (m.name === method.name && m.parent.typeName === method.parent.typeName) {
        const { addresses } = create(GetWalletStateRequestSchema, input as never);
        batches.push(addresses.map((a) => ({ chain: a.chain, value: a.value })));
      }
      return transport.unary(m, signal, timeoutMs, header, input, values);
    },
    stream: (...args) => transport.stream(...args),
  };
  return { transport: counting, batches };
}

/** The state answers of `server` with no account session. */
function stateOnly(server: WebApiDouble) {
  const batches: { chain: Chain; value: Uint8Array }[][] = [];
  const transport = createRouterTransport(({ service }) => {
    service(DrivechainService, { listSidechains: () => ({ sidechains: server.sidechains }) });
    service(ChainService, {
      getWalletState: (req) => {
        batches.push(req.addresses);
        return { state: server.state(req.addresses) };
      },
    });
  });
  return { transport, batches };
}

function device(transport: VaultDeps['transport'], passkeys: FakeAuthenticator): VaultDeps {
  return {
    transport,
    passkeys,
    deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
    chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
  };
}

describe('payment accounts', () => {
  it('names accounts 0 to 255 only', () => {
    expect([accountLimit, addressGap]).toEqual([256, 5]);
    expect(paymentAccount(0)).toBe('urn:bitwindow:payment:0');
    expect(paymentAccount(255)).toBe('urn:bitwindow:payment:255');
    for (const bad of [-1, 256, 1.5, Number.NaN]) {
      expect(() => paymentAccount(bad)).toThrow(RangeError);
    }
  });
});

describe('activePaymentSlots', () => {
  const read = async (...sidechains: ListSidechainsResponse_Sidechain[]) => {
    const server = new WebApiDouble();
    server.sidechains = sidechains;
    return Object.fromEntries(await activePaymentSlots(stateOnly(server).transport));
  };

  it('reads the slots from the enforcer, and skips the other sidechains', async () => {
    expect(await read(sidechain('Truthcoin', 255), sidechain('CoinShift', 9), sidechain(' bITnAMES ', 0), sidechain('Thunder', 42))).toEqual(slots);
    expect(await read(sidechain('Thunder Orchard', 9), sidechain('BitNames', 2))).toEqual({ bitnames: 2 });
    expect(await read()).toEqual({});
  });

  it.each(['Thunder', 'BitNames', 'Truthcoin'])('omits %s with two slots or a bad slot, and keeps the others', async (title) => {
    const all = [sidechain('Thunder', 42), sidechain('BitNames', 0), sidechain('Truthcoin', 255)];
    const others = Object.fromEntries(Object.entries(slots).filter(([name]) => name !== title.toLowerCase()));
    expect(await read(...all, sidechain(` ${title.toUpperCase()} `, 7))).toEqual(others);
    expect(await read(...all.filter((s) => s.title !== title), sidechain(title, 256))).toEqual(others);
  });
});

describe('paymentSidechain', () => {
  it('reads the payment sidechains, and rejects an empty value and other sidechains', () => {
    expect(['thunder', 'bitnames', 'truthcoin'].map(paymentSidechain)).toEqual(['thunder', 'bitnames', 'truthcoin']);
    expect(() => paymentSidechain('')).toThrow('"" is not a payment sidechain');
    expect(() => paymentSidechain('coinshift')).toThrow('"coinshift" is not a payment sidechain');
  });
});

describe('recoverSites', () => {
  it('finds sparse and spent addresses over full gaps, apart for each chain and account', async () => {
    const server = activeServer('thunder');
    const [zero, one, two] = [0, 1, 2].map(paymentAccount);
    spent(server, Chain.L1, zero, 3);
    coin(server, Chain.L1, zero, 4, 1_000n);
    spent(server, Chain.L1, zero, 9);
    spent(server, Chain.L1, zero, 15);
    spent(server, Chain.L1, one, 0);
    spent(server, Chain.THUNDER, two, 1);
    coin(server, Chain.THUNDER, two, 6, 2_000n);
    const { transport, batches } = stateOnly(server);

    const found = await recoverSites(transport, { view, walletSeed }, 4);

    expect(found.map(row)).toEqual([
      [0, '', undefined, 10, 0],
      [1, '', undefined, 1, 0],
      [2, 'thunder', slots.thunder, 0, 7],
    ]);
    expect(found.map((s) => s.origin)).toEqual([zero, one, two]);
    expect(found.map((s) => s.l1Account)).toEqual([zero, one, two].map(l1Account));
    expect(found[0].sidechainAddresses).toEqual([]);
    expect(found[2].sidechainAddresses).toEqual(sidechainAddresses('thunder', two, 0, 12));
    expect(batches.flat().length).toBe(4 * 2 * 5 + (5 + 5) + 1 + (2 + 5));

    const records = recoveredSiteRecords(create(WalletViewSchema, { recoveredSites: found }));
    expect(records.map((s) => [s.accountNumber, s.sidechain, s.sidechainSlot])).toEqual([
      [0, undefined, undefined],
      [1, undefined, undefined],
      [2, 'thunder', slots.thunder],
    ]);
  });

  it('gives each paid sidechain of an account its own row, with the L1 count in one of them', async () => {
    const server = activeServer('bitnames', 'truthcoin', 'thunder');
    const [one, three] = [paymentAccount(1), paymentAccount(3)];
    coin(server, Chain.L1, one, 2, 1_000n);
    for (const index of [4, 9]) {
      coin(server, Chain.BITNAMES, one, index, 2_000n);
      coin(server, Chain.TRUTHCOIN, one, index, 3_000n);
    }
    spent(server, Chain.TRUTHCOIN, three, 4);
    const { transport, batches } = stateOnly(server);

    const found = await recoverSites(transport, { view, walletSeed }, 4);

    expect(found.map(row)).toEqual([
      [1, 'bitnames', slots.bitnames, 3, 10],
      [1, 'truthcoin', slots.truthcoin, 0, 10],
      [3, 'truthcoin', slots.truthcoin, 0, 5],
    ]);
    expect(found.map((s) => s.l1Account)).toEqual([one, one, three].map(l1Account));
    expect(found[0].sidechainAddresses).toEqual(sidechainAddresses('bitnames', one, 0, 15));
    expect(found[1].sidechainAddresses).toEqual(sidechainAddresses('truthcoin', one, 0, 15));
    expect(batches.flat().length).toBe(4 * 4 * 5 + 3 + 2 * 10 + 5);

    const records = recoveredSiteRecords(create(WalletViewSchema, { recoveredSites: found }));
    expect(records.map((s) => [s.sidechain, s.sidechainSlot, s.l1Count, s.sidechainCount])).toEqual([
      ['bitnames', slots.bitnames, 3, 10],
      ['truthcoin', slots.truthcoin, 3, 10],
      ['truthcoin', slots.truthcoin, 0, 5],
    ]);
  });

  it('finds L1 and BitNames payments while Thunder has two slots', async () => {
    const server = activeServer('thunder', 'bitnames');
    server.sidechains.push(sidechain('Thunder', 7));
    const [zero, one] = [0, 1].map(paymentAccount);
    spent(server, Chain.L1, zero, 0);
    coin(server, Chain.L1, one, 4, 1_000n);
    coin(server, Chain.BITNAMES, one, 4, 2_000n);
    spent(server, Chain.THUNDER, one, 0);

    const found = await recoverSites(stateOnly(server).transport, { view, walletSeed }, 2);

    expect(found.map(row)).toEqual([
      [0, '', undefined, 1, 0],
      [1, 'bitnames', slots.bitnames, 5, 5],
    ]);
  });

  it.each([0, 1])('scans one L1 path and the Thunder path of slot %i', async (slot) => {
    const server = activeServer();
    server.sidechains.push(sidechain('Thunder', slot));
    const { transport, batches } = stateOnly(server);
    await recoverSites(transport, { view, walletSeed }, 1);
    const origin = paymentAccount(0);
    const values = (chain: Chain) => batches.flat().flatMap((a) => (a.chain === chain ? [a.value] : []));
    expect(values(Chain.L1)).toEqual(connectL1Addresses(view, origin, l1Account(origin), 0, addressGap).map((a) => a.scriptPubkey));
    expect(values(Chain.THUNDER)).toEqual(connectSidechainAddresses(walletSeed, origin, 0, addressGap, slot, 'thunder'));
  });

  it.each([
    { names: ['thunder'], chains: 2, total: 2560 },
    { names: ['thunder', 'bitnames', 'truthcoin'], chains: 4, total: 5120 },
  ] as const)('reads $total initial addresses for L1 and $names', { timeout: 180_000 }, async ({ names, chains, total }) => {
    const { transport, batches } = stateOnly(activeServer(...names));
    expect(await recoverSites(transport, { view, walletSeed })).toEqual([]);
    const addresses = batches.flat().map((a) => `${a.chain}:${toHex(a.value)}`);
    expect(addresses).toHaveLength(total);
    expect(new Set(addresses).size).toBe(total);
    expect(new Set(batches.flat().map((a) => a.chain)).size).toBe(chains);
  });

  it('reads only L1 when no payment sidechain is active', async () => {
    const server = activeServer();
    spent(server, Chain.L1, paymentAccount(1), 0);
    const { transport, batches } = stateOnly(server);

    const found = await recoverSites(transport, { view, walletSeed }, 2);

    expect(found.map(row)).toEqual([
      [1, '', undefined, 1, 0],
    ]);
    expect(batches.map((batch) => batch.length)).toEqual([2 * 5, 1]);
  });

  it.each([Chain.THUNDER, Chain.BITNAMES, Chain.TRUTHCOIN] as const)('throws when the server sends no state of chain %i', async (missing) => {
    const server = activeServer('thunder', 'bitnames', 'truthcoin');
    const transport = createRouterTransport(({ service }) => {
      service(DrivechainService, { listSidechains: () => ({ sidechains: server.sidechains }) });
      service(ChainService, {
        getWalletState: (req) => ({ state: { chains: server.state(req.addresses).chains.filter((c) => c.chain !== missing) } }),
      });
    });
    await expect(recoverSites(transport, { view, walletSeed }, 1)).rejects.toThrow(`the server sent no ${Chain[missing]} state`);
  });
});

describe('seed import', () => {
  it('finds all payments of a seed in accounts 0 to 255, and reopens them with no prompt', { timeout: 180_000 }, async () => {
    const server = activeServer('thunder', 'bitnames', 'truthcoin');
    const [account17, account255] = [17, 255].map(paymentAccount);
    coin(server, Chain.L1, account255, 4, 30_000n);
    coin(server, Chain.THUNDER, account255, 4, 7_000n);
    coin(server, Chain.THUNDER, account255, 9, 5_000n);
    coin(server, Chain.BITNAMES, account255, 4, 2_000n);
    spent(server, Chain.TRUTHCOIN, account255, 9);
    spent(server, Chain.TRUTHCOIN, account255, 4);
    coin(server, Chain.L1, account17, 2, 1_000n);
    const auth = new FakeAuthenticator();
    const { transport, batches } = counted(server);
    const deps = device(transport, auth);
    const session = () =>
      new PublicSession({ accountPow: solveAccountChallenge, vault: deps, read: publicReadClient(transport), immediateSignIn: async () => false });
    const s = session();
    await s.start();
    await s.createPasskey();
    const node = publicNodeTransport({ wallet: browserNodeTransport(s), local: browserNodeProcedures, server: transport });
    await createWalletFromSeed(
      createClient(WalletManagerService, node),
      { mnemonic, passphrase: '' },
      { mode: NodeMode.LIGHT, taken: [], imported: true },
    );

    expect(auth.prompts).toBe(1);
    // Only the reads of the open wallet, after the search, hold Coinshift addresses.
    const scans = batches.slice(0, batches.findIndex((b) => b.some((a) => a.chain === Chain.COINSHIFT)));
    expect(Math.max(...batches.map((b) => b.length))).toBe(1000);
    const scanned = new Set(scans.flat().map((a) => `${a.chain}:${toHex(a.value)}`));
    expect(scanned.size).toBe(256 * 4 * 5 + 6 * 5 + 3);
    for (const sent of server.requests) {
      expect(containsBytes(sent, new TextEncoder().encode('urn:bitwindow'))).toBe(false);
      expect(containsBytes(sent, new TextEncoder().encode(mnemonic))).toBe(false);
      expect(containsBytes(sent, new TextEncoder().encode(l1Account(account255)))).toBe(false);
    }
    s.open().wallet.close();

    const again = session();
    await again.start();
    const { vault, wallet, walletId } = again.open();
    try {
      await wallet.connect.watchSites();
      expect(auth.prompts).toBe(1);
      expect(vault.userData(walletId)).toEqual([]);
      expect(vault.wallet(walletId).view.recoveredSites.map(row)).toEqual([
        [17, '', undefined, 3, 0],
        [255, 'thunder', slots.thunder, 5, 10],
        [255, 'bitnames', slots.bitnames, 0, 5],
        [255, 'truthcoin', slots.truthcoin, 0, 10],
      ]);
      expect((await wallet.balance('l1')).confirmedSats).toBe(31_000n);
      expect((await wallet.balance('thunder')).confirmedSats).toBe(12_000n);
      expect(wallet.utxos('l1').map((u) => u.address).sort()).toEqual([paid(Chain.L1, account255, 4).text, paid(Chain.L1, account17, 2).text].sort());
      expect(wallet.connect.owns('thunder', paid(Chain.THUNDER, account255, 9).text)).toBe(true);
      expect(wallet.connect.owns('bitnames', paid(Chain.BITNAMES, account255, 4).text)).toBe(true);
      expect(wallet.connect.owns('truthcoin', paid(Chain.TRUTHCOIN, account255, 9).text)).toBe(true);
    } finally {
      wallet.close();
    }
  });

  it('does not search for a new seed, or on another network', async () => {
    const server = new WebApiDouble();
    const { transport, batches } = counted(server);
    const vault = await accountWithWallet(device(transport, new FakeAuthenticator()), 'Laptop', { name: 'Main', network: 'signet', mnemonic });
    await vault.createWallet({ name: 'Regtest', network: 'regtest', mnemonic, imported: true });
    expect(batches).toEqual([]);
    expect(vault.wallets().map((w) => w.view.recoveredSites)).toEqual([[], []]);
  });

  it('stores no wallet when a read of the search fails', async () => {
    const server = new WebApiDouble();
    const { transport } = server.browser();
    const failing: typeof transport = {
      unary: (m, ...rest) => {
        if (m.name === method.name) {
          return Promise.reject(new ConnectError('the server is busy', Code.Unavailable));
        }
        return transport.unary(m, ...rest);
      },
      stream: (...args) => transport.stream(...args),
    };
    const vault = await newAccount(device(failing, new FakeAuthenticator()), 'Laptop');
    await expect(vault.createWallet({ name: 'Main', network: 'signet', mnemonic, imported: true })).rejects.toThrow('the server is busy');
    expect(server.accounts.get(vault.accountId)?.wallets.size).toBe(0);
  });

  it('keeps a wallet view made before the recovery readable', () => {
    expect(fromBinary(WalletViewSchema, view).recoveredSites).toEqual([]);
  });
});
