import { own, wipe } from '@/lib/wallet/bytes';

const encoder = new TextEncoder();
const nonceBytes = 12;

/** The PRF eval input of every passkey: SHA-256("bitwindow-web/prf/v1"). */
export async function prfInput(): Promise<Uint8Array<ArrayBuffer>> {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', encoder.encode('bitwindow-web/prf/v1')));
}

/** A ciphertext that does not open with this key and AAD. */
export class DecryptError extends Error {
  constructor(readonly table: string) {
    super(`a ${table} ciphertext does not open`);
    this.name = 'DecryptError';
  }
}

/** The AAD of one ciphertext: "bitwindow-web/v1|" + table + "|" + row id + "|" + kind. */
export function aad(table: string, rowId: string, kind: string): Uint8Array<ArrayBuffer> {
  return encoder.encode(`bitwindow-web/v1|${table}|${rowId}|${kind}`);
}

/** The KEK of a passkey: HKDF-SHA256(PRF secret, salt = empty, info = "bitwindow-web/kek/v1"). */
export async function deriveKek(prfSecret: Uint8Array): Promise<CryptoKey> {
  const material = await crypto.subtle.importKey('raw', own(prfSecret), 'HKDF', false, ['deriveKey']);
  return crypto.subtle.deriveKey(
    { name: 'HKDF', hash: 'SHA-256', salt: new Uint8Array(0), info: encoder.encode('bitwindow-web/kek/v1') },
    material,
    { name: 'AES-GCM', length: 256 },
    false,
    ['encrypt', 'decrypt'],
  );
}

/** 32 random bytes for a new view key or seed key. */
export function randomKeyBytes(): Uint8Array<ArrayBuffer> {
  return crypto.getRandomValues(new Uint8Array(32));
}

/** A non-extractable AES-256-GCM key from raw bytes. It wipes the bytes. */
export async function importKey(raw: Uint8Array<ArrayBuffer>): Promise<CryptoKey> {
  try {
    return await crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['encrypt', 'decrypt']);
  } finally {
    wipe(raw);
  }
}

/** A new non-extractable device key. */
export function newDeviceKey(): Promise<CryptoKey> {
  return crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
}

/** nonce(12) || AES-256-GCM(plaintext). */
export async function seal(
  key: CryptoKey,
  plaintext: Uint8Array,
  additionalData: Uint8Array<ArrayBuffer>,
): Promise<Uint8Array<ArrayBuffer>> {
  const nonce = crypto.getRandomValues(new Uint8Array(nonceBytes));
  const sealed = new Uint8Array(
    await crypto.subtle.encrypt({ name: 'AES-GCM', iv: nonce, additionalData }, key, own(plaintext)),
  );
  const out = new Uint8Array(nonceBytes + sealed.length);
  out.set(nonce);
  out.set(sealed, nonceBytes);
  return out;
}

/** Opens a `seal` ciphertext. The caller wipes the plaintext when it holds a secret. */
export async function open(
  key: CryptoKey,
  ciphertext: Uint8Array,
  additionalData: Uint8Array<ArrayBuffer>,
  table: string,
): Promise<Uint8Array<ArrayBuffer>> {
  if (ciphertext.length <= nonceBytes) {
    throw new DecryptError(table);
  }
  try {
    return new Uint8Array(
      await crypto.subtle.decrypt(
        { name: 'AES-GCM', iv: own(ciphertext.subarray(0, nonceBytes)), additionalData },
        key,
        own(ciphertext.subarray(nonceBytes)),
      ),
    );
  } catch {
    throw new DecryptError(table);
  }
}

/** Where the browser keeps the device key of each account. */
export interface DeviceKeyStore {
  get(accountId: string): Promise<CryptoKey | undefined>;
  put(accountId: string, key: CryptoKey): Promise<void>;
  delete(accountId: string): Promise<void>;
}

/** The result of an IndexedDB request. */
export function request<T>(req: IDBRequest<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

/** One object store of an IndexedDB database. `factory` defaults to the global `indexedDB` at first use. */
export function idbStore(dbName: string, storeName: string, factory?: IDBFactory) {
  let db: Promise<IDBDatabase> | undefined;
  const openDb = () => {
    db ??= new Promise((resolve, reject) => {
      const req = (factory ?? indexedDB).open(dbName, 1);
      req.onupgradeneeded = () => req.result.createObjectStore(storeName);
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => {
        db = undefined;
        reject(req.error);
      };
    });
    return db;
  };
  return async (mode: IDBTransactionMode) => (await openDb()).transaction(storeName, mode).objectStore(storeName);
}

/** Device keys in IndexedDB. A CryptoKey stays non-extractable there. */
export function indexedDbDeviceKeys(dbName = 'bitwindow-web', factory?: IDBFactory): DeviceKeyStore {
  const store = idbStore(dbName, 'device-keys', factory);
  return {
    get: async (accountId) => (await request((await store('readonly')).get(accountId))) as CryptoKey | undefined,
    put: async (accountId, key) => {
      await request((await store('readwrite')).put(key, accountId));
    },
    delete: async (accountId) => {
      await request((await store('readwrite')).delete(accountId));
    },
  };
}

/** BitNames chat signing keys of one wallet, sealed with the device key. */
export interface SealedChatKeys {
  ciphertext: Uint8Array;
  /** Unix milliseconds. */
  expiresAt: number;
}

/** Where the browser keeps the sealed chat signing keys of each wallet. */
export interface ChatKeyStore {
  get(accountId: string, walletId: string): Promise<SealedChatKeys | undefined>;
  put(accountId: string, walletId: string, keys: SealedChatKeys): Promise<void>;
  delete(accountId: string, walletId: string): Promise<void>;
  /** Deletes the keys of every wallet of the account. */
  deleteAccount(accountId: string): Promise<void>;
}

/** Chat signing keys in IndexedDB. */
export function indexedDbChatKeys(dbName = 'bitwindow-web-chat-keys', factory?: IDBFactory): ChatKeyStore {
  const store = idbStore(dbName, 'chat-keys', factory);
  return {
    get: async (accountId, walletId) =>
      (await request((await store('readonly')).get([accountId, walletId]))) as SealedChatKeys | undefined,
    put: async (accountId, walletId, keys) => {
      await request((await store('readwrite')).put(keys, [accountId, walletId]));
    },
    delete: async (accountId, walletId) => {
      await request((await store('readwrite')).delete([accountId, walletId]));
    },
    deleteAccount: async (accountId) => {
      const s = await store('readwrite');
      const keys = (await request(s.getAllKeys())) as [string, string][];
      await Promise.all(keys.filter(([a]) => a === accountId).map((k) => request(s.delete(k))));
    },
  };
}
