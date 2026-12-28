import { IDBFactory } from 'fake-indexeddb';
import { describe, expect, it } from 'vitest';
import { walletNetwork } from '@/lib/wallet/network';
import { createBrowserWalletStore } from '@/lib/wallet/store';
import { WalletLocked, WrongPassword } from '@/lib/wallet/types';
import { open, pbkdf2Iterations, seal } from '@/lib/wallet/vault';
import { FakeChain, testMnemonic } from './wallet-chain';

describe('vault', () => {
  it('opens what it sealed', async () => {
    const sealed = await seal('secret words', 'pw', 1000);
    expect(new TextDecoder().decode(sealed.ciphertext)).not.toContain('secret');
    expect(await open(sealed, 'pw')).toBe('secret words');
  });

  it('refuses a wrong password', async () => {
    const sealed = await seal('secret words', 'pw', 1000);
    await expect(open(sealed, 'other')).rejects.toBeInstanceOf(WrongPassword);
  });

  it('uses a new salt and IV for each seal, and 600000 iterations by default', async () => {
    const a = await seal('x', 'pw', 1000);
    const b = await seal('x', 'pw', 1000);
    expect(a.salt).not.toEqual(b.salt);
    expect(a.iv).not.toEqual(b.iv);
    expect(pbkdf2Iterations).toBe(600_000);
  });

  it('refuses an empty password', async () => {
    await expect(seal('x', '', 1000)).rejects.toThrow('empty');
  });
});

function newStore(idb = new IDBFactory()) {
  return createBrowserWalletStore({
    network: walletNetwork('signet'),
    source: new FakeChain(),
    activeSlots: async () => [],
    idb,
    iterations: 1000,
  });
}

describe('createBrowserWalletStore', () => {
  it('creates, unlocks, exports and wipes a wallet', async () => {
    const idb = new IDBFactory();
    const store = newStore(idb);
    expect(await store.exists()).toBe(false);
    const { mnemonic } = await store.create('pw');
    expect(mnemonic.split(' ')).toHaveLength(12);
    expect(await newStore(idb).exists()).toBe(true);
    expect(await store.exportMnemonic('pw')).toBe(mnemonic);
    const wallet = await store.unlock('pw');
    expect(wallet.kind).toBe('browser');
    expect(wallet.isUnlocked()).toBe(true);
    await store.wipe();
    expect(wallet.isUnlocked()).toBe(false);
    expect(await store.exists()).toBe(false);
  });

  it('keeps nothing in localStorage or cookies', async () => {
    localStorage.clear();
    const store = newStore();
    await store.create('pw');
    await store.unlock('pw');
    expect(localStorage.length).toBe(0);
    expect(document.cookie).toBe('');
  });

  it('refuses a wrong password', async () => {
    const store = newStore();
    await store.create('pw');
    await expect(store.unlock('nope')).rejects.toBeInstanceOf(WrongPassword);
    await expect(store.exportMnemonic('nope')).rejects.toBeInstanceOf(WrongPassword);
  });

  it('restores a mnemonic and refuses an invalid one', async () => {
    const store = newStore();
    await expect(store.restore('abandon abandon', 'pw')).rejects.toThrow('not a valid BIP39');
    await store.restore(`  ${testMnemonic.toUpperCase()} `, 'pw');
    expect(await store.exportMnemonic('pw')).toBe(testMnemonic);
    const wallet = await store.unlock('pw');
    expect(await wallet.receiveAddress('l1')).toBe('tb1q6rz28mcfaxtmd6v789l9rrlrusdprr9pqcpvkl');
  });

  it('never writes over a wallet that exists', async () => {
    const store = newStore();
    await store.create('pw');
    await expect(store.restore(testMnemonic, 'pw')).rejects.toThrow('wipe it first');
    await expect(store.create('pw')).rejects.toThrow('wipe it first');
  });

  it('publishes no wallet when a lock comes during unlock', async () => {
    const store = newStore();
    await store.create('pw');
    const pending = store.unlock('pw');
    store.lock();
    await expect(pending).rejects.toThrow('locked during unlock');
    const first = store.unlock('pw');
    const second = store.unlock('pw');
    await expect(first).rejects.toThrow('locked during unlock');
    const wallet = await second;
    store.lock();
    expect(wallet.isUnlocked()).toBe(false);
  });

  it('locks the wallet it unlocked', async () => {
    const store = newStore();
    await store.create('pw');
    const wallet = await store.unlock('pw');
    store.lock();
    expect(wallet.isUnlocked()).toBe(false);
    await expect(wallet.balance('l1')).rejects.toBeInstanceOf(WalletLocked);
  });
});
