// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create, toBinary } from '@bufbuild/protobuf';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it } from 'vitest';
import { Chain, UtxoSchema } from '@/gen/web/v1/chain_pb';
import { WalletSeedSchema } from '@/gen/web/v1/wallet_data_pb';
import { decodeEnvelope, signedText } from '@/lib/bitnames-chat';
import { indexedDbChatKeys, indexedDbDeviceKeys, reopen, type VaultDeps } from '@/lib/wallet';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import { aad, open } from '@/lib/wallet/crypto';
import { InsufficientFunds } from '@/lib/wallet/types';
import { chatKeyLifetimeMs } from '@/lib/wallet/vault';
import {
  bitnamesAddresses,
  bitnamesEncryptionXpubkey,
  bitnamesNameHash,
  bitnamesSigningKeys,
  bitnamesVerifyMessage,
  loadWalletCore,
} from '@/lib/wallet-core';
import { accountWithWallet, FakeAuthenticator, WebApiDouble } from './web-api-double';

const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

async function setup() {
  const server = new WebApiDouble();
  const auth = new FakeAuthenticator();
  const clock = { now: 1_800_000_000_000 };
  const deps: VaultDeps = {
    transport: server.browser().transport,
    passkeys: auth,
    deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
    chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
    now: () => clock.now,
  };
  const vault = await accountWithWallet(deps, 'Laptop', { name: 'Main', network: 'signet', mnemonic });
  const wallet = await vault.openWallet(vault.wallets()[0].id);
  await wallet.bitnames.receiveAddress();
  wallet.close();
  const view = vault.wallets()[0];
  expect(view.view.bitnamesAddresses.slice(0, 2)).toEqual(
    bitnamesAddresses(toBinary(WalletSeedSchema, create(WalletSeedSchema, { mnemonic })), 0, 2),
  );
  return { server, auth, vault, view, deps, clock };
}

function fund(server: WebApiDouble, address: Uint8Array, sats: bigint, txid: Uint8Array, vout = 0) {
  server.utxos.push(
    create(UtxoSchema, {
      address: { chain: Chain.BITNAMES, value: address },
      txid,
      vout,
      valueSats: sats,
      height: 50,
      bitnamesOutpoint: { kind: { case: 'regular', value: { txid, vout } } },
    }),
  );
}

const json = (raw: Uint8Array | undefined) => JSON.parse(new TextDecoder().decode(raw));

describe('browser BitNames wallet', () => {
  it('claims a name with one prompt and gives the registration to the server', async () => {
    const { server, auth, vault, view } = await setup();
    const [first, second] = view.view.bitnamesAddresses;
    fund(server, first, 5_000n, new Uint8Array(32).fill(1));
    fund(server, second, 3_000n, new Uint8Array(32).fill(2));
    let wallet = await vault.openWallet(view.id);
    expect(await wallet.bitnames.balance()).toEqual({ confirmedSats: 8_000n, pendingSats: 0n, maturingSats: 0n });

    const prompts = auth.prompts;
    const claim = await wallet.bitnames.claim('dave', 1_000n, 1_000n);
    expect(auth.prompts).toBe(prompts + 1);
    expect(claim.name).toBe('dave');
    expect(server.broadcasts.at(-1)?.chain).toBe(Chain.BITNAMES);
    expect(Object.keys(json(server.broadcasts.at(-1)?.raw).transaction.data)).toEqual(['BitNameReservation']);

    const registration = server.submittedRegistrations.get(claim.reservationTxid);
    expect(registration).toEqual(claim.registrationTx);
    const reg = json(registration);
    expect(Object.keys(reg).sort()).toEqual(['authorizations', 'transaction']);
    expect(reg.authorizations).toHaveLength(2);
    expect(reg.transaction.inputs.map((i: { Regular: { txid: string; vout: number } }) => i.Regular)).toEqual([
      { txid: claim.reservationTxid, vout: 0 },
      { txid: claim.reservationTxid, vout: 1 },
    ]);
    expect(reg.transaction.data.BitNameRegistration.name_hash).toBe(toHex(bitnamesNameHash('dave')));
    expect(reg.transaction.data.BitNameRegistration.bitname_data.paymail_fee_sats).toBe(1000);
    wallet.close();

    // The server state shows the reservation: its change stays out of new spends until the claim is lost.
    const reservation = fromHex(claim.reservationTxid);
    server.utxos = server.utxos.filter((u) => u.txid[0] !== 1);
    fund(server, first, 4_000n, reservation, 0);
    server.utxos.push(
      create(UtxoSchema, {
        address: { chain: Chain.BITNAMES, value: first },
        txid: reservation,
        vout: 1,
        height: 51,
        bitnamesOutpoint: { kind: { case: 'regular', value: { txid: reservation, vout: 1 } } },
        bitname: { kind: { case: 'reservation', value: { txid: reservation, commitment: new Uint8Array(32) } } },
      }),
    );
    wallet = await vault.openWallet(view.id);
    expect(wallet.bitnames.claims().map((c) => c.reservationTxid)).toEqual([claim.reservationTxid]);
    expect((await wallet.bitnames.balance()).confirmedSats).toBe(3_000n);

    wallet.bitnames.release(claim.reservationTxid);
    expect((await wallet.bitnames.balance()).confirmedSats).toBe(7_000n);

    // The registration spends the reservation change and gives back its change less the fee.
    await wallet.bitnames.sendRegistration(wallet.bitnames.claims()[0]);
    expect(server.broadcasts.at(-1)?.raw).toEqual(claim.registrationTx);
    expect((await wallet.bitnames.balance()).confirmedSats).toBe(6_000n);
    wallet.close();
  });

  it('holds a deposit younger than 50 L1 blocks as maturing and claims no name with it', async () => {
    const { server, vault, view } = await setup();
    const l1Txid = new Uint8Array(32).fill(6);
    server.utxos.push(
      create(UtxoSchema, {
        address: { chain: Chain.BITNAMES, value: view.view.bitnamesAddresses[0] },
        txid: new Uint8Array(32).fill(5),
        vout: 0,
        valueSats: 5_000n,
        height: 40,
        spendableL1Height: 5392,
        bitnamesOutpoint: { kind: { case: 'deposit', value: { txid: l1Txid, vout: 1 } } },
      }),
    );
    server.tips.set(Chain.L1, 5391);
    let wallet = await vault.openWallet(view.id);
    expect(await wallet.bitnames.balance()).toEqual({ confirmedSats: 0n, pendingSats: 0n, maturingSats: 5_000n });
    expect(wallet.depositOutputs('bitnames')).toEqual([{ txid: toHex(l1Txid.slice().reverse()), valueSats: 5_000n, spendableL1Height: 5392 }]);
    expect(wallet.depositOutputs('thunder')).toEqual([]);
    await expect(wallet.bitnames.claim('dave', 1_000n, 1_000n)).rejects.toThrow(InsufficientFunds);
    expect(server.broadcasts).toHaveLength(0);
    wallet.close();

    server.tips.set(Chain.L1, 5392);
    wallet = await vault.openWallet(view.id);
    expect(await wallet.bitnames.balance()).toEqual({ confirmedSats: 5_000n, pendingSats: 0n, maturingSats: 0n });
    wallet.close();
  });

  it('keeps no claim when the reservation broadcast fails', async () => {
    const { server, vault, view } = await setup();
    fund(server, view.view.bitnamesAddresses[0], 5_000n, new Uint8Array(32).fill(1));
    const wallet = await vault.openWallet(view.id);
    server.refuseBroadcast = 'conflict';
    await expect(wallet.bitnames.claim('dave', 1_000n, 1_000n)).rejects.toThrow('conflict');
    expect(wallet.bitnames.claims()).toEqual([]);
    expect(server.submittedRegistrations.size).toBe(0);
    wallet.close();
  });

  it('sends to an address with a memo and updates a name', async () => {
    const { server, vault, view } = await setup();
    const [first] = view.view.bitnamesAddresses;
    fund(server, first, 5_000n, new Uint8Array(32).fill(1));
    fund(server, first, 2_000n, new Uint8Array(32).fill(2));
    const nameTxid = new Uint8Array(32).fill(3);
    const nameHash = bitnamesNameHash('alice');
    server.utxos.push(
      create(UtxoSchema, {
        address: { chain: Chain.BITNAMES, value: first },
        txid: nameTxid,
        vout: 1,
        height: 40,
        bitnamesOutpoint: { kind: { case: 'regular', value: { txid: nameTxid, vout: 1 } } },
        bitname: { kind: { case: 'nameHash', value: nameHash } },
      }),
    );
    const wallet = await vault.openWallet(view.id);
    expect(wallet.bitnames.names()).toEqual([{ nameHash: toHex(nameHash), owner: toHex(first), confirmed: true }]);
    expect((await wallet.bitnames.balance()).confirmedSats).toBe(7_000n);

    const other = new Uint8Array(20).fill(9);
    await wallet.bitnames.send(other, 1_000n, 100n, new Uint8Array([1, 2]));
    const sent = json(server.broadcasts.at(-1)?.raw).transaction;
    expect(sent.outputs[0].memo).toBeTruthy();

    await wallet.bitnames.update(toHex(nameHash), { paymailFeeSats: { set: 500n }, encryptionKey: 'own' }, 100n);
    const updated = json(server.broadcasts.at(-1)?.raw).transaction;
    expect(updated.data.BitNameUpdate).toBeTruthy();
    expect(updated.inputs[0].Regular).toEqual({ txid: toHex(nameTxid), vout: 1 });
    wallet.close();
  });

  it('sends a signed, encrypted message and keeps its text in the vault', async () => {
    const { server, vault, view } = await setup();
    const [first, second] = view.view.bitnamesAddresses;
    fund(server, first, 5_000n, new Uint8Array(32).fill(1));
    nameAt(server, first, 'alice', new Uint8Array(32).fill(3));
    nameAt(server, second, 'bob', new Uint8Array(32).fill(4));
    let wallet = await vault.openWallet(view.id);

    const sent = await wallet.bitnames.sendMessage(message('See you Friday.'));
    const memo = memoBytes(json(server.broadcasts.at(-1)?.raw).transaction.outputs[0].memo);
    expect(wallet.bitnames.decrypt(toHex(first), memo)).toBeUndefined();
    const envelope = decodeEnvelope(wallet.bitnames.decrypt(toHex(second), memo) ?? '');
    expect(envelope).toMatchObject({ sender: toHex(bitnamesNameHash('alice')), recipient: toHex(bitnamesNameHash('bob')), text: 'See you Friday.', name: 'alice' });
    if (!envelope) {
      throw new Error('no envelope');
    }
    expect(bitnamesVerifyMessage({ verifying_key: envelope.key, signature: envelope.signature }, signedText(envelope))).toEqual(first);

    expect(sent).toMatchObject({ recipient: 'bob', text: 'See you Friday.', amountSats: 500n });
    wallet.close();
    wallet = await vault.openWallet(view.id);
    expect(wallet.bitnames.sentMessages()).toEqual([sent]);
    wallet.close();
  });

  it('reads messages with the view keys and no prompt', async () => {
    const { server, auth, vault, view, deps } = await setup();
    const [first, second] = view.view.bitnamesAddresses;
    expect(view.view.bitnamesMessageKeys).toHaveLength(view.view.bitnamesAddresses.length);
    fund(server, first, 5_000n, new Uint8Array(32).fill(1));
    nameAt(server, first, 'alice', new Uint8Array(32).fill(3));
    nameAt(server, second, 'bob', new Uint8Array(32).fill(4));
    const sender = await vault.openWallet(view.id);
    await sender.bitnames.sendMessage(message('Hi'));
    const memo = memoBytes(json(server.broadcasts.at(-1)?.raw).transaction.outputs[0].memo);
    sender.close();

    const prompts = auth.prompts;
    const again = await reopen(deps);
    const reader = await again?.openWallet(view.id);
    expect(decodeEnvelope(reader?.bitnames.decrypt(toHex(second), memo) ?? '')?.text).toBe('Hi');
    expect(auth.prompts).toBe(prompts);
    reader?.close();
  });

  it('asks the passkey for the first chat send of 24 hours, also after a reopen', async () => {
    const { server, auth, vault, view, deps, clock } = await setup();
    const [first, second] = view.view.bitnamesAddresses;
    nameAt(server, first, 'alice', new Uint8Array(32).fill(3));
    nameAt(server, second, 'bob', new Uint8Array(32).fill(4));
    for (const [n, i] of [0, 2, 3, 4, 5].entries()) {
      fund(server, view.view.bitnamesAddresses[i], 5_000n + BigInt(n), new Uint8Array(32).fill(10 + n));
    }
    let wallet = await vault.openWallet(view.id);

    let prompts = auth.prompts;
    await wallet.bitnames.sendMessage(message('One'));
    expect(auth.prompts).toBe(prompts + 1);
    await wallet.bitnames.sendMessage(message('Two'));
    expect(auth.prompts).toBe(prompts + 1);
    wallet.close();

    clock.now += chatKeyLifetimeMs - 1;
    const again = await reopen(deps);
    if (!again) {
      throw new Error('no vault');
    }
    wallet = await again.openWallet(view.id);
    prompts = auth.prompts;
    await wallet.bitnames.sendMessage(message('Three'));
    expect(auth.prompts).toBe(prompts);

    clock.now += 1;
    await wallet.bitnames.sendMessage(message('Four'));
    expect(auth.prompts).toBe(prompts + 1);

    prompts = auth.prompts;
    await wallet.bitnames.send(new Uint8Array(20).fill(9), 1_000n, 100n);
    expect(auth.prompts).toBe(prompts + 1);
    wallet.close();
  });

  it('spends no output that is still in the mempool, because the node refuses it', async () => {
    const { server, vault, view } = await setup();
    const [first] = view.view.bitnamesAddresses;
    fund(server, first, 5_000n, new Uint8Array(32).fill(1));
    const mempool = new Uint8Array(32).fill(2);
    fund(server, view.view.bitnamesAddresses[2], 9_000n, mempool);
    server.utxos[server.utxos.length - 1].height = undefined;
    const wallet = await vault.openWallet(view.id);
    await wallet.bitnames.send(new Uint8Array(20).fill(9), 1_000n, 100n);
    const sent = json(server.broadcasts.at(-1)?.raw).transaction;
    expect(sent.inputs.map((i: { Regular: { txid: string } }) => i.Regular.txid)).toEqual([toHex(new Uint8Array(32).fill(1))]);
    wallet.close();
  });

  it('keeps only BitNames signing keys on the device, and deletes them at sign-out', async () => {
    const { server, vault, view, deps } = await setup();
    const [first, second] = view.view.bitnamesAddresses;
    fund(server, first, 5_000n, new Uint8Array(32).fill(1));
    nameAt(server, first, 'alice', new Uint8Array(32).fill(3));
    nameAt(server, second, 'bob', new Uint8Array(32).fill(4));
    const wallet = await vault.openWallet(view.id);
    await wallet.bitnames.sendMessage(message('Hi'));
    wallet.close();

    const stored = await deps.chatKeys?.get(vault.accountId, view.id);
    const deviceKey = await deps.deviceKeys?.get(vault.accountId);
    if (!stored || !deviceKey) {
      throw new Error('no stored chat keys');
    }
    const plain = await open(deviceKey, stored.ciphertext, aad('chat_keys', view.id, String(stored.expiresAt)), 'chat_keys');
    const seed = toBinary(WalletSeedSchema, create(WalletSeedSchema, { mnemonic }));
    const indexes = Array.from({ length: plain.length / 36 }, (_, i) => new DataView(plain.buffer).getUint32(i * 36));
    expect(plain.length % 36).toBe(0);
    expect(indexes).toContain(0);
    const keys = bitnamesSigningKeys(seed, indexes);
    expect(keys.map((k) => toHex(k.key)).join()).toBe(indexes.map((_, i) => toHex(plain.slice(i * 36 + 4, i * 36 + 36))).join());
    expect(toHex(plain)).not.toContain(toHex(seed));
    expect(toHex(plain)).not.toContain(toHex(new TextEncoder().encode('abandon')));

    await vault.signOut();
    expect(await deps.chatKeys?.get(vault.accountId, view.id)).toBeUndefined();
  });

  it('deletes the chat keys of a removed wallet', async () => {
    const { server, vault, view, deps } = await setup();
    const [first, second] = view.view.bitnamesAddresses;
    fund(server, first, 5_000n, new Uint8Array(32).fill(1));
    nameAt(server, first, 'alice', new Uint8Array(32).fill(3));
    nameAt(server, second, 'bob', new Uint8Array(32).fill(4));
    const wallet = await vault.openWallet(view.id);
    await wallet.bitnames.sendMessage(message('Hi'));
    wallet.close();
    expect(await deps.chatKeys?.get(vault.accountId, view.id)).toBeDefined();
    await vault.deleteWallet(view.id);
    expect(await deps.chatKeys?.get(vault.accountId, view.id)).toBeUndefined();
  });

  it('withdraws to L1', async () => {
    const { server, vault, view } = await setup();
    const [first] = view.view.bitnamesAddresses;
    fund(server, first, 10_000n, new Uint8Array(32).fill(1));
    const wallet = await vault.openWallet(view.id);
    await wallet.bitnames.withdraw('tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx', 5_000n, 100n, 1_000n);
    const tx = json(server.broadcasts.at(-1)?.raw).transaction;
    expect(Object.keys(tx.outputs[0].content)).toEqual(['Withdrawal']);
    expect(tx.outputs).toHaveLength(2);
    wallet.close();
  });
});

function nameAt(server: WebApiDouble, address: Uint8Array, name: string, txid: Uint8Array) {
  server.utxos.push(
    create(UtxoSchema, {
      address: { chain: Chain.BITNAMES, value: address },
      txid,
      vout: 1,
      height: 40,
      bitnamesOutpoint: { kind: { case: 'regular', value: { txid, vout: 1 } } },
      bitname: { kind: { case: 'nameHash', value: bitnamesNameHash(name) } },
    }),
  );
}

function memoBytes(memo: string | number[]): Uint8Array {
  return typeof memo === 'string' ? fromHex(memo) : Uint8Array.from(memo);
}

function message(text: string) {
  const seed = toBinary(WalletSeedSchema, create(WalletSeedSchema, { mnemonic }));
  const bob = bitnamesAddresses(seed, 1, 1)[0];
  return {
    from: { name: 'alice', nameHash: toHex(bitnamesNameHash('alice')) },
    to: { name: 'bob', nameHash: toHex(bitnamesNameHash('bob')), owner: bob, encryptionKey: bitnamesEncryptionXpubkey(seed, 1) },
    text,
    amountSats: 500n,
    feeSats: 100n,
  };
}
