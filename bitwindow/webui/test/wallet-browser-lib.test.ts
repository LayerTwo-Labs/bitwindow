// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create, toBinary } from '@bufbuild/protobuf';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it } from 'vitest';
import { ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { SidechainDepositSchema } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Chain, UtxoSchema, WalletTransactionSchema } from '@/gen/web/v1/chain_pb';
import { WalletSeedSchema } from '@/gen/web/v1/wallet_data_pb';
import { WatchEventSchema } from '@/gen/web/v1/watch_pb';
import { chainEntries } from '@/lib/chain-home';
import {
  InsufficientFunds,
  indexedDbChatKeys,
  indexedDbDeviceKeys,
  signIn,
  type VaultDeps,
} from '@/lib/wallet';
import { thunderAddressText } from '@/lib/wallet/browser-wallet';
import { fromHex, toBase64Url, toHex } from '@/lib/wallet/bytes';
import { aad, deriveKek, open } from '@/lib/wallet/crypto';
import { l1Addresses, loadWalletCore } from '@/lib/wallet-core';
import { accountWithWallet, containsBytes, FakeAuthenticator, WebApiDouble } from './web-api-double';

const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const otherL1 = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

/** Signet transaction with one input and one output of `sats` to `script`. */
function fundingTx(script: Uint8Array, sats: bigint): Uint8Array<ArrayBuffer> {
  const value = new Uint8Array(8);
  new DataView(value.buffer).setBigUint64(0, sats, true);
  return Uint8Array.from([
    ...[2, 0, 0, 0],
    1,
    ...new Uint8Array(32).fill(7),
    ...[0, 0, 0, 0],
    0,
    ...[0xff, 0xff, 0xff, 0xff],
    1,
    ...value,
    script.length,
    ...script,
    ...[0, 0, 0, 0],
  ]);
}

async function sha256d(raw: Uint8Array<ArrayBuffer>): Promise<Uint8Array<ArrayBuffer>> {
  const first = await crypto.subtle.digest('SHA-256', raw);
  return new Uint8Array(await crypto.subtle.digest('SHA-256', first));
}

async function setup() {
  const server = new WebApiDouble();
  const auth = new FakeAuthenticator();
  const deps: VaultDeps = {
    transport: server.browser().transport,
    passkeys: auth,
    deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
    chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
  };
  const vault = await accountWithWallet(deps, 'Laptop', { name: 'Main', network: 'signet', mnemonic });
  const view = vault.wallets()[0];
  return { server, auth, deps, vault, view };
}

async function fundL1(server: WebApiDouble, viewBytes: Uint8Array, index: number, sats: bigint) {
  const [address] = l1Addresses(viewBytes, false, index, 1);
  const prev = fundingTx(address.scriptPubkey, sats);
  const txid = await sha256d(prev);
  server.rawTransactions.set(toHex(txid), prev);
  server.utxos.push(
    create(UtxoSchema, {
      address: { chain: Chain.L1, value: address.scriptPubkey },
      txid,
      vout: 0,
      valueSats: sats,
      height: 90,
    }),
  );
  return address;
}

/** Makes a transaction with `script` at output 0 the CTIP of slot 9. */
async function setCtip(server: WebApiDouble, script: number[]) {
  const raw = fundingTx(Uint8Array.from(script), 500_000n);
  const txid = await sha256d(raw);
  server.rawTransactions.set(toHex(txid), raw);
  server.sidechains = [
    create(ListSidechainsResponse_SidechainSchema, {
      slot: 9,
      chaintipTxid: toHex(txid.slice().reverse()),
      chaintipVout: 0,
    }),
  ];
}

const nop5Treasury = [0xb4, 0x01, 9, 0x51];
const nop8Treasury = [0xb7, 0x01, 9, 0x51];
const thunderDeposit = 's9_2oc4iJyBmMLn9max1ceg3Qdjdm1g_322ddf';

function fundThunder(server: WebApiDouble, address: Uint8Array, sats: bigint, txidByte: number) {
  server.utxos.push(
    create(UtxoSchema, {
      address: { chain: Chain.THUNDER, value: address },
      txid: new Uint8Array(32).fill(txidByte),
      vout: 0,
      valueSats: sats,
      height: 50,
      thunderOutpoint: { kind: { case: 'regular', value: { txid: new Uint8Array(32).fill(txidByte), vout: 0 } } },
    }),
  );
}

const until = async (check: () => boolean) => {
  for (let i = 0; i < 200 && !check(); i++) {
    await new Promise((r) => setTimeout(r, 5));
  }
  expect(check()).toBe(true);
};

describe('browser wallet', () => {
  it('scans the gap, reads balances and gives the first unused address', async () => {
    const { server, vault, view } = await setup();
    await fundL1(server, view.viewBytes, 0, 100_000n);
    await fundL1(server, view.viewBytes, 15, 5_000n);
    const wallet = await vault.openWallet(view.id);
    try {
      expect(await wallet.balance('l1')).toEqual({ confirmedSats: 105_000n, pendingSats: 0n, maturingSats: 0n });
      expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 0n, pendingSats: 0n, maturingSats: 0n });
      expect(await wallet.receiveAddress('l1')).toBe(l1Addresses(view.viewBytes, false, 1, 1)[0].address);
      expect(await wallet.receiveAddress('thunder')).toBe(thunderAddressText(view.view.thunderAddresses[0]));
      await until(() => server.watchOpens.length === 1);
      const watched = server.watchOpens[0];
      expect(watched.filter((a) => a.chain === Chain.L1)).toHaveLength(36 + 20);
      expect(watched.filter((a) => a.chain === Chain.THUNDER)).toHaveLength(20);
    } finally {
      wallet.close();
    }
  });

  it('reopens the Watch stream with more addresses when a new one gets used', async () => {
    const { server, vault, view } = await setup();
    const wallet = await vault.openWallet(view.id);
    try {
      const changes: number[] = [];
      wallet.subscribe(() => changes.push(1));
      await until(() => server.watchOpens.length === 1);
      const address = view.view.thunderAddresses[15];
      fundThunder(server, address, 7_000n, 3);
      const watched = server.watchOpens[0];
      server.push(
        create(WatchEventSchema, {
          event: {
            case: 'tx',
            value: { transaction: { chain: Chain.THUNDER }, chainState: server.state(watched).chains[1] },
          },
        }),
      );
      await until(() => server.watchOpens.length === 2);
      expect(server.watchOpens[1].filter((a) => a.chain === Chain.THUNDER)).toHaveLength(36);
      await until(() => changes.length > 0);
      expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 7_000n, pendingSats: 0n, maturingSats: 0n });
    } finally {
      wallet.close();
    }
  });

  it('shows a payment to a new address before it reopens the Watch stream', async () => {
    const { server, vault, view } = await setup();
    const wallet = await vault.openWallet(view.id);
    try {
      const seen: { opens: number; pending: Promise<{ pendingSats: bigint }> }[] = [];
      await until(() => server.watchOpens.length === 1);
      await new Promise((resolve) => setTimeout(resolve, 20));
      wallet.subscribe(() => seen.push({ opens: server.watchOpens.length, pending: wallet.balance('l1') }));
      const watched = server.watchOpens[0];
      server.utxos.push(
        create(UtxoSchema, {
          address: { chain: Chain.L1, value: l1Addresses(view.viewBytes, false, 0, 1)[0].scriptPubkey },
          txid: new Uint8Array(32).fill(7),
          vout: 0,
          valueSats: 5_000n,
        }),
      );
      server.push(
        create(WatchEventSchema, {
          event: { case: 'tx', value: { transaction: { chain: Chain.L1 }, chainState: server.state(watched).chains[0] } },
        }),
      );
      await until(() => server.watchOpens.length === 2);
      expect(seen[0].opens).toBe(1);
      expect((await seen[0].pending).pendingSats).toBe(5_000n);
    } finally {
      wallet.close();
    }
  });

  it('sends on L1 and Thunder, deposits and withdraws, with one prompt each', async () => {
    const { server, auth, vault, view } = await setup();
    await fundL1(server, view.viewBytes, 0, 100_000n);
    await fundL1(server, view.viewBytes, 1, 100_000n);
    fundThunder(server, view.view.thunderAddresses[0], 50_000n, 1);
    fundThunder(server, view.view.thunderAddresses[1], 30_000n, 2);
    const wallet = await vault.openWallet(view.id);
    try {
      const preview = await wallet.previewSend('l1', otherL1, 25_000n, 1);
      expect(preview.totalSats).toBe(25_000n + preview.feeSats);

      let prompts = auth.prompts;
      const txid = await wallet.send('l1', otherL1, 25_000n);
      expect(auth.prompts).toBe(prompts + 1);
      expect(txid).toMatch(/^[0-9a-f]{64}$/);
      expect(server.broadcasts.at(-1)?.chain).toBe(Chain.L1);

      await setCtip(server, nop5Treasury);
      const deposit = await wallet.previewDeposit(9, thunderDeposit, 40_000n, 1);
      expect(deposit.totalSats).toBe(40_000n + deposit.feeSats);
      await wallet.depositToSidechain(9, thunderDeposit, 40_000n, 1);
      expect(server.broadcasts).toHaveLength(2);
      await expect(wallet.send('l1', otherL1, 25_000n, 1)).rejects.toThrow();

      const thunderTo = thunderAddressText(new Uint8Array(20).fill(9));
      expect(await wallet.previewSend('thunder', thunderTo, 10_000n)).toEqual({
        feeSats: 1000n,
        totalSats: 11_000n,
        changeSats: 39_000n,
      });
      prompts = auth.prompts;
      await wallet.send('thunder', thunderTo, 10_000n);
      expect(auth.prompts).toBe(prompts + 1);
      const sent = JSON.parse(new TextDecoder().decode(server.broadcasts.at(-1)?.raw));
      expect(sent.transaction.outputs).toHaveLength(2);

      await wallet.withdrawFromSidechain('thunder', otherL1, 20_000n, 1000n, 1000n);
      expect(server.broadcasts.at(-1)?.chain).toBe(Chain.THUNDER);
      await expect(wallet.send('thunder', thunderTo, 1_000n)).rejects.toThrow(InsufficientFunds);

      const signature = await wallet.signMessage('l1', l1Addresses(view.viewBytes, false, 0, 1)[0].address, 'hi');
      expect(signature.length).toBeGreaterThan(80);
    } finally {
      wallet.close();
    }
  });

  it('holds an immature deposit as maturing and refuses to send it before a broadcast', async () => {
    const { server, vault, view } = await setup();
    const l1Txid = new Uint8Array(32).fill(6);
    server.utxos.push(
      create(UtxoSchema, {
        address: { chain: Chain.THUNDER, value: view.view.thunderAddresses[0] },
        txid: new Uint8Array(32).fill(5),
        vout: 0,
        valueSats: 50_000_000n,
        height: 40,
        spendableL1Height: 5392,
        thunderOutpoint: { kind: { case: 'deposit', value: { txid: l1Txid, vout: 1 } } },
      }),
    );
    server.tips.set(Chain.L1, 5391);
    const wallet = await vault.openWallet(view.id);
    try {
      expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 0n, pendingSats: 0n, maturingSats: 50_000_000n });
      expect(wallet.depositOutputs('thunder')).toEqual([
        { txid: toHex(l1Txid.slice().reverse()), valueSats: 50_000_000n, spendableL1Height: 5392 },
      ]);
      expect((await wallet.coins('thunder')).map((c) => c.spendable)).toEqual([false]);
      const thunderTo = thunderAddressText(new Uint8Array(20).fill(9));
      await expect(wallet.send('thunder', thunderTo, 10_000n)).rejects.toThrow(InsufficientFunds);
      expect(server.broadcasts).toHaveLength(0);
    } finally {
      wallet.close();
    }
  });

  it('applies a signed send at once, and a stale read does not bring back its coins', async () => {
    const { server, vault, view } = await setup();
    await fundL1(server, view.viewBytes, 0, 100_000n);
    const wallet = await vault.openWallet(view.id);
    try {
      await until(() => server.watchOpens.length === 1);
      let changes = 0;
      wallet.subscribe(() => changes++);
      const fee = (await wallet.previewSend('l1', otherL1, 25_000n, 1)).feeSats;
      const txid = await wallet.send('l1', otherL1, 25_000n, 1);
      const left = { confirmedSats: 75_000n - fee, pendingSats: 0n, maturingSats: 0n };
      expect(changes).toBe(1);
      expect(await wallet.balance('l1')).toEqual(left);
      expect(wallet.utxos('l1').map((u) => [u.valueSats, u.spent, u.blockHeight])).toEqual([
        [100_000n, true, 90],
        [75_000n - fee, false, undefined],
      ]);
      expect((await wallet.transactions('l1'))[0]).toMatchObject({ txid, amountSats: -(25_000n + fee), confirmed: false });

      const watched = server.watchOpens[0];
      server.push(create(WatchEventSchema, { event: { case: 'state', value: server.state(watched) } }));
      await until(() => changes === 2);
      expect(await wallet.balance('l1')).toEqual(left);
      await expect(wallet.send('l1', otherL1, 90_000n, 1)).rejects.toThrow();

      const txidBytes = Uint8Array.from(Buffer.from(txid, 'hex')).reverse();
      const [funded] = server.utxos;
      funded.spentTxid = txidBytes;
      const change = wallet.utxos('l1')[1];
      server.utxos.push(
        create(UtxoSchema, {
          address: { chain: Chain.L1, value: l1Addresses(view.viewBytes, true, 0, 1)[0].scriptPubkey },
          txid: txidBytes,
          vout: change.vout,
          valueSats: change.valueSats,
        }),
      );
      server.push(create(WatchEventSchema, { event: { case: 'state', value: server.state(watched) } }));
      // The change address is new, so the wallet notifies, reopens the stream, and notifies again.
      await until(() => changes === 4);
      expect(await wallet.balance('l1')).toEqual(left);
      expect(wallet.utxos('l1')).toHaveLength(2);
    } finally {
      wallet.close();
    }
  });

  it('keeps a payment to the wallet itself in the balance at once', async () => {
    const { server, vault, view } = await setup();
    await fundL1(server, view.viewBytes, 0, 100_000n);
    const wallet = await vault.openWallet(view.id);
    try {
      await until(() => server.watchOpens.length === 1);
      const own = l1Addresses(view.viewBytes, false, 1, 1)[0].address;
      const fee = (await wallet.previewSend('l1', own, 25_000n, 1)).feeSats;
      const txid = await wallet.send('l1', own, 25_000n, 1);
      expect(await wallet.balance('l1')).toEqual({ confirmedSats: 100_000n - fee, pendingSats: 0n, maturingSats: 0n });
      expect((await wallet.transactions('l1'))[0]).toMatchObject({ txid, amountSats: -fee });
    } finally {
      wallet.close();
    }
  });

  it('gives the coins back when the server drops the send', async () => {
    const { server, vault, view } = await setup();
    await fundL1(server, view.viewBytes, 0, 100_000n);
    const wallet = await vault.openWallet(view.id);
    try {
      await until(() => server.watchOpens.length === 1);
      let changes = 0;
      wallet.subscribe(() => changes++);
      const txid = await wallet.send('l1', otherL1, 25_000n, 1);
      server.push(
        create(WatchEventSchema, {
          event: {
            case: 'tx',
            value: {
              removed: true,
              transaction: { chain: Chain.L1, txid: Uint8Array.from(Buffer.from(txid, 'hex')).reverse() },
              chainState: server.state(server.watchOpens[0]).chains[0],
            },
          },
        }),
      );
      await until(() => changes === 2);
      expect(await wallet.balance('l1')).toEqual({ confirmedSats: 100_000n, pendingSats: 0n, maturingSats: 0n });
    } finally {
      wallet.close();
    }
  });

  it('lists a deposit and a Thunder send at once', async () => {
    const { server, vault, view } = await setup();
    await fundL1(server, view.viewBytes, 0, 100_000n);
    fundThunder(server, view.view.thunderAddresses[0], 50_000n, 1);
    fundThunder(server, view.view.thunderAddresses[1], 30_000n, 2);
    await setCtip(server, nop5Treasury);
    const wallet = await vault.openWallet(view.id);
    try {
      const txid = await wallet.depositToSidechain(9, thunderDeposit, 40_000n, 1);
      expect(await wallet.deposits()).toMatchObject([{ txid, blockHeight: undefined }]);
      expect((await wallet.balance('l1')).confirmedSats).toBeLessThan(60_000n);

      await wallet.send('thunder', thunderAddressText(new Uint8Array(20).fill(9)), 10_000n);
      expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 69_000n, pendingSats: 0n, maturingSats: 0n });
      expect((await wallet.transactions('thunder'))[0]).toMatchObject({ amountSats: -11_000n, feeSats: 1000n });
      await wallet.withdrawFromSidechain('thunder', otherL1, 20_000n, 1000n, 1000n);
      expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 47_000n, pendingSats: 0n, maturingSats: 0n });
    } finally {
      wallet.close();
    }
  });

  it('follows a deposit from the mempool to an L1 block to the Thunder credit through Watch', async () => {
    const { server, vault, view } = await setup();
    await fundL1(server, view.viewBytes, 0, 210_000_000n);
    await setCtip(server, nop5Treasury);
    const wallet = await vault.openWallet(view.id);
    try {
      await until(() => server.watchOpens.length === 1);
      let changes = 0;
      wallet.subscribe(() => changes++);
      const txid = await wallet.depositToSidechain(9, thunderDeposit, 100_000_000n, 1);
      const internal = fromHex(txid).reverse();
      const [funded] = server.utxos;
      const change = wallet.utxos('l1')[1];
      const fee = 210_000_000n - 100_000_000n - change.valueSats;
      const rows = async () =>
        chainEntries({
          txs: (await wallet.transactions('thunder')).map((t) => ({
            txid: t.txid,
            valueSats: t.amountSats,
            feeSats: t.feeSats ?? 0n,
            blockHeight: t.blockHeight ?? 0,
            blockTime: 0n,
            confirmed: t.confirmed,
            confirmations: t.confirmed ? 1 : 0,
          })),
          lookups: (await wallet.transactions('thunder')).map(() => null),
          deposits: (await wallet.deposits()).map((d) =>
            create(SidechainDepositSchema, {
              txid: d.txid,
              slot: d.slot,
              amountSats: d.amountSats,
              confirmations: d.blockHeight === undefined ? 0 : 5343 - d.blockHeight,
            }),
          ),
          bundleTxids: new Set(),
          blockTimes: new Map(),
          hasHistory: true,
          ownAddresses: null,
        });
      const watched = () => server.watchOpens.at(-1) ?? [];
      const push = (chain: Chain) =>
        server.push(
          create(WatchEventSchema, {
            event: {
              case: 'tx',
              value: {
                transaction: { chain, txid: internal },
                chainState: server.state(watched()).chains[chain === Chain.L1 ? 0 : 1],
              },
            },
          }),
        );

      expect(await wallet.deposits()).toMatchObject([{ txid, slot: 9, amountSats: 100_000_000n, blockHeight: undefined }]);
      expect((await rows())[0]).toMatchObject({ arriving: { slot: 9, name: 'Thunder' }, confirmations: 0 });

      funded.spentTxid = internal;
      server.utxos.push(
        create(UtxoSchema, {
          address: { chain: Chain.L1, value: l1Addresses(view.viewBytes, true, 0, 1)[0].scriptPubkey },
          txid: internal,
          vout: change.vout,
          valueSats: change.valueSats,
        }),
      );
      server.rawTransactions.set(toHex(internal), server.broadcasts[0].raw);
      server.transactions = [
        create(WalletTransactionSchema, { chain: Chain.L1, txid: internal, netSats: -(100_000_000n + fee), feeSats: fee }),
      ];
      push(Chain.L1);
      // The change address is new, so the wallet notifies, reopens the stream, and notifies again.
      await until(() => changes === 3);
      expect((await rows())[0]).toMatchObject({ arriving: { slot: 9 }, confirmations: 0 });

      server.utxos = server.utxos.filter((u) => u !== funded);
      for (const u of server.utxos) {
        u.height = 5342;
      }
      server.transactions[0].height = 5342;
      push(Chain.L1);
      await until(() => changes === 4);
      expect(await wallet.deposits()).toMatchObject([{ txid, blockHeight: 5342 }]);
      const confirmed = await rows();
      expect(confirmed).toHaveLength(1);
      expect(confirmed[0]).toMatchObject({ arriving: { slot: 9 }, confirmations: 1 });
      expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 0n, pendingSats: 0n, maturingSats: 0n });

      server.utxos.push(
        create(UtxoSchema, {
          address: { chain: Chain.THUNDER, value: view.view.thunderAddresses[0] },
          txid: internal,
          vout: 0,
          valueSats: 100_000_000n,
          height: 51,
          thunderOutpoint: { kind: { case: 'deposit', value: { txid: internal, vout: 0 } } },
        }),
      );
      server.transactions.push(
        create(WalletTransactionSchema, { chain: Chain.THUNDER, txid: internal, height: 51, netSats: 100_000_000n }),
      );
      push(Chain.THUNDER);
      await until(() => changes === 6);
      expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 100_000_000n, pendingSats: 0n, maturingSats: 0n });
      const credited = await rows();
      expect(credited).toHaveLength(1);
      expect(credited[0]).toMatchObject({ kind: 'deposit', arriving: null, confirmed: true, txid: toHex(internal) });
    } finally {
      wallet.close();
    }
  });

  it('copies the OP_DRIVECHAIN opcode of the CTIP into a deposit', async () => {
    for (const treasury of [nop5Treasury, nop8Treasury]) {
      const { server, vault, view } = await setup();
      await fundL1(server, view.viewBytes, 0, 100_000n);
      await setCtip(server, treasury);
      const wallet = await vault.openWallet(view.id);
      try {
        await wallet.depositToSidechain(9, thunderDeposit, 40_000n, 1);
        const raw = server.broadcasts.at(-1)?.raw ?? new Uint8Array();
        expect(containsBytes(raw, Uint8Array.from([4, ...treasury]))).toBe(true);
      } finally {
        wallet.close();
      }
    }
  });

  it('refuses a deposit with no CTIP or a CTIP that is not a treasury output', async () => {
    const { server, vault, view } = await setup();
    await fundL1(server, view.viewBytes, 0, 100_000n);
    const wallet = await vault.openWallet(view.id);
    try {
      await expect(wallet.previewDeposit(9, thunderDeposit, 40_000n, 1)).rejects.toThrow('slot 9 has no active sidechain');
      server.sidechains = [create(ListSidechainsResponse_SidechainSchema, { slot: 9 })];
      await expect(wallet.depositToSidechain(9, thunderDeposit, 40_000n, 1)).rejects.toThrow('no treasury output yet');
      await setCtip(server, [0xb5, 0x01, 9, 0x51]);
      await expect(wallet.depositToSidechain(9, thunderDeposit, 40_000n, 1)).rejects.toThrow(
        'CTIP output is not a treasury script',
      );
      await setCtip(server, [0xb4, 0x01, 8, 0x51]);
      await expect(wallet.depositToSidechain(9, thunderDeposit, 40_000n, 1)).rejects.toThrow(
        'CTIP is for slot 8, the deposit is for slot 9',
      );
      expect(server.broadcasts).toHaveLength(0);
    } finally {
      wallet.close();
    }
  });

  it('spends a returned Thunder withdrawal with its withdrawal content', async () => {
    const { server, vault, view } = await setup();
    const address = view.view.thunderAddresses[0];
    const m6id = new Uint8Array(32).fill(5);
    server.utxos.push(
      create(UtxoSchema, {
        address: { chain: Chain.THUNDER, value: address },
        txid: m6id,
        vout: 0,
        valueSats: 6_000n,
        height: 50,
        thunderOutpoint: { kind: { case: 'unsuccessfulWithdrawal', value: { m6id, height: 7, vout: 0 } } },
        withdrawal: { mainchainAddress: otherL1, mainchainFeeSats: 1_000n },
      }),
    );
    const wallet = await vault.openWallet(view.id);
    try {
      await wallet.send('thunder', thunderAddressText(new Uint8Array(20).fill(9)), 5_000n);
      const sent = JSON.parse(new TextDecoder().decode(server.broadcasts.at(-1)?.raw));
      expect(sent.transaction.outputs).toHaveLength(1);
      // thunder_types::hash of the PointedOutput with Withdrawal content.
      expect(toHex(Uint8Array.from(sent.transaction.inputs[0][1]))).toBe(
        'c732fca1ff2a4dc3a1d045d5d51f65a420ee61d78da6fb4bc454867ccf1d62c8',
      );
    } finally {
      wallet.close();
    }
  });

  it('sends no seed, mnemonic, PRF output or raw key to the server', async () => {
    const { server, auth, deps, vault, view } = await setup();
    await fundL1(server, view.viewBytes, 0, 100_000n);
    fundThunder(server, view.view.thunderAddresses[0], 50_000n, 1);
    const made = await vault.createWallet({ name: 'New', network: 'signet' });
    const words = (await vault.revealSeed(made.id)).mnemonic;
    const wallet = await vault.openWallet(view.id);
    try {
      await wallet.send('l1', otherL1, 25_000n, 1);
      await wallet.send('thunder', thunderAddressText(new Uint8Array(20).fill(9)), 10_000n);
      await wallet.signMessage('l1', l1Addresses(view.viewBytes, false, 0, 1)[0].address, 'hi');
    } finally {
      wallet.close();
    }
    await vault.addPasskey('Phone');
    await signIn({ ...deps, transport: deps.transport });

    const secrets: Uint8Array[] = [];
    for (const phrase of [mnemonic, words]) {
      secrets.push(new TextEncoder().encode(phrase));
      secrets.push(toBinary(WalletSeedSchema, { $typeName: 'web.v1.WalletSeed', mnemonic: phrase, passphrase: '' }));
      for (const word of new Set(phrase.split(' ').filter((w) => w.length > 3))) {
        secrets.push(new TextEncoder().encode(`${word} ${phrase.split(' ')[1]}`));
      }
    }
    secrets.push(...auth.prfOutputs);
    const rawKeys: Uint8Array[] = [];
    const account = server.accounts.get(vault.accountId);
    for (const key of account?.vaultKeys.values() ?? []) {
      for (const prf of auth.prfOutputs) {
        const kek = await deriveKek(prf);
        for (const [kind, wrapped] of [
          ['view_key', key.wrappedViewKey],
          ['seed_key', key.wrappedSeedKey],
        ] as const) {
          const raw = await open(kek, wrapped, aad('vault_keys', toBase64Url(key.credentialId), kind), 'vault_keys').catch(
            () => undefined,
          );
          if (raw) {
            rawKeys.push(raw);
          }
        }
      }
    }
    expect(new Set(rawKeys.map(toHex)).size).toBe(2);
    secrets.push(...rawKeys);

    const forms = secrets.flatMap((s) => [
      s,
      new TextEncoder().encode(toHex(s)),
      new TextEncoder().encode(toBase64Url(s)),
      new TextEncoder().encode(btoa(String.fromCharCode(...s))),
    ]);
    expect(server.requests.length).toBeGreaterThan(15);
    for (const request of server.requests) {
      for (const form of forms) {
        expect(containsBytes(request, form)).toBe(false);
      }
    }
  });
});
