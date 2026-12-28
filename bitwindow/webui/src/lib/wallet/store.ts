import { generateMnemonic, mnemonicToSeed, validateMnemonic } from '@scure/bip39';
import { wordlist } from '@scure/bip39/wordlists/english.js';
import { BrowserWallet, type BrowserWalletDeps } from '@/lib/wallet/browser-wallet';
import { Bip84Account } from '@/lib/wallet/keys';
import { type PendingThunderStore, type PendingThunderTx, ThunderAccount } from '@/lib/wallet/thunder';
import type { WalletNetwork } from '@/lib/wallet/network';
import type { BrowserWalletStore, Wallet } from '@/lib/wallet/types';
import { open, type SealedSecret, seal } from '@/lib/wallet/vault';

export const databaseName = 'bitwindow-wallet';
const vaultStore = 'vault';
const pendingStore = 'thunder-pending';
const seedKey = 'seed';

function request<T>(req: IDBRequest<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

function openDatabase(idb: IDBFactory): Promise<IDBDatabase> {
  const req = idb.open(databaseName, 2);
  req.onupgradeneeded = () => {
    for (const name of [vaultStore, pendingStore]) {
      if (!req.result.objectStoreNames.contains(name)) {
        req.result.createObjectStore(name);
      }
    }
  };
  return request(req);
}

async function withStore<T>(
  idb: IDBFactory,
  objectStore: string,
  mode: IDBTransactionMode,
  run: (store: IDBObjectStore) => IDBRequest<T>,
): Promise<T> {
  const db = await openDatabase(idb);
  try {
    const tx = db.transaction(objectStore, mode);
    const done = new Promise<void>((resolve, reject) => {
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
      tx.onabort = () => reject(tx.error);
    });
    const result = await request(run(tx.objectStore(objectStore)));
    await done;
    return result;
  } finally {
    db.close();
  }
}

export type StoreOptions = BrowserWalletDeps & {
  network: WalletNetwork;
  /** The IndexedDB of the page. Tests give another one. */
  idb?: IDBFactory;
  /** PBKDF2 iterations for a new seal. Tests give fewer. */
  iterations?: number;
};

/**
 * A BrowserWalletStore that keeps the mnemonic sealed with the password in IndexedDB, and nowhere else.
 * The pending Thunder transactions of the wallet are in the same database.
 */
export function createBrowserWalletStore(options: StoreOptions): BrowserWalletStore {
  const { network, source, activeSlots, iterations } = options;
  const idb = options.idb ?? globalThis.indexedDB;
  let unlocked: BrowserWallet | null = null;
  let generation = 0;

  const lockAll = () => {
    generation++;
    unlocked?.lock();
    unlocked = null;
  };

  const read = () => withStore<SealedSecret | undefined>(idb, vaultStore, 'readonly', (s) => s.get(seedKey));
  const thunderPending: PendingThunderStore = {
    list: () => withStore<PendingThunderTx[]>(idb, pendingStore, 'readonly', (s) => s.getAll()),
    put: async (tx) => {
      await withStore(idb, pendingStore, 'readwrite', (s) => s.put(tx, tx.txid));
    },
    delete: async (txid) => {
      await withStore(idb, pendingStore, 'readwrite', (s) => s.delete(txid));
    },
  };

  const save = async (mnemonic: string, password: string) => {
    if (await read()) {
      throw new Error('a wallet exists in this browser, wipe it first');
    }
    const sealed = await seal(mnemonic, password, iterations);
    await withStore(idb, vaultStore, 'readwrite', (s) => s.add(sealed, seedKey));
  };

  const mnemonicOf = async (password: string) => {
    const sealed = await read();
    if (!sealed) {
      throw new Error('no wallet exists in this browser');
    }
    return open(sealed, password);
  };

  return {
    exists: async () => (await read()) !== undefined,
    create: async (password) => {
      const mnemonic = generateMnemonic(wordlist, 128);
      await save(mnemonic, password);
      return { mnemonic };
    },
    restore: async (mnemonic, password) => {
      const words = mnemonic.trim().toLowerCase().split(/\s+/).join(' ');
      if (!validateMnemonic(words, wordlist)) {
        throw new Error('the recovery phrase is not a valid BIP39 mnemonic');
      }
      await save(words, password);
    },
    unlock: async (password): Promise<Wallet> => {
      lockAll();
      const mine = generation;
      const seed = await mnemonicToSeed(await mnemonicOf(password));
      const account = Bip84Account.fromSeed(seed, network);
      const thunder = new ThunderAccount(seed);
      if (mine !== generation) {
        account.wipe();
        thunder.wipe();
        throw new Error('the wallet was locked during unlock');
      }
      unlocked = new BrowserWallet(account, thunder, { source, activeSlots }, thunderPending);
      return unlocked;
    },
    lock: lockAll,
    exportMnemonic: mnemonicOf,
    wipe: async () => {
      lockAll();
      await withStore(idb, pendingStore, 'readwrite', (s) => s.clear());
      await withStore(idb, vaultStore, 'readwrite', (s) => s.delete(seedKey));
    },
  };
}
