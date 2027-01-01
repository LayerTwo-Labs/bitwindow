// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create, toBinary } from '@bufbuild/protobuf';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it } from 'vitest';
import { ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { Chain, UtxoSchema } from '@/gen/web/v1/chain_pb';
import { WalletSeedSchema } from '@/gen/web/v1/wallet_data_pb';
import { paymentAccount } from '@/lib/connect/accounts';
import { toHex } from '@/lib/wallet/bytes';
import { indexedDbChatKeys, indexedDbDeviceKeys } from '@/lib/wallet/crypto';
import { walletNetwork } from '@/lib/wallet/public-session';
import {
  connectL1Addresses,
  connectSiteAccount,
  connectThunderAddresses,
  loadWalletCore,
  walletViewFromSeed,
} from '@/lib/wallet-core';
import { FakeAuthenticator, newAccount, WebApiDouble } from './web-api-double';

const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const walletSeed = toBinary(WalletSeedSchema, create(WalletSeedSchema, { mnemonic }));
const network = walletNetwork('main');
const recipient = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';
let view: Uint8Array;

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
  view = walletViewFromSeed(mnemonic, '', network);
});

function mainnet(sidechains: { title: string; slot: number }[]): WebApiDouble {
  const server = new WebApiDouble();
  server.sidechains = sidechains.map((s) => create(ListSidechainsResponse_SidechainSchema, s));
  return server;
}

const sha256 = async (bytes: Uint8Array<ArrayBuffer>) => new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));

/** A transaction with one input and one output. */
function fundingTx(script: Uint8Array, sats: bigint): Uint8Array<ArrayBuffer> {
  const value = new Uint8Array(8);
  new DataView(value.buffer).setBigUint64(0, sats, true);
  return new Uint8Array([2, 0, 0, 0, 1, ...new Uint8Array(32).fill(1), 0, 0, 0, 0, 0, 255, 255, 255, 255, 1, ...value, script.length, ...script, 0, 0, 0, 0]);
}

async function fundL1(server: WebApiDouble, value: Uint8Array, valueSats: bigint) {
  const raw = fundingTx(value, valueSats);
  const txid = await sha256(await sha256(raw));
  server.rawTransactions.set(toHex(txid), raw);
  server.utxos.push(create(UtxoSchema, { address: { chain: Chain.L1, value }, txid, vout: 0, valueSats, height: 90 }));
}

function l1Payment(account: number, index: number) {
  const origin = paymentAccount(account);
  return connectL1Addresses(view, origin, connectSiteAccount(view, walletSeed, origin), index, 1)[0];
}

async function importSeed(server: WebApiDouble) {
  const vault = await newAccount(
    {
      transport: server.browser().transport,
      passkeys: new FakeAuthenticator(),
      deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
      chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
    },
    'Laptop',
  );
  const { id, view: saved } = await vault.createWallet({ name: 'Main', network, mnemonic, imported: true });
  return { sites: saved.recoveredSites, wallet: await vault.openWallet(id) };
}

describe('mainnet seed import', () => {
  it('recovers and spends L1 payments while Thunder is not active', { timeout: 180_000 }, async () => {
    const server = mainnet([
      { title: 'BitAssets', slot: 4 },
      { title: 'Brand New Chain', slot: 42 },
    ]);
    const payment = l1Payment(3, 2);
    const other = l1Payment(1, 0);
    await fundL1(server, payment.scriptPubkey, 30_000n);
    await fundL1(server, other.scriptPubkey, 20_000n);

    const { sites, wallet } = await importSeed(server);
    try {
      expect(sites.map((s) => [s.origin, s.l1Count, s.sidechainSlot, s.sidechainAddresses])).toEqual([
        [paymentAccount(1), 1, undefined, []],
        [paymentAccount(3), 3, undefined, []],
      ]);
      expect(payment.address).toMatch(/^bc1/);
      expect((await wallet.balance('l1')).confirmedSats).toBe(50_000n);
      expect(wallet.connect.owns('l1', payment.address)).toBe(true);

      await wallet.send('l1', recipient, 45_000n, 1);
      expect(server.broadcasts.map((b) => b.chain)).toEqual([Chain.L1]);
      const raw = toHex(server.broadcasts[0].raw);
      for (const { txid } of server.utxos) {
        expect(raw).toContain(toHex(txid));
      }
    } finally {
      wallet.close();
    }
  });

  it('recovers Thunder payments from the slot that the server lists', { timeout: 180_000 }, async () => {
    const slot = 42;
    const server = mainnet([
      { title: 'BitAssets', slot: 9 },
      { title: 'Thunder', slot },
    ]);
    const [address] = connectThunderAddresses(walletSeed, paymentAccount(7), 1, 1, slot);
    const txid = new Uint8Array(32).fill(7);
    server.utxos.push(
      create(UtxoSchema, {
        address: { chain: Chain.THUNDER, value: address },
        txid,
        vout: 0,
        valueSats: 7_000n,
        height: 90,
        thunderOutpoint: { kind: { case: 'regular', value: { txid, vout: 0 } } },
      }),
    );

    const { sites, wallet } = await importSeed(server);
    try {
      expect(sites.map((s) => [s.origin, s.sidechainSlot, s.sidechainCount])).toEqual([[paymentAccount(7), slot, 2]]);
      expect((await wallet.balance('thunder')).confirmedSats).toBe(7_000n);
    } finally {
      wallet.close();
    }
  });
});
