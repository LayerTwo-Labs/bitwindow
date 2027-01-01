import { idbStore, request } from '@/lib/wallet/crypto';

/** The approval of the user for one site and one wallet. It stays in this browser. */
export interface Grant {
  origin: string;
  walletId: string;
  /** Access names: "l1" and lowercase sidechain titles. A chain can be inactive at this time. */
  chains: string[];
  /** The x-only site key, in hex. */
  identityKey: string;
  /** Unix milliseconds. */
  createdAt: number;
}

export interface GrantStore {
  get(walletId: string, origin: string): Promise<Grant | undefined>;
  put(grant: Grant): Promise<void>;
  delete(walletId: string, origin: string): Promise<void>;
  list(walletId: string): Promise<Grant[]>;
}

/** Grants in IndexedDB, keyed by wallet and site origin. */
export function indexedDbGrants(dbName = 'bitwindow-connect', factory?: IDBFactory): GrantStore {
  const store = idbStore(dbName, 'grants', factory);
  return {
    get: async (walletId, origin) => (await request((await store('readonly')).get([walletId, origin]))) as Grant | undefined,
    put: async (grant) => {
      await request((await store('readwrite')).put(grant, [grant.walletId, grant.origin]));
    },
    delete: async (walletId, origin) => {
      await request((await store('readwrite')).delete([walletId, origin]));
    },
    list: async (walletId) => ((await request((await store('readonly')).getAll())) as Grant[]).filter((g) => g.walletId === walletId),
  };
}
