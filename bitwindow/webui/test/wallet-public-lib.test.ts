// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createClient, createRouterTransport } from '@connectrpc/connect';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it } from 'vitest';
import { ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { ExplorerService } from '@/gen/explorer/v1/explorer_pb';
import { GetSyncStatusResponseSchema, OrchestratorService, SidechainType } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Chain, UtxoSchema, WalletTransactionSchema } from '@/gen/web/v1/chain_pb';
import { InsufficientFunds, indexedDbDeviceKeys } from '@/lib/wallet';
import { browserNodeProcedures, browserNodeTransport, serverBinaries } from '@/lib/wallet/browser-node';
import { orderCoins } from '@/lib/wallet/browser-wallet';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import { publicReadClient } from '@/lib/wallet/public-read';
import { PublicSession, walletNetwork } from '@/lib/wallet/public-session';
import { isPublicRead, publicNodeTransport } from '@/lib/wallet/public-transport';
import { type L1Utxo, l1Addresses, loadWalletCore } from '@/lib/wallet-core';
import { FakeAuthenticator, WebApiDouble } from './web-api-double';

const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const otherL1 = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

/** A server node read forward that answers one mainchain info call, and an explorer overview. */
function nodeReads(chain: string) {
  return createRouterTransport(({ service }) => {
    service(OrchestratorService, { getMainchainBlockchainInfo: () => ({ chain, blocks: 100 }) });
    service(ExplorerService, { getOverview: () => ({}) });
  });
}

function storage() {
  const items = new Map<string, string>();
  return {
    getItem: (key: string) => items.get(key) ?? null,
    setItem: (key: string, value: string) => void items.set(key, value),
    removeItem: (key: string) => void items.delete(key),
  };
}

function setup() {
  const server = new WebApiDouble();
  const auth = new FakeAuthenticator();
  const browser = server.browser();
  const deviceKeys = indexedDbDeviceKeys('bitwindow-web', new IDBFactory());
  const active = storage();
  const session = (transport = browser.transport) =>
    new PublicSession({
      vault: { transport, passkeys: auth, deviceKeys },
      read: publicReadClient(nodeReads('signet')),
      activeWallets: active,
    });
  return { server, auth, browser, session };
}

/** The node clients of public mode, as the pages get them. */
function nodeClients(session: PublicSession) {
  const transport = publicNodeTransport({
    wallet: browserNodeTransport(session),
    local: browserNodeProcedures,
    server: nodeReads('signet'),
  });
  return {
    walletManager: createClient(WalletManagerService, transport),
    orchestrator: createClient(OrchestratorService, transport),
    explorer: createClient(ExplorerService, transport),
  };
}

/** Signet transaction with one output of `sats` to `script`. */
function fundingTx(script: Uint8Array, sats: bigint, inputByte: number): Uint8Array<ArrayBuffer> {
  const value = new Uint8Array(8);
  new DataView(value.buffer).setBigUint64(0, sats, true);
  return Uint8Array.from([
    ...[2, 0, 0, 0, 1],
    ...new Uint8Array(32).fill(inputByte),
    ...[0, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, 1],
    ...value,
    script.length,
    ...script,
    ...[0, 0, 0, 0],
  ]);
}

async function sha256d(raw: Uint8Array<ArrayBuffer>): Promise<Uint8Array> {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', await crypto.subtle.digest('SHA-256', raw)));
}

/** Makes a NOP5 treasury output the CTIP of slot 9. */
async function setCtip(server: WebApiDouble) {
  const raw = fundingTx(Uint8Array.from([0xb4, 0x01, 9, 0x51]), 500_000n, 0xc7);
  const txid = await sha256d(raw);
  server.rawTransactions.set(toHex(txid), raw);
  server.sidechains = [
    create(ListSidechainsResponse_SidechainSchema, { slot: 9, chaintipTxid: toHex(txid.slice().reverse()), chaintipVout: 0 }),
  ];
}

/** Pays `sats` to the receive address `index` of the open wallet. */
async function fund(server: WebApiDouble, session: PublicSession, index: number, sats: bigint) {
  const { vault, walletId } = session.open();
  const [address] = l1Addresses(vault.wallet(walletId).viewBytes, false, index, 1);
  const raw = fundingTx(address.scriptPubkey, sats, index + 1);
  const txid = await sha256d(raw);
  server.rawTransactions.set(toHex(txid), raw);
  server.utxos.push(
    create(UtxoSchema, {
      address: { chain: Chain.L1, value: address.scriptPubkey },
      txid,
      vout: 0,
      valueSats: sats,
      height: 90,
    }),
  );
}

describe('walletNetwork', () => {
  it('maps the Core chain of the server node to a wallet network', () => {
    expect(walletNetwork('regtest')).toBe('regtest');
    expect(walletNetwork('signet')).toBe('signet');
    expect(walletNetwork('main')).toBe('ecash');
    expect(() => walletNetwork('testnet4')).toThrow(/testnet4/);
  });
});

describe('PublicSession', () => {
  it('starts signed out, creates an account, reopens with the device key and signs in again', async () => {
    const { auth, server, session } = setup();
    const first = session();
    await first.start();
    expect(first.snapshot().status).toBe('signedOut');

    await first.createAccount({ name: 'Main', mnemonic });
    const created = first.open();
    expect(created.vault.wallet(created.walletId).view.network).toBe('signet');
    await first.addWallet({ name: 'Second', mnemonic });
    const secondId = first.open().walletId;
    expect(secondId).not.toBe(created.walletId);

    const prompts = auth.prompts;
    const reopened = session();
    await reopened.start();
    expect(reopened.open().walletId).toBe(secondId);
    expect(auth.prompts).toBe(prompts);

    await reopened.signOut();
    expect(reopened.snapshot().status).toBe('signedOut');

    const other = session(server.browser().transport);
    await other.signIn();
    expect(other.open().walletId).toBe(secondId);
    expect(auth.prompts).toBe(prompts + 1);
  });

  it('fails the start when the server node runs a chain that the wallet does not support', async () => {
    const server = new WebApiDouble();
    const session = new PublicSession({
      vault: { transport: server.browser().transport, passkeys: new FakeAuthenticator() },
      read: publicReadClient(nodeReads('testnet4')),
    });
    await expect(session.createAccount({ name: 'Main', mnemonic })).rejects.toThrow(/testnet4/);
    expect(server.accounts.size).toBe(0);
  });
});

describe('publicNodeTransport', () => {
  it('sends wallet calls to the browser wallet and reads to the server, and refuses other calls', async () => {
    const { session } = setup();
    const s = session();
    await s.start();
    const clients = nodeClients(s);
    expect((await clients.walletManager.getWalletStatus({})).state).toBe(WalletState.NO_WALLET);
    expect((await clients.orchestrator.getMainchainBlockchainInfo({})).blocks).toBe(100);
    expect(isPublicRead(ExplorerService.method.getOverview)).toBe(true);
    await expect(clients.walletManager.getNodeMode({})).rejects.toMatchObject({ code: Code.Unimplemented });
    await expect(clients.walletManager.unlockWallet({ password: 'x' })).rejects.toThrow(ConnectError);
  });
});

describe('browser node', () => {
  it('waits for the session start and keeps the message of a wallet error', async () => {
    const { session } = setup();
    const s = session();
    await s.createAccount({ name: 'Main', mnemonic });
    const reopened = session();
    const clients = nodeClients(reopened);
    const status = clients.walletManager.getWalletStatus({});
    await reopened.start();
    expect((await status).state).toBe(WalletState.UNLOCKED);

    await reopened.signOut();
    await expect(clients.walletManager.getNewAddress({})).rejects.toThrow('[unknown] sign in to use the wallet');
  });

  it('answers the wallet manager from the open wallet and sends with one passkey prompt', async () => {
    const { auth, server, session } = setup();
    const s = session();
    await s.start();
    const clients = nodeClients(s);
    const { walletId } = await clients.walletManager.generateWallet({ name: 'Main', customMnemonic: mnemonic });
    await fund(server, s, 0, 100_000n);
    await fund(server, s, 1, 50_000n);
    await s.switchWallet(walletId);

    const status = await clients.walletManager.getWalletStatus({});
    expect(status).toMatchObject({ state: WalletState.UNLOCKED, activeWalletId: walletId, activeWalletName: 'Main' });
    expect(await clients.walletManager.getBalance({ walletId })).toMatchObject({ confirmedSats: 150_000 });
    expect((await clients.walletManager.listUnspent({ walletId })).utxos).toHaveLength(2);
    await expect(clients.walletManager.getBalance({ walletId: 'other' })).rejects.toThrow();

    const destinations = { [otherL1]: 30_000n };
    await expect(
      clients.walletManager.sendTransaction({ walletId, destinations, feeRateSatPerVbyte: 1, opReturnHex: '00' }),
    ).rejects.toMatchObject({ code: Code.Unimplemented });

    const prompts = auth.prompts;
    const { txid } = await clients.walletManager.sendTransaction({ walletId, destinations, feeRateSatPerVbyte: 1 });
    expect(txid).toMatch(/^[0-9a-f]{64}$/);
    expect(auth.prompts).toBe(prompts + 1);
    expect(server.broadcasts.at(-1)?.chain).toBe(Chain.L1);
  });

  it('takes the fee from the amount of the recipient, also for the full balance', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createAccount({ name: 'Main', mnemonic });
    await fund(server, s, 0, 100_000n);
    await fund(server, s, 1, 50_000n);
    await s.switchWallet(s.open().walletId);
    const { walletId } = s.open();
    const clients = nodeClients(s);

    const wallet = s.open().wallet;
    const all = await wallet.previewL1({ recipients: [{ address: otherL1, valueSats: 150_000n }], feeRateSatVb: 2, feeFrom: otherL1 });
    expect(all.feeSats).toBeGreaterThan(0n);
    expect(all.outputs.map((o) => o.valueSats)).toEqual([150_000n - all.feeSats]);
    const part = await wallet.previewL1({ recipients: [{ address: otherL1, valueSats: 30_000n }], feeRateSatVb: 2, feeFrom: otherL1 });
    expect(part.outputs.find((o) => !o.change)?.valueSats).toBe(30_000n - part.feeSats);

    const destinations = { [otherL1]: 150_000n };
    const max = await clients.walletManager.previewSend({ walletId, destinations, feeRateSatPerVbyte: 2, subtractFeeFromAddress: otherL1 });
    expect(max.feeSats).toBe(all.feeSats);
    const recipientPays = await clients.walletManager.previewSend({ walletId, destinations, feeRateSatPerVbyte: 2, subtractFeeFromAmount: true });
    expect(recipientPays.feeSats).toBe(all.feeSats);
  });

  it('lists a send with its amount and its fee apart', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createAccount({ name: 'Main', mnemonic });
    const { vault, walletId } = s.open();
    const [address] = l1Addresses(vault.wallet(walletId).viewBytes, false, 0, 1);
    server.usedAddresses.add(`${Chain.L1}:${toHex(address.scriptPubkey)}`);
    server.transactions = [
      create(WalletTransactionSchema, { chain: Chain.L1, txid: new Uint8Array(32).fill(4), height: 90, netSats: -30_141n, feeSats: 141n }),
    ];
    const [tx] = (await nodeClients(s).walletManager.listTransactions({ walletId })).transactions;
    expect(tx).toMatchObject({ category: 'send', amountSats: -30_000n });
    expect(tx.fee).toBeCloseTo(-0.00000141);
  });

  it('lists the deposits of the wallet from their raw transactions', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createAccount({ name: 'Main', mnemonic });
    await fund(server, s, 0, 100_000n);
    await s.switchWallet(s.open().walletId);
    const { walletId } = s.open();
    await setCtip(server);
    const txid = await s.open().wallet.depositToSidechain(9, '2oc4iJyBmMLn9max1ceg3Qdjdm1g', 40_000n, 1);
    const [funding] = server.rawTransactions.keys();
    server.rawTransactions.set(toHex(fromHex(txid).reverse()), server.broadcasts[0].raw);
    server.transactions = [
      create(WalletTransactionSchema, { chain: Chain.L1, txid: fromHex(txid).reverse(), height: 95, netSats: -40_200n, feeSats: 200n }),
      create(WalletTransactionSchema, { chain: Chain.L1, txid: fromHex(funding), height: 90, netSats: -1n }),
    ];
    const clients = nodeClients(s);
    const { deposits } = await clients.walletManager.listSidechainDeposits({ slot: 9, walletId });
    expect(deposits).toHaveLength(1);
    expect(deposits[0]).toMatchObject({ txid, slot: 9, destination: '2oc4iJyBmMLn9max1ceg3Qdjdm1g', amountSats: 40_000n, feeSats: 200n });
    expect((await clients.walletManager.listSidechainDeposits({ slot: 2, walletId })).deposits).toHaveLength(0);
    expect(await clients.walletManager.getSidechainDepositTotals({ walletId, sinceUnix: 0n })).toMatchObject({
      totalSats: 40_000n,
      recentSats: 40_000n,
    });
  });

  it('gives InsufficientFunds when the coins do not pay the send', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createAccount({ name: 'Main', mnemonic });
    await fund(server, s, 0, 10_000n);
    await s.switchWallet(s.open().walletId);
    const send = { recipients: [{ address: otherL1, valueSats: 20_000n }], feeRateSatVb: 1 };
    await expect(s.open().wallet.previewL1(send)).rejects.toThrow(InsufficientFunds);
    await expect(s.open().wallet.previewL1({ ...send, order: 'largest' })).rejects.toThrow(InsufficientFunds);
    await expect(
      s.open().wallet.previewL1({ ...send, inputs: [{ txid: '09'.repeat(32), vout: 0 }] }),
    ).rejects.toThrow(/not a spendable coin/);
  });
});

describe('serverBinaries', () => {
  it('takes the sidechain state from its read and not from the drivechaind sync status', () => {
    const sync = create(GetSyncStatusResponseSchema, {
      mainchain: { blocks: 10 },
      enforcer: { error: 'not running' },
      sidechains: [{ type: SidechainType.THUNDER, sync: { error: 'not running' } }],
    });
    const titles = new Map([[9, 'Thunder']]);
    const [core, enforcer, thunder] = serverBinaries(sync, titles, new Map([['thunder', '']]));
    expect(core).toMatchObject({ name: 'bitcoind', connected: true });
    expect(enforcer).toMatchObject({ name: 'enforcer', connected: false, connectionError: 'not running' });
    expect(thunder).toMatchObject({ name: 'thunder', slot: 9, displayName: 'Thunder', connected: true });
    expect(serverBinaries(sync, titles, new Map([['thunder', 'down']]))[2]).toMatchObject({ connected: false, connectionError: 'down' });
    expect(serverBinaries(sync, new Map(), new Map())).toHaveLength(2);
  });
});

describe('orderCoins', () => {
  const coin = (valueSats: bigint, byte: number): L1Utxo => ({
    txid: new Uint8Array(32).fill(byte),
    vout: 0,
    valueSats,
    change: false,
    index: byte,
  });
  const coins = [coin(5n, 1), coin(9n, 2), coin(1n, 3)];
  const values = (list: L1Utxo[]) => list.map((c) => c.valueSats);

  it('sorts by value and shuffles without a loss', () => {
    expect(values(orderCoins(coins, 'largest'))).toEqual([9n, 5n, 1n]);
    expect(values(orderCoins(coins, 'smallest'))).toEqual([1n, 5n, 9n]);
    const shuffled = orderCoins(coins, 'random');
    expect(shuffled.map((c) => toHex(c.txid)).sort()).toEqual(coins.map((c) => toHex(c.txid)).sort());
    expect(values(coins)).toEqual([5n, 9n, 1n]);
  });
});
