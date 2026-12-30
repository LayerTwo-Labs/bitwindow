// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create } from '@bufbuild/protobuf';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it } from 'vitest';
import { UserDataItemSchema } from '@/gen/web/v1/user_data_pb';
import { WalletKind } from '@/gen/web/v1/wallet_data_pb';
import { DecryptError, indexedDbChatKeys, indexedDbDeviceKeys } from '@/lib/wallet/crypto';
import { createAccount, reopen, signIn, userDataKind, type VaultDeps } from '@/lib/wallet/vault';
import { PasskeyCancelled, PrfUnsupported } from '@/lib/wallet/webauthn';
import { loadWalletCore } from '@/lib/wallet-core';
import { accountWithWallet, FakeAuthenticator, WebApiDouble } from './web-api-double';

const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const firstWallet = { name: 'Main', network: 'signet' as const };

beforeAll(async () => {
  await loadWalletCore(await readFile(new URL('../src/gen/wallet-core/wallet_core_bg.wasm', import.meta.url)));
});

function device(server: WebApiDouble, passkeys: FakeAuthenticator): VaultDeps {
  return {
    transport: server.browser().transport,
    passkeys,
    deviceKeys: indexedDbDeviceKeys('bitwindow-web', new IDBFactory()),
    chatKeys: indexedDbChatKeys('bitwindow-web-chat-keys', new IDBFactory()),
  };
}

function note(text: string) {
  return create(UserDataItemSchema, { item: { case: 'transactionNote', value: { txid: 'ab', note: text } } });
}

describe('vault', () => {
  it('makes an account with no wallet, then the first wallet with no second prompt', async () => {
    const server = new WebApiDouble();
    const auth = new FakeAuthenticator();
    const vault = await createAccount(device(server, auth), 'Laptop');
    expect(vault.wallets()).toHaveLength(0);
    expect(server.accounts.get(vault.accountId)?.wallets.size).toBe(0);
    await vault.createWallet(firstWallet);
    expect(auth.prompts).toBe(1);
    await vault.createWallet({ name: 'Second', network: 'signet' });
    expect(auth.prompts).toBe(2);
  });

  it('signs in to an account with no wallet and makes the first wallet with no second prompt', async () => {
    const server = new WebApiDouble();
    const auth = new FakeAuthenticator();
    await createAccount(device(server, auth), 'Laptop');
    const phone = await signIn(device(server, auth));
    expect(phone.wallets()).toHaveLength(0);
    const prompts = auth.prompts;
    const made = await phone.createWallet({ ...firstWallet, mnemonic });
    expect(auth.prompts).toBe(prompts);
    expect((await phone.revealSeed(made.id)).mnemonic).toBe(mnemonic);
    expect(auth.prompts).toBe(prompts + 1);
  });

  it('makes an account with one prompt and reopens with none', async () => {
    const server = new WebApiDouble();
    const auth = new FakeAuthenticator();
    const deps = device(server, auth);
    const vault = await accountWithWallet(deps, 'Laptop', firstWallet);
    expect(auth.prompts).toBe(1);
    const [wallet] = vault.wallets();
    expect(wallet.view.name).toBe('Main');
    expect(wallet.view.kind).toBe(WalletKind.KEYS);
    expect(wallet.view.network).toBe('signet');
    expect(wallet.view.thunderAddresses).toHaveLength(1000);
    expect(wallet.watchOnly).toBe(false);

    const again = await reopen(deps);
    expect(auth.prompts).toBe(1);
    expect(again?.accountId).toBe(vault.accountId);
    expect(again?.wallets().map((w) => w.id)).toEqual([wallet.id]);
  });

  it('asks a second time when the passkey gives no PRF output at create', async () => {
    const server = new WebApiDouble();
    const auth = new FakeAuthenticator();
    auth.prfAtCreate = false;
    const vault = await accountWithWallet(device(server, auth), 'Laptop', firstWallet);
    expect(auth.prompts).toBe(2);
    expect(vault.wallets()).toHaveLength(1);
  });

  it('refuses a passkey with no PRF, and a closed prompt', async () => {
    const auth = new FakeAuthenticator();
    auth.prfSupported = false;
    await expect(accountWithWallet(device(new WebApiDouble(), auth), 'x', firstWallet)).rejects.toThrow(PrfUnsupported);
    const other = new FakeAuthenticator();
    other.cancelNext = true;
    await expect(accountWithWallet(device(new WebApiDouble(), other), 'x', firstWallet)).rejects.toThrow(
      PasskeyCancelled,
    );
  });

  it('restores a wallet and shows its words after a prompt', async () => {
    const auth = new FakeAuthenticator();
    const vault = await accountWithWallet(device(new WebApiDouble(), auth), 'Laptop', firstWallet);
    const restored = await vault.createWallet({ name: 'Old', network: 'signet', mnemonic });
    expect(restored.position).toBe(1);
    const before = auth.prompts;
    expect((await vault.revealSeed(restored.id)).mnemonic).toBe(mnemonic);
    expect(auth.prompts).toBe(before + 1);
    expect((await vault.revealSeed(vault.wallets()[0].id)).mnemonic.split(' ')).toHaveLength(12);
    await expect(vault.createWallet({ name: 'Bad', network: 'signet', mnemonic: 'abandon '.repeat(12).trim() })).rejects.toThrow();
  });

  it('signs in on a new device, adds a passkey and uses it', async () => {
    const server = new WebApiDouble();
    const auth = new FakeAuthenticator();
    const laptop = await accountWithWallet(device(server, auth), 'Laptop', { ...firstWallet, mnemonic });

    const phoneDeps = device(server, auth);
    expect(await reopen(phoneDeps)).toBeNull();
    const phone = await signIn(phoneDeps);
    expect(phone.accountId).toBe(laptop.accountId);
    expect(phone.wallets()[0].view.name).toBe('Main');
    expect((await reopen(phoneDeps))?.accountId).toBe(laptop.accountId);

    await phone.addPasskey('Phone');
    expect(server.accounts.get(laptop.accountId)?.vaultKeys.size).toBe(2);

    const tablet = device(server, auth);
    auth.pick = auth.credentials[1].id;
    const viaNew = await signIn(tablet);
    expect(viaNew.credentialId).toEqual(auth.credentials[1].id);
    expect((await viaNew.revealSeed(viaNew.wallets()[0].id)).mnemonic).toBe(mnemonic);
  });

  it('encrypts user data and refuses rows the server swapped', async () => {
    const server = new WebApiDouble();
    const vault = await accountWithWallet(device(server, new FakeAuthenticator()), 'Laptop', firstWallet);
    const walletId = vault.wallets()[0].id;
    const a = await vault.putUserData(note('rent'), { walletId });
    const b = await vault.putUserData(note('food'), { walletId });
    expect(vault.userData(walletId).map((d) => d.item.item.value)).toHaveLength(2);
    expect(vault.userData()).toHaveLength(0);
    expect(userDataKind(note('x'))).toBe(2);

    const rows = server.accounts.get(vault.accountId)?.userData;
    const rowA = rows?.get(a);
    const rowB = rows?.get(b);
    if (!rowA || !rowB) {
      throw new Error('no rows');
    }
    [rowA.ciphertext, rowB.ciphertext] = [rowB.ciphertext, rowA.ciphertext];
    await expect(vault.refresh()).rejects.toThrow(DecryptError);
    [rowA.ciphertext, rowB.ciphertext] = [rowB.ciphertext, rowA.ciphertext];
    await vault.refresh();

    await vault.deleteUserData(a);
    expect(vault.userData(walletId)).toHaveLength(1);
  });

  it('refuses a wallet view that the server moved to another row', async () => {
    const server = new WebApiDouble();
    const vault = await accountWithWallet(device(server, new FakeAuthenticator()), 'Laptop', firstWallet);
    await vault.createWallet({ name: 'Second', network: 'signet' });
    const [one, two] = [...(server.accounts.get(vault.accountId)?.wallets.values() ?? [])];
    [one.viewCiphertext, two.viewCiphertext] = [two.viewCiphertext, one.viewCiphertext];
    await expect(vault.refresh()).rejects.toThrow(DecryptError);
  });

  it('deletes a wallet, revokes a session and signs out', async () => {
    const server = new WebApiDouble();
    const auth = new FakeAuthenticator();
    const deps = device(server, auth);
    const vault = await accountWithWallet(deps, 'Laptop', firstWallet);
    const second = await vault.createWallet({ name: 'Second', network: 'signet' });
    await vault.deleteWallet(second.id);
    expect(vault.wallets()).toHaveLength(1);

    const phoneDeps = device(server, auth);
    await signIn(phoneDeps);
    const sessions = await vault.sessions();
    expect(sessions).toHaveLength(2);
    const phoneSession = sessions.find((s) => !s.current);
    if (!phoneSession) {
      throw new Error('no phone session');
    }
    await vault.revokeSession(phoneSession);
    expect(await reopen(phoneDeps)).toBeNull();

    await vault.signOut();
    expect(await reopen(deps)).toBeNull();
    expect(await deps.deviceKeys?.get(vault.accountId)).toBeUndefined();
  });
});
