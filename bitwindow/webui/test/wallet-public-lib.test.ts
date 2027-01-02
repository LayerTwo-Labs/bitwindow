import { BitcoinService } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { createWalletFromSeed } from '@/lib/wallet-setup';
// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createClient, createRouterTransport } from '@connectrpc/connect';
import { QueryClient } from '@tanstack/react-query';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it, vi } from 'vitest';
import { ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { ExplorerService } from '@/gen/explorer/v1/explorer_pb';
import { GetSyncStatusResponseSchema, OrchestratorService, SidechainType } from '@/gen/orchestrator/v1/orchestrator_pb';
import { NodeMode, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Chain, UtxoSchema, WalletTransactionSchema } from '@/gen/web/v1/chain_pb';
import { WatchEventSchema } from '@/gen/web/v1/watch_pb';
import type { WebSidechain } from '@/lib/mode';
import { keys } from '@/lib/queries';
import { refreshOnSession } from '@/lib/rpc';
import { InsufficientFunds, indexedDbChatKeys, indexedDbDeviceKeys } from '@/lib/wallet';
import { solveAccountChallenge } from '@/lib/wallet/account-pow-search';
import { browserNodeProcedures, browserNodeTransport, serverBinaries } from '@/lib/wallet/browser-node';
import { orderCoins, watchedBranches } from '@/lib/wallet/browser-wallet';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import { publicReadClient } from '@/lib/wallet/public-read';
import { PublicSession, walletNetwork } from '@/lib/wallet/public-session';
import { isPublicRead, publicNodeTransport } from '@/lib/wallet/public-transport';
import { PasskeyCancelled, PasskeyUnavailable } from '@/lib/wallet/webauthn';
import { type AccountChallenge, accountPowCounter, type L1Utxo, l1Addresses, loadWalletCore } from '@/lib/wallet-core';
import { walletGradientFromId } from '@/lib/wallet-gradient';
import { containsBytes, FakeAuthenticator, WebApiDouble } from './web-api-double';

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

function setup(immediate = false) {
  const server = new WebApiDouble();
  const auth = new FakeAuthenticator();
  const browser = server.browser();
  const deviceKeys = indexedDbDeviceKeys('bitwindow-web', new IDBFactory());
  const chatKeys = indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory());
  const active = storage();
  const session = (transport = browser.transport, store = active) =>
    new PublicSession({
      accountPow: solveAccountChallenge,
      vault: { transport, passkeys: auth, deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()), chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()) },
      read: publicReadClient(nodeReads('signet')),
      storage: store,
      immediateSignIn: async () => immediate,
    });
  const sameDevice = (transport = browser.transport, store = active) =>
    new PublicSession({
      accountPow: solveAccountChallenge,
      vault: { transport, passkeys: auth, deviceKeys, chatKeys },
      read: publicReadClient(nodeReads('signet')),
      storage: store,
      immediateSignIn: async () => immediate,
    });
  return { server, auth, browser, session: sameDevice, newDevice: session, storage };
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
    bitcoin: createClient(BitcoinService, transport),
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

describe('Get Started and Sign In', () => {
  it('makes a passkey with no sign-in prompt when the browser has no immediate sign-in', async () => {
    const { server, auth, session } = setup();
    const s = session();
    await s.start();
    expect(s.usedPasskeyBefore).toBe(false);
    await s.getStarted();
    expect(auth.gets).toHaveLength(0);
    expect(auth.prompts).toBe(1);
    expect(auth.credentials).toHaveLength(1);
    expect(server.accounts.size).toBe(1);
    expect(s.usedPasskeyBefore).toBe(true);
    expect(s.snapshot().status).toBe('noWallet');
    await s.addWallet({ name: 'Main', mnemonic });
    expect(s.snapshot().status).toBe('open');
  });

  it('makes no passkey when a sign-in finds none', async () => {
    const { server, auth, session } = setup();
    const s = session();
    await s.start();
    expect(await s.signInWithExistingPasskey()).toBe('noPasskeyFound');
    expect(auth.credentials).toHaveLength(0);
    expect(server.accounts.size).toBe(0);
    expect(s.snapshot().status).toBe('signedOut');
  });

  it('signs in with an existing passkey on a new browser with no immediate sign-in', async () => {
    const { server, auth, session, newDevice } = setup();
    const first = session();
    await first.createPasskey();
    await first.addWallet({ name: 'Main', mnemonic });
    const other = newDevice(server.browser().transport, storage());
    expect(await other.signInWithExistingPasskey()).toBe('signedIn');
    expect(auth.credentials).toHaveLength(1);
    expect(server.accounts.size).toBe(1);
    expect(other.open().vault.accountId).toBe(first.open().vault.accountId);
  });

  it('gives no passkey found when the user closes the prompt, and signs in on a new try', async () => {
    const { server, auth, session, newDevice } = setup();
    const first = session();
    await first.createPasskey();
    await first.addWallet({ name: 'Main', mnemonic });
    const other = newDevice(server.browser().transport, storage());
    auth.cancelNext = true;
    expect(await other.signInWithExistingPasskey()).toBe('noPasskeyFound');
    expect(await other.signInWithExistingPasskey()).toBe('signedIn');
    expect(auth.credentials).toHaveLength(1);
    expect(other.open().vault.accountId).toBe(first.open().vault.accountId);
  });

  it('throws other sign-in errors and makes no passkey', async () => {
    const { server, auth, session } = setup();
    const s = session();
    auth.failNext = new DOMException('broken', 'UnknownError');
    await expect(s.signInWithExistingPasskey()).rejects.toThrow('broken');
    expect(auth.credentials).toHaveLength(0);
    expect(server.accounts.size).toBe(0);
  });

  it('signs in with immediate mediation when the device holds a passkey', async () => {
    const { server, auth, newDevice } = setup(true);
    const first = newDevice();
    await first.getStarted();
    await first.addWallet({ name: 'Main', mnemonic });
    const other = newDevice(server.browser().transport, storage());
    await other.getStarted();
    expect(auth.credentials).toHaveLength(1);
    expect(auth.gets.at(-1)?.mediation).toBe('immediate');
    expect(other.open().vault.accountId).toBe(first.open().vault.accountId);
  });

  it('makes no passkey when the user closes the immediate prompt of a passkey on the device', async () => {
    const { server, auth, newDevice } = setup(true);
    const first = newDevice();
    await first.createPasskey();
    const other = newDevice(server.browser().transport, storage());
    auth.cancelNext = true;
    await expect(other.getStarted()).rejects.toThrow(PasskeyCancelled);
    expect(auth.credentials).toHaveLength(1);
    expect(server.accounts.size).toBe(1);
  });

  it.each([true, false])('gives PasskeyUnavailable when the browser shows no prompt, immediate sign-in %s', async (immediate) => {
    const { server, auth, session } = setup(immediate);
    auth.refuseAll = true;
    const s = session();
    await expect(s.getStarted()).rejects.toThrow(PasskeyUnavailable);
    await expect(s.signInWithExistingPasskey()).rejects.toThrow(PasskeyUnavailable);
    await expect(s.signInFromOtherDevice()).rejects.toThrow(PasskeyUnavailable);
    await expect(s.createPasskey()).rejects.toThrow(PasskeyUnavailable);
    expect(auth.gets.map((g) => g.mediation)).toEqual(immediate ? ['immediate', undefined, undefined] : [undefined, undefined]);
    expect(server.accounts.size).toBe(0);
  });

  it('remembers the passkey of a session that reopens with the device key', async () => {
    const { auth, browser, session } = setup();
    const first = session();
    await first.createPasskey();
    await first.addWallet({ name: 'Main', mnemonic });
    const store = storage();
    const reopened = session(browser.transport, store);
    await reopened.start();
    expect(reopened.snapshot().status).toBe('open');
    expect(store.getItem('bitwindow.passkeyUsed')).toBe('1');
    expect(auth.credentials).toHaveLength(1);
  });

  it('makes a passkey when the browser refuses immediate mediation', async () => {
    const { server, auth, session } = setup(true);
    auth.immediateOff = true;
    const s = session();
    await s.getStarted();
    expect(auth.gets.map((g) => g.mediation)).toEqual(['immediate']);
    expect(auth.prompts).toBe(1);
    expect(auth.credentials).toHaveLength(1);
    expect(server.accounts.size).toBe(1);
  });

  it('makes a passkey when immediate mediation finds none', async () => {
    const { server, auth, session } = setup(true);
    const s = session();
    await s.getStarted();
    expect(auth.gets.map((g) => g.mediation)).toEqual(['immediate']);
    expect(auth.credentials).toHaveLength(1);
    expect(auth.prompts).toBe(1);
    expect(server.accounts.size).toBe(1);
    expect(s.snapshot().status).toBe('noWallet');
  });

  it('signs in from another device with no allowed credentials and the hybrid hint', async () => {
    const { server, auth, session, newDevice } = setup();
    const first = session();
    await first.createPasskey();
    await first.addWallet({ name: 'Main', mnemonic });
    const other = newDevice(server.browser().transport, storage());
    await other.signInFromOtherDevice();
    const request = auth.gets.at(-1)?.publicKey as PublicKeyCredentialRequestOptions & { hints?: string[] };
    expect(request.allowCredentials).toEqual([]);
    expect(request.hints).toEqual(['hybrid']);
    expect(other.open().vault.accountId).toBe(first.open().vault.accountId);
  });

  it('reopens an account with no wallet on the same device', async () => {
    const { session } = setup();
    const s = session();
    await s.createPasskey();
    const reopened = session();
    await reopened.start();
    expect(reopened.snapshot().status).toBe('noWallet');
    await reopened.signOut();
    expect(reopened.snapshot().status).toBe('signedOut');
  });

  it('stays open after it removes another passkey, and signs out after it removes its own', async () => {
    const { session } = setup();
    const s = session();
    await s.createPasskey();
    await s.addWallet({ name: 'Main', mnemonic });
    await s.vault().addPasskey('Phone');
    const [own, phone] = await s.vault().listPasskeys();
    await s.deletePasskey(phone.credentialId);
    expect(s.snapshot().status).toBe('open');
    await s.vault().addPasskey('Tablet');
    await s.deletePasskey(own.credentialId);
    expect(s.snapshot().status).toBe('signedOut');
  });
});

describe('account challenge', () => {
  function powSession(server: WebApiDouble, accountPow: (c: AccountChallenge) => Promise<bigint>) {
    return new PublicSession({
      accountPow,
      vault: {
        transport: server.browser().transport,
        passkeys: new FakeAuthenticator(),
        deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
        chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
      },
      read: publicReadClient(nodeReads('signet')),
      storage: storage(),
    });
  }

  it('sends the solved challenge with the new account, and solves it before the tap', async () => {
    const server = new WebApiDouble();
    server.challengeBits = 4;
    let solves = 0;
    const session = powSession(server, (c) => {
      solves++;
      return solveAccountChallenge(c);
    });
    session.prepareAccount();
    session.prepareAccount();
    await session.createPasskey();
    expect(solves).toBe(1);
    expect(session.snapshot().status).toBe('noWallet');
    expect(server.proofs).toHaveLength(1);
    expect(server.proofs[0]).toMatch(/^[\w-]+\.\d+$/);
  });

  it('shows a solve error, then solves again on the next tap', async () => {
    const server = new WebApiDouble();
    let fail = true;
    const session = powSession(server, async (c) => {
      if (fail) {
        fail = false;
        throw new Error('the account challenge search stopped');
      }
      return solveAccountChallenge(c);
    });
    session.prepareAccount();
    await expect(session.createPasskey()).rejects.toThrow('the account challenge search stopped');
    expect(server.proofs).toEqual([]);
    await session.createPasskey();
    expect(session.snapshot().status).toBe('noWallet');
  });

  it('refuses a new account with no solved challenge', async () => {
    const server = new WebApiDouble();
    server.challengeBits = 8;
    const session = powSession(server, async (c) => {
      let wrong = 0n;
      while (accountPowCounter(c, wrong, 1n) !== undefined) {
        wrong++;
      }
      return wrong;
    });
    const err = await session.createPasskey().catch((e: unknown) => ConnectError.from(e));
    expect(err).toMatchObject({ code: Code.PermissionDenied });
  });

  it('solves ahead only on a device with no passkey of this app', async () => {
    const server = new WebApiDouble();
    let solves = 0;
    const store = storage();
    store.setItem('bitwindow.passkeyUsed', '1');
    const session = new PublicSession({
      accountPow: async (c) => {
        solves++;
        return solveAccountChallenge(c);
      },
      vault: { transport: server.browser().transport, passkeys: new FakeAuthenticator() },
      read: publicReadClient(nodeReads('signet')),
      storage: store,
    });
    session.prepareAccount();
    expect(solves).toBe(0);
    session.prepareAccount(true);
    await vi.waitFor(() => expect(solves).toBe(1));
  });
});

describe('faucet', () => {
  it('claims faucet coins to the receive address of the open wallet', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createPasskey();
    await s.addWallet({ name: 'Main', mnemonic });
    const clients = nodeClients(s);
    expect(await clients.walletManager.getFaucet({})).toMatchObject({ available: true, amountBtc: 3 });
    const { address } = await clients.walletManager.getNewAddress({});
    const { txid } = await clients.walletManager.claimFaucet({ amountBtc: 3 });
    expect(txid).toBe('ab'.repeat(32));
    expect(server.faucetClaims).toEqual([address]);
  });
});

describe('PublicSession', () => {
  it('starts signed out, creates an account, reopens with the device key and signs in again', async () => {
    const { auth, server, session } = setup();
    const first = session();
    await first.start();
    expect(first.snapshot().status).toBe('signedOut');

    await first.createPasskey();
    await first.addWallet({ name: 'Main', mnemonic });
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
    expect(await other.signInWithExistingPasskey()).toBe('signedIn');
    expect(other.open().walletId).toBe(secondId);
    expect(auth.prompts).toBe(prompts + 1);
  });

  it('fails the start when the server node runs a chain that the wallet does not support', async () => {
    const server = new WebApiDouble();
    const session = new PublicSession({
      accountPow: solveAccountChallenge,
      vault: {
        transport: server.browser().transport,
        passkeys: new FakeAuthenticator(),
        deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
        chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
      },
      read: publicReadClient(nodeReads('testnet4')),
    });
    await session.createPasskey();
    await expect(session.addWallet({ name: 'Main', mnemonic })).rejects.toThrow(/testnet4/);
    expect(session.snapshot().status).toBe('noWallet');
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
    expect(await clients.walletManager.getNodeMode({})).toMatchObject({ mode: NodeMode.LIGHT, remoteEnforcerAvailable: true });
    await expect(clients.walletManager.lockWallet({})).rejects.toMatchObject({ code: Code.Unimplemented });
    await expect(clients.walletManager.unlockWallet({ password: 'x' })).rejects.toThrow(ConnectError);
  });
});

describe('browser node', () => {
  it('waits for the session start and keeps the message of a wallet error', async () => {
    const { session } = setup();
    const s = session();
    await s.createPasskey();
    await s.addWallet({ name: 'Main', mnemonic });
    const reopened = session();
    const clients = nodeClients(reopened);
    const status = clients.walletManager.getWalletStatus({});
    await reopened.start();
    expect((await status).state).toBe(WalletState.UNLOCKED);

    await reopened.signOut();
    await expect(clients.walletManager.getNewAddress({})).rejects.toThrow('[unknown] sign in to use the wallet');
  });

  it('answers the fee estimates of Core from the server estimates', async () => {
    const { session } = setup();
    const s = session();
    await s.start();
    const { bitcoin } = nodeClients(s);
    expect(await bitcoin.estimateSmartFee({ confTarget: 2n })).toMatchObject({ feeRate: 0.00002, blocks: 6n });
    expect(await bitcoin.estimateSmartFee({ confTarget: 1n })).toMatchObject({ feeRate: 0.00005, blocks: 1n });
    expect(await bitcoin.estimateSmartFee({ confTarget: 144n })).toMatchObject({ blocks: 6n });
  });

  it('decodes a block transaction by its txid from the raw transaction of the server', async () => {
    const { server, session } = setup();
    const s = session();
    await s.start();
    await s.createPasskey();
    const genesis =
      '01000000010000000000000000000000000000000000000000000000000000000000000000ffffffff4d04ffff001d0104455468652054696d65732030332f4a616e2f32303039204368616e63656c6c6f72206f6e206272696e6b206f66207365636f6e64206261696c6f757420666f722062616e6b73ffffffff0100f2052a01000000434104678afdb0fe5548271967f1a67130b7105cd6a828e03909a67962e0ea1f61deb649f6bc3f4cef38c4f35504e51ec112de5c384df7ba0b8d578a4c702b6bf11d5fac00000000';
    const txid = '4a5e1e4baab89f3a32518a88c31bc87f618f76673e2cc77ab2127b7afdeda33b';
    server.rawTransactions.set(toHex(fromHex(txid).reverse()), fromHex(genesis));
    const decoded = await nodeClients(s).walletManager.decodeTransaction({ input: txid, blockHash: 'b'.repeat(64) });
    expect(decoded).toMatchObject({ txid, totalOutputSats: 5_000_000_000n });
    expect(decoded.inputs).toHaveLength(1);
    expect(decoded.outputs).toHaveLength(1);
  });

  it('decodes each output with its address, its script type and its owner', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createPasskey();
    await s.addWallet({ name: 'Main', mnemonic });
    const { vault, walletId } = s.open();
    const [change] = l1Addresses(vault.wallet(walletId).viewBytes, true, 0, 1);
    const output = (sats: number, script: Uint8Array) => {
      const value = new Uint8Array(8);
      new DataView(value.buffer).setBigUint64(0, BigInt(sats), true);
      return [...value, script.length, ...script];
    };
    const raw = Uint8Array.from([
      ...[2, 0, 0, 0, 1],
      ...new Uint8Array(32).fill(1),
      ...[0, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, 3],
      ...output(1000, fromHex('0014751e76e8199196d454941c45d1b3a323f1433bd6')),
      ...output(0, fromHex('6a026869')),
      ...output(5000, change.scriptPubkey),
      ...[0, 0, 0, 0],
    ]);
    const txid = toHex((await sha256d(raw)).reverse());
    server.rawTransactions.set(toHex(fromHex(txid).reverse()), raw);
    const decoded = await nodeClients(s).walletManager.decodeTransaction({ input: txid });
    expect(decoded.outputs.map((o) => [o.address, o.scriptType, o.isMine, o.isChange])).toEqual([
      [otherL1, 'witness_v0_keyhash', false, false],
      ['', 'nulldata', false, false],
      [change.address, 'witness_v0_keyhash', true, true],
    ]);
  });

  it('creates a wallet from a seed in the mode that the node mode reports', async () => {
    const { session } = setup();
    const s = session();
    await s.start();
    await s.createPasskey();
    const { walletManager } = nodeClients(s);
    const { mode } = await walletManager.getNodeMode({});
    await createWalletFromSeed(walletManager, { mnemonic, passphrase: '' }, { mode, taken: [] });
    expect((await walletManager.listWallets({})).wallets.map((w) => w.name)).toEqual(['wallet1']);
  });

  it('keeps the gradient of a new wallet, and gives a wallet with none the gradient of its id', async () => {
    const { session } = setup();
    const s = session();
    await s.start();
    await s.createPasskey();
    const { walletManager } = nodeClients(s);
    const gradientJson = JSON.stringify({ colors: ['#ff0000', '#00ff00'], stops: [0, 1], center_x: 0, center_y: 0, radius: 1, seed: 7 });
    const kept = await walletManager.createElectrumWallet({ name: 'Kept', customMnemonic: mnemonic, gradientJson });
    const derived = await walletManager.generateWallet({ name: 'Derived', customMnemonic: mnemonic });
    const listed = await walletManager.listWallets({});
    expect(listed.wallets.filter((w) => w.isStarter).map((w) => w.id)).toEqual([listed.activeWalletId]);
    const byId = new Map(listed.wallets.map((w) => [w.id, w.gradientJson]));
    expect(byId.get(kept.walletId)).toBe(gradientJson);
    expect(byId.get(derived.walletId)).toBe(JSON.stringify(walletGradientFromId(derived.walletId)));
  });

  it('answers the wallet manager from the open wallet and sends with one passkey prompt', async () => {
    const { auth, server, session } = setup();
    const s = session();
    await s.start();
    const clients = nodeClients(s);
    await expect(clients.walletManager.generateWallet({ name: 'Main', customMnemonic: mnemonic })).rejects.toThrow(
      'sign in with a passkey first',
    );
    await s.createPasskey();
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
      clients.walletManager.sendTransaction({ walletId, destinations, feeRateSatPerVbyte: 1, fixedFeeSats: 1000n }),
    ).rejects.toMatchObject({ code: Code.Unimplemented });

    const prompts = auth.prompts;
    const { txid } = await clients.walletManager.sendTransaction({ walletId, destinations, feeRateSatPerVbyte: 1 });
    expect(txid).toMatch(/^[0-9a-f]{64}$/);
    expect(auth.prompts).toBe(prompts + 1);
    expect(server.broadcasts.at(-1)?.chain).toBe(Chain.L1);

    await clients.walletManager.sendTransaction({ walletId, destinations, feeRateSatPerVbyte: 1, opReturnHex: 'c0ffee' });
    expect(toHex(server.broadcasts.at(-1)?.raw ?? new Uint8Array())).toContain('6a03c0ffee');
  });

  it('reveals the seed of the open wallet after a passkey prompt and sends no request with it', async () => {
    const { auth, server, session } = setup();
    const s = session();
    await s.start();
    await s.createPasskey();
    const clients = nodeClients(s);
    const { walletId } = await clients.walletManager.generateWallet({ name: 'Main', customMnemonic: mnemonic });
    await s.switchWallet(walletId);
    const prompts = auth.prompts;
    const sent = server.requests.length;

    let revealed: string | undefined;
    for await (const message of clients.walletManager.watchWalletData({})) {
      revealed = message.wallets[0]?.masterMnemonic;
      break;
    }

    expect(revealed).toBe(mnemonic);
    expect(auth.prompts).toBe(prompts + 1);
    const secrets = [new TextEncoder().encode(mnemonic), ...auth.prfOutputs];
    expect(server.requests.slice(sent).filter((body) => secrets.some((secret) => containsBytes(body, secret)))).toEqual([]);
  });

  it('takes the fee from the amount of the recipient, also for the full balance', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createPasskey();
    await s.addWallet({ name: 'Main', mnemonic });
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
    await s.createPasskey();
    await s.addWallet({ name: 'Main', mnemonic });
    const { vault, walletId } = s.open();
    const [address] = l1Addresses(vault.wallet(walletId).viewBytes, false, 0, 1);
    server.usedAddresses.add(`${Chain.L1}:${toHex(address.scriptPubkey)}`);
    server.transactions = [
      create(WalletTransactionSchema, { chain: Chain.L1, txid: new Uint8Array(32).fill(4), height: 90, netSats: -30_141n, feeSats: 141n }),
    ];
    server.rawTransactions.set(toHex(new Uint8Array(32).fill(4)), fundingTx(address.scriptPubkey, 30_000n, 4));
    const [tx] = (await nodeClients(s).walletManager.listTransactions({ walletId })).transactions;
    expect(tx).toMatchObject({ category: 'send', amountSats: -30_000n });
    expect(tx.sidechainDeposit).toBeUndefined();
    expect(tx.fee).toBeCloseTo(-0.00000141);
  });

  it('refreshes the Thunder reads and the Truthcoin buy quotes at each wallet change', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createPasskey();
    await s.addWallet({ name: 'Main', mnemonic });
    await s.switchWallet(s.open().walletId);
    await vi.waitFor(() => expect(server.watchOpens.length).toBeGreaterThan(0));
    const queryClient = new QueryClient();
    const thunder = [...keys.chain('thunder'), 'walletBalance', 'thunder'];
    const quote = [...keys.chain('truthcoin'), 'buyQuote', 'm1', 1, 1000];
    queryClient.setQueryData(thunder, 0n);
    queryClient.setQueryData(quote, {});
    const stop = refreshOnSession(s, queryClient);
    server.push(create(WatchEventSchema, { event: { case: 'state', value: server.state(server.watchOpens.at(-1) ?? []) } }));
    await vi.waitFor(() => expect(queryClient.getQueryState(thunder)?.isInvalidated).toBe(true));
    expect(queryClient.getQueryState(quote)?.isInvalidated).toBe(true);
    stop();
    s.open().wallet.close();
  });

  it('lists the deposits of the wallet from their raw transactions', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createPasskey();
    await s.addWallet({ name: 'Main', mnemonic });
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
    const listed = (await clients.walletManager.listTransactions({ walletId })).transactions;
    expect(listed.find((t) => t.txid === txid)?.sidechainDeposit).toMatchObject({ slot: 9, destination: '2oc4iJyBmMLn9max1ceg3Qdjdm1g' });
    expect(await clients.walletManager.getSidechainDepositTotals({ walletId, sinceUnix: 0n })).toMatchObject({
      totalSats: 40_000n,
      recentSats: 40_000n,
    });
  });

  it('sends a payment and a deposit in one transaction', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createPasskey();
    await s.addWallet({ name: 'Main', mnemonic });
    await fund(server, s, 0, 100_000n);
    await s.switchWallet(s.open().walletId);
    const { walletId } = s.open();
    await setCtip(server);
    const clients = nodeClients(s);
    const request = {
      walletId,
      destinations: { [otherL1]: 30_000n },
      deposits: [{ slot: 9, destination: 's9_2oc4iJyBmMLn9max1ceg3Qdjdm1g_322ddf', amountSats: 40_000n }],
      feeRateSatPerVbyte: 1,
    };
    const preview = await clients.walletManager.previewSend(request);
    expect(preview.outputs.map((o) => [o.address, o.amountSats, o.isChange])).toEqual([
      ['', 40_000n, false],
      ['', 0n, false],
      [otherL1, 30_000n, false],
      [expect.any(String), 100_000n - 70_000n - preview.feeSats, true],
    ]);
    await expect(
      clients.walletManager.sendTransaction({ ...request, deposits: [...request.deposits, { ...request.deposits[0], slot: 2 }] }),
    ).rejects.toMatchObject({ code: Code.InvalidArgument });

    const { txid } = await clients.walletManager.sendTransaction(request);
    const raw = toHex(server.broadcasts.at(-1)?.raw ?? new Uint8Array());
    expect(raw).toContain(`409c000000000000${'04b4010951'}00000000000000001e6a1c${toHex(new TextEncoder().encode('2oc4iJyBmMLn9max1ceg3Qdjdm1g'))}`);
    server.rawTransactions.set(toHex(fromHex(txid).reverse()), server.broadcasts[0].raw);
    server.transactions = [
      create(WalletTransactionSchema, { chain: Chain.L1, txid: fromHex(txid).reverse(), height: 95, netSats: -70_000n - preview.feeSats, feeSats: preview.feeSats }),
    ];
    const listed = (await clients.walletManager.listTransactions({ walletId })).transactions;
    expect(listed.find((t) => t.txid === txid)?.sidechainDeposit).toMatchObject({ slot: 9, amountSats: 40_000n });
  });

  it('gives InsufficientFunds when the coins do not pay the send', async () => {
    const { server, session } = setup();
    const s = session();
    await s.createPasskey();
    await s.addWallet({ name: 'Main', mnemonic });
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

  it('lists only the sidechains of the build', () => {
    const sync = create(GetSyncStatusResponseSchema, { mainchain: { blocks: 10 } });
    const titles = new Map([
      [2, 'BitNames'],
      [9, 'Thunder'],
      [13, 'Truthcoin'],
    ]);
    const names = (chains: ReadonlySet<WebSidechain>) => serverBinaries(sync, titles, new Map(), chains).map((b) => b.name);
    expect(names(new Set(['thunder']))).toEqual(['bitcoind', 'enforcer', 'thunder']);
    expect(names(new Set(['thunder', 'truthcoin', 'coinshift', 'bitnames']))).toEqual(['bitcoind', 'enforcer', 'bitnames', 'thunder', 'truthcoin']);
  });
});

describe('watchedBranches', () => {
  it('watches L1 and only the sidechains of the build', () => {
    expect(watchedBranches(new Set(['thunder']))).toEqual(['receive', 'change', 'thunder']);
    expect(watchedBranches(new Set())).toEqual(['receive', 'change']);
    expect(watchedBranches(new Set(['thunder', 'truthcoin', 'coinshift', 'bitnames']))).toEqual([
      'receive',
      'change',
      'thunder',
      'truthcoin',
      'coinshift',
      'bitnames',
    ]);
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
