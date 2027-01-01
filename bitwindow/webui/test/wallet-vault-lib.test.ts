// @vitest-environment node

import { readFile } from 'node:fs/promises';
import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createClient } from '@connectrpc/connect';
import { IDBFactory } from 'fake-indexeddb';
import { beforeAll, describe, expect, it, vi } from 'vitest';
import { UserDataItemSchema } from '@/gen/web/v1/user_data_pb';
import { VaultService } from '@/gen/web/v1/vault_pb';
import { WalletKind } from '@/gen/web/v1/wallet_data_pb';
import { toBase64Url, toHex } from '@/lib/wallet/bytes';
import { DecryptError, indexedDbChatKeys, indexedDbDeviceKeys } from '@/lib/wallet/crypto';
import { PasskeyNoAccount, reopen, type SeedSource, signIn, stepUpHeader, userDataKind, type VaultDeps } from '@/lib/wallet/vault';
import { PasskeyCancelled, PrfUnsupported } from '@/lib/wallet/webauthn';
import { loadWalletCore } from '@/lib/wallet-core';
import { accountWithWallet, containsBytes, newAccount, FakeAuthenticator, WebApiDouble } from './web-api-double';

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

/** Fails when a request body or header holds a PRF output in any common form. */
function expectNoPrf(server: WebApiDouble, auth: FakeAuthenticator) {
  expect(auth.prfOutputs.length).toBeGreaterThan(0);
  const forms = auth.prfOutputs.flatMap((prf) => [
    prf,
    new TextEncoder().encode(toHex(prf)),
    new TextEncoder().encode(toBase64Url(prf)),
    new TextEncoder().encode(btoa(String.fromCharCode(...prf))),
  ]);
  const headers = server.requestHeaders.map((h) => new TextEncoder().encode([...h.entries()].flat().join('\n')));
  for (const sent of [...server.requests, ...headers]) {
    for (const form of forms) {
      expect(containsBytes(sent, form)).toBe(false);
    }
  }
}

function note(text: string) {
  return create(UserDataItemSchema, { item: { case: 'transactionNote', value: { txid: 'ab', note: text } } });
}

describe('vault', () => {
  it('makes an account with no wallet, then the first wallet with no second prompt', async () => {
    const server = new WebApiDouble();
    const auth = new FakeAuthenticator();
    const vault = await newAccount(device(server, auth), 'Laptop');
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
    await newAccount(device(server, auth), 'Laptop');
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

  it('asks the second time over the transports of a passkey on a phone', async () => {
    const auth = new FakeAuthenticator();
    auth.prfAtCreate = false;
    auth.transports = ['hybrid', 'internal'];
    await accountWithWallet(device(new WebApiDouble(), auth), 'Laptop', firstWallet);
    expect(auth.gets[0]?.publicKey?.allowCredentials?.[0]?.transports).toEqual(['hybrid', 'internal']);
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

  it('refuses a passkey that no account holds with PasskeyNoAccount', async () => {
    const auth = new FakeAuthenticator();
    auth.credentials.push({
      id: crypto.getRandomValues(new Uint8Array(16)),
      secret: await crypto.subtle.generateKey({ name: 'HMAC', hash: 'SHA-256' }, false, ['sign']),
      userHandle: crypto.getRandomValues(new Uint8Array(16)),
    });
    await expect(signIn(device(new WebApiDouble(), auth))).rejects.toThrow(PasskeyNoAccount);
  });

  it('removes only the refused passkey, and only when the caller asks', async () => {
    const auth = new FakeAuthenticator();
    const id = crypto.getRandomValues(new Uint8Array(16));
    auth.credentials.push({
      id,
      secret: await crypto.subtle.generateKey({ name: 'HMAC', hash: 'SHA-256' }, false, ['sign']),
      userHandle: crypto.getRandomValues(new Uint8Array(16)),
    });
    const removePasskey = vi.fn(async (_credentialId: Uint8Array, _rpId: string) => {});
    const err = await signIn({ ...device(new WebApiDouble(), auth), removePasskey, rpId: 'wallet.example' }).catch((e: unknown) => e);
    expect(err).toBeInstanceOf(PasskeyNoAccount);
    expect(removePasskey).not.toHaveBeenCalled();
    await (err as PasskeyNoAccount).remove?.();
    expect(removePasskey).toHaveBeenCalledExactlyOnceWith(id, 'wallet.example');
  });

  it('offers no removal when the browser has no Signal API', async () => {
    const auth = new FakeAuthenticator();
    auth.credentials.push({
      id: crypto.getRandomValues(new Uint8Array(16)),
      secret: await crypto.subtle.generateKey({ name: 'HMAC', hash: 'SHA-256' }, false, ['sign']),
      userHandle: crypto.getRandomValues(new Uint8Array(16)),
    });
    const err = await signIn(device(new WebApiDouble(), auth)).catch((e: unknown) => e);
    expect((err as PasskeyNoAccount).remove).toBeUndefined();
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

  describe('passkey step-up', () => {
    it('asks one passkey prompt before a wallet delete and sends its token', async () => {
      const server = new WebApiDouble();
      const auth = new FakeAuthenticator();
      const vault = await accountWithWallet(device(server, auth), 'Laptop', firstWallet);
      const second = await vault.createWallet({ name: 'Second', network: 'signet' });
      const before = auth.prompts;
      await vault.deleteWallet(second.id);
      expect(auth.prompts).toBe(before + 1);
      expect(auth.gets.at(-1)?.publicKey?.userVerification).toBe('required');
      expect(server.steppedUp).toEqual(['DeleteWallet']);
      expect(vault.wallets()).toHaveLength(1);
      expectNoPrf(server, auth);
    });

    it('keeps the wallet when the prompt closes, and the server refuses a delete with no token', async () => {
      const server = new WebApiDouble();
      const auth = new FakeAuthenticator();
      const browser = server.browser();
      const vault = await accountWithWallet({ ...device(server, auth), transport: browser.transport }, 'Laptop', firstWallet);
      const walletId = vault.wallets()[0].id;
      auth.cancelNext = true;
      await expect(vault.deleteWallet(walletId)).rejects.toThrow(PasskeyCancelled);
      expect(server.accounts.get(vault.accountId)?.wallets.has(walletId)).toBe(true);

      const raw = createClient(VaultService, browser.transport);
      const refused = await raw.deleteWallet({ id: walletId }).catch((err: unknown) => ConnectError.from(err));
      expect(refused).toMatchObject({ code: Code.PermissionDenied });
      const forged = await raw
        .deleteWallet({ id: walletId }, { headers: { [stepUpHeader]: 'not-a-token' } })
        .catch((err: unknown) => ConnectError.from(err));
      expect(forged).toMatchObject({ code: Code.PermissionDenied });
      expect(server.accounts.get(vault.accountId)?.wallets.has(walletId)).toBe(true);
    });

    it('uses one prompt for the seed and the token of a view change', async () => {
      const server = new WebApiDouble();
      const auth = new FakeAuthenticator();
      const vault = await accountWithWallet(device(server, auth), 'Laptop', firstWallet);
      const walletId = vault.wallets()[0].id;
      const seeds = vault as unknown as SeedSource;
      let before = auth.prompts;
      expect((await seeds.addCoinshiftAddresses(walletId)).view.coinshiftAddresses).toHaveLength(1000);
      expect(auth.prompts).toBe(before + 1);
      before = auth.prompts;
      expect((await seeds.addBitnamesAddresses(walletId)).view.bitnamesAddresses).toHaveLength(1000);
      expect(auth.prompts).toBe(before + 1);
      expect(server.steppedUp).toEqual(['PutWallet', 'PutWallet']);
      expect(vault.wallet(walletId).view.coinshiftAddresses).toHaveLength(1000);
      expectNoPrf(server, auth);
    });

    it('makes a new wallet with no step-up', async () => {
      const server = new WebApiDouble();
      const auth = new FakeAuthenticator();
      const vault = await accountWithWallet(device(server, auth), 'Laptop', firstWallet);
      await vault.createWallet({ name: 'Second', network: 'signet' });
      expect(server.steppedUp).toEqual([]);
    });

    it('adds a passkey with one step-up prompt and one create prompt', async () => {
      const server = new WebApiDouble();
      const auth = new FakeAuthenticator();
      const vault = await accountWithWallet(device(server, auth), 'Laptop', firstWallet);
      const before = auth.prompts;
      await vault.addPasskey('Phone');
      expect(auth.prompts).toBe(before + 2);
      expect(server.steppedUp).toEqual(['BeginRegistration']);
      expect(server.accounts.get(vault.accountId)?.vaultKeys.size).toBe(2);
      expectNoPrf(server, auth);
    });

    it('opens the seed with the keys of the passkey that answered the step-up', async () => {
      const server = new WebApiDouble();
      const auth = new FakeAuthenticator();
      const vault = await accountWithWallet(device(server, auth), 'Laptop', { ...firstWallet, mnemonic });
      await vault.addPasskey('Phone');
      const answered = auth.credentials[1].id;
      expect(answered).not.toEqual(vault.credentialId);
      const made = await (vault as unknown as SeedSource).addCoinshiftAddresses(vault.wallets()[0].id);
      expect(made.view.coinshiftAddresses).toHaveLength(1000);
      expect((await vault.revealSeed(made.id)).mnemonic).toBe(mnemonic);
    });

    it('opens the seed with a passkey that another device added after this vault opened', async () => {
      const server = new WebApiDouble();
      const auth = new FakeAuthenticator();
      const laptop = await accountWithWallet(device(server, auth), 'Laptop', { ...firstWallet, mnemonic });
      const phone = await signIn(device(server, auth));
      await phone.addPasskey('Phone');
      const made = await (laptop as unknown as SeedSource).addCoinshiftAddresses(laptop.wallets()[0].id);
      expect(made.view.coinshiftAddresses).toHaveLength(1000);
    });

    it('lists passkeys and deletes one after a prompt, but never the last one', async () => {
      const server = new WebApiDouble();
      const auth = new FakeAuthenticator();
      const vault = await accountWithWallet(device(server, auth), 'Laptop', firstWallet);
      await vault.addPasskey('Phone');
      const passkeys = await vault.listPasskeys();
      expect(passkeys.map((p) => [p.credentialName, p.current])).toEqual([
        ['Laptop', true],
        ['Phone', false],
      ]);
      const before = auth.prompts;
      await vault.deletePasskey(passkeys[1].credentialId);
      expect(auth.prompts).toBe(before + 1);
      expect(server.steppedUp).toEqual(['BeginRegistration', 'DeletePasskey']);
      expect((await vault.listPasskeys()).map((p) => p.credentialName)).toEqual(['Laptop']);
      await expect(vault.deletePasskey(passkeys[0].credentialId)).rejects.toThrow('last passkey');
      expectNoPrf(server, auth);
    });
  });
});
