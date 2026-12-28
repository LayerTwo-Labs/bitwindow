// @vitest-environment node
import { readFile } from 'node:fs/promises';
import { IDBFactory } from 'fake-indexeddb';
import { mnemonicToSeed } from '@scure/bip39';
import { beforeAll, describe, expect, it, vi } from 'vitest';
import { formatAddress, loadThunderWasm } from '@/lib/thunder-wasm';
import { BrowserWallet } from '@/lib/wallet/browser-wallet';
import { Bip84Account } from '@/lib/wallet/keys';
import { walletNetwork } from '@/lib/wallet/network';
import { createBrowserWalletStore } from '@/lib/wallet/store';
import { memoryPendingStore, ThunderAccount } from '@/lib/wallet/thunder';
import { InsufficientFunds, WalletLocked } from '@/lib/wallet/types';
import { FakeChain, testMnemonic } from './wallet-chain';

const index1 = '3HUkLrWpbvLCHwCtUmVhewwRxzBv';
const index2 = '2oc4iJyBmMLn9max1ceg3Qdjdm1g';
const index3 = 'twB9xKaE8dQqNKbTMNaEWsBxonR';
const l1Address = 'tb1q6rz28mcfaxtmd6v789l9rrlrusdprr9pqcpvkl';

const signed: string[] = [];

beforeAll(async () => {
  await loadThunderWasm(await readFile(new URL('../src/gen/thunder-wasm/thunder_wasm_bg.wasm', import.meta.url)));
  for (const method of ['transfer', 'withdraw'] as const) {
    const real = ThunderAccount.prototype[method] as (...args: unknown[]) => { txid: string };
    vi.spyOn(ThunderAccount.prototype, method).mockImplementation(function (this: ThunderAccount, ...args: unknown[]) {
      const out = real.apply(this, args);
      signed.push(out.txid);
      return out;
    } as never);
  }
});

function newChain() {
  const chain = new FakeChain();
  chain.thunderTxid = () => signed[signed.length - 1];
  return chain;
}

async function setup(pending = memoryPendingStore()) {
  const seed = await mnemonicToSeed(testMnemonic);
  const chain = newChain();
  const wallet = new BrowserWallet(
    Bip84Account.fromSeed(seed, walletNetwork('signet')),
    new ThunderAccount(Uint8Array.from(seed)),
    { source: chain, activeSlots: async () => [9] },
    pending,
  );
  return { chain, wallet, pending };
}

/** Confirms the submitted transactions: drops their inputs from the UTXO set and adds the change at index 1. */
function confirm(chain: FakeChain, txid: string, changeSats: bigint, spent: string[]) {
  for (const id of spent) {
    chain.thunderUtxos.splice(
      chain.thunderUtxos.findIndex((u) => u.txid === id),
      1,
    );
  }
  chain.fundThunder(index1, changeSats, 0xee).txid = txid;
}

describe('ThunderAccount', () => {
  it('derives the node wallet addresses from index 1', async () => {
    const thunder = new ThunderAccount(Uint8Array.from(await mnemonicToSeed(testMnemonic)));
    expect([1, 2, 3].map((i) => thunder.address(i))).toEqual([index1, index2, index3]);
    expect(thunder.indexOf(index2)).toBe(2);
  });
});

describe('BrowserWallet on Thunder', () => {
  it('scans from index 1 with a gap of 20 and gives balance, history and the receive address', async () => {
    const { chain, wallet } = await setup();
    expect(await wallet.receiveAddress('thunder')).toBe(index1);
    expect(chain.thunderCalls[0]).toHaveLength(20);
    expect(chain.thunderCalls[0][0]).toBe(index1);
    chain.fundThunder(index1, 30_000n);
    chain.fundThunder(index2, 20_000n);
    expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 50_000n, pendingSats: 0n });
    expect((await wallet.transactions('thunder')).map((t) => [t.chain, t.amountSats])).toEqual([
      ['thunder', 30_000n],
      ['thunder', 20_000n],
    ]);
    expect(await wallet.receiveAddress('thunder')).toBe(index3);
  });

  it('signs a transfer with change and submits the transaction JSON', async () => {
    const { chain, wallet } = await setup();
    chain.fundThunder(index1, 30_000n);
    expect(await wallet.previewSend('thunder', index3, 10_000n)).toEqual({
      feeSats: 1000n,
      totalSats: 11_000n,
      changeSats: 19_000n,
    });
    const txid = await wallet.send('thunder', index3, 10_000n);
    expect(txid).toMatch(/^[0-9a-f]{64}$/);
    const tx = JSON.parse(chain.thunderSubmits[0]);
    const outputs = JSON.stringify(tx.transaction.outputs);
    expect(outputs).toContain(index3);
    expect(outputs).toContain(index1);
    expect(outputs).not.toContain(index2);
  });

  it('counts an immature deposit as pending and never spends it', async () => {
    const { chain, wallet } = await setup();
    chain.fundThunder(index1, 90_000n).immature = true;
    chain.fundThunder(index2, 20_000n);
    expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 20_000n, pendingSats: 90_000n });
    await expect(wallet.send('thunder', index3, 30_000n)).rejects.toBeInstanceOf(InsufficientFunds);
    await wallet.send('thunder', index3, 10_000n);
    const inputs = JSON.stringify(JSON.parse(chain.thunderSubmits[0]).transaction.inputs);
    expect(inputs).toContain('02'.repeat(32));
    expect(inputs).not.toContain('01'.repeat(32));
  });

  it('keeps a sent transaction pending until its inputs leave the UTXO set', async () => {
    const { chain, wallet, pending } = await setup();
    chain.fundThunder(index1, 30_000n);
    chain.fundThunder(index2, 20_000n);
    const first = await wallet.send('thunder', index3, 10_000n);
    expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 20_000n, pendingSats: 19_000n });
    expect((await wallet.transactions('thunder'))[0]).toEqual({ txid: first, chain: 'thunder', amountSats: -11_000n });
    await wallet.send('thunder', index3, 5_000n);
    const second = JSON.stringify(JSON.parse(chain.thunderSubmits[1]).transaction.inputs);
    expect(second).toContain('02'.repeat(32));
    expect(second).not.toContain('01'.repeat(32));
    await expect(wallet.send('thunder', index3, 5_000n)).rejects.toBeInstanceOf(InsufficientFunds);
    confirm(chain, first, 19_000n, ['01'.repeat(32)]);
    expect(await wallet.balance('thunder')).toEqual({ confirmedSats: 19_000n, pendingSats: 14_000n });
    expect((await pending.list()).map((tx) => tx.txid)).toEqual([signed[signed.length - 1]]);
  });

  it('keeps the pending list in IndexedDB across lock and unlock, and clears it on wipe', async () => {
    const chain = newChain();
    const store = createBrowserWalletStore({
      network: walletNetwork('signet'),
      source: chain,
      activeSlots: async () => [],
      idb: new IDBFactory(),
      iterations: 1000,
    });
    await store.restore(testMnemonic, 'pw');
    chain.fundThunder(index1, 30_000n);
    await (await store.unlock('pw')).send('thunder', index3, 10_000n);
    store.lock();
    const again = await store.unlock('pw');
    expect(await again.balance('thunder')).toEqual({ confirmedSats: 0n, pendingSats: 19_000n });
    await store.wipe();
    await store.restore(testMnemonic, 'pw');
    expect(await (await store.unlock('pw')).balance('thunder')).toEqual({ confirmedSats: 30_000n, pendingSats: 0n });
  });

  it('signs a withdrawal to an L1 address', async () => {
    const { chain, wallet } = await setup();
    chain.fundThunder(index1, 100_000n);
    const txid = await wallet.withdrawFromSidechain('thunder', l1Address, 50_000n, 1000n, 10_000n);
    expect(txid).toMatch(/^[0-9a-f]{64}$/);
    expect(chain.thunderSubmits[0]).toContain('Withdrawal');
    await expect(wallet.withdrawFromSidechain('thunder', 'not-an-address', 1n, 1n, 1n)).rejects.toThrow();
  });

  it('refuses a send the coins cannot pay, a node that gives another txid, and calls after lock', async () => {
    const { chain, wallet } = await setup();
    chain.fundThunder(index1, 5_000n);
    await expect(wallet.send('thunder', index3, 4_500n)).rejects.toBeInstanceOf(InsufficientFunds);
    chain.thunderTxid = () => '00'.repeat(32);
    await expect(wallet.send('thunder', index3, 1_000n)).rejects.toThrow('the wallet signed');
    wallet.lock();
    await expect(wallet.balance('thunder')).rejects.toBeInstanceOf(WalletLocked);
  });

  it('takes a deposit address of the Thunder slot as the recipient', async () => {
    const { chain, wallet } = await setup();
    chain.fundThunder(index1, 30_000n);
    await wallet.send('thunder', formatAddress(index3), 1_000n);
    expect(chain.thunderSubmits[0]).toContain(index3);
  });
});
