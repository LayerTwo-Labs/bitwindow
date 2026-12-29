import { create, fromBinary, toBinary } from '@bufbuild/protobuf';
import { timestampNow } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createClient, type Transport } from '@connectrpc/connect';
import { AuthService, type Session } from '@/gen/web/v1/auth_pb';
import { type UserDataItem, UserDataItemSchema } from '@/gen/web/v1/user_data_pb';
import { type VaultKey, VaultService, type Wallet as WalletRow } from '@/gen/web/v1/vault_pb';
import { WalletKind, WalletSeedSchema, type WalletView, WalletViewSchema } from '@/gen/web/v1/wallet_data_pb';
import { BrowserWallet } from '@/lib/wallet/browser-wallet';
import { equalBytes, own, toBase64Url, wipe } from '@/lib/wallet/bytes';
import {
  aad,
  type DeviceKeyStore,
  deriveKek,
  importKey,
  indexedDbDeviceKeys,
  newDeviceKey,
  open,
  randomKeyBytes,
  seal,
} from '@/lib/wallet/crypto';
import type { BrowserWalletApi } from '@/lib/wallet/types';
import { browserPasskeys, createPasskey, getPasskey, type Passkeys, passkeyPrf, type SignInMode } from '@/lib/wallet/webauthn';
import {
  coinshiftAddresses,
  loadWalletCore,
  mnemonicGenerate,
  mnemonicValidate,
  truthcoinAddresses,
  type WalletNetwork,
  walletViewFromSeed,
} from '@/lib/wallet-core';
import { walletGradientFromId } from '@/lib/wallet-gradient';

export interface VaultDeps {
  /** Transport to the web API. Use `webTransport` so the session cookie goes with each call. */
  transport: Transport;
  /** Default: navigator.credentials. */
  passkeys?: Passkeys;
  /** Default: IndexedDB. */
  deviceKeys?: DeviceKeyStore;
  /** The WebAuthn relying party id of the server. Unset means the page domain. */
  rpId?: string;
}

export interface NewWallet {
  name: string;
  network: WalletNetwork;
  /** Restore from these words. Unset makes 12 new words. */
  mnemonic?: string;
  passphrase?: string;
  /** Avatar gradient JSON. Unset or empty gives the gradient of the new wallet id. */
  gradientJson?: string;
}

/** A wallet of the vault, with its view opened. */
export interface VaultWallet {
  id: string;
  position: number;
  view: WalletView;
  /** The `WalletView` message bytes, as the wallet core takes them. */
  viewBytes: Uint8Array;
  watchOnly: boolean;
}

/** Opens the seed of a wallet for one use. Only the wallet signers get it. */
export interface SeedSource {
  /** Asks the passkey and gives the `WalletSeed` bytes to `use`. It overwrites them when `use` ends. */
  withSeed<T>(walletId: string, use: (walletSeed: Uint8Array) => T | Promise<T>): Promise<T>;
  /** Asks the passkey and adds the Truthcoin addresses to the view of a wallet made before them. */
  addTruthcoinAddresses(walletId: string): Promise<VaultWallet>;
  /** Asks the passkey and adds the Coinshift addresses to the view of a wallet. */
  addCoinshiftAddresses(walletId: string): Promise<VaultWallet>;
}

/** The Truthcoin addresses that a wallet view holds, from key index 0. */
export const truthcoinAddressCount = 1000;

/** The Coinshift addresses that a wallet view holds after its first Coinshift receive. */
export const coinshiftAddressCount = 1000;

export interface VaultUserData {
  id: string;
  /** Empty for data of the account. */
  walletId: string;
  item: UserDataItem;
}

const viewKeyKind = 'view_key';
const seedKeyKind = 'seed_key';

const vaultKeyAad = (credentialId: Uint8Array, kind: string) => aad('vault_keys', toBase64Url(credentialId), kind);
const walletAad = (walletId: string, kind: 'view' | 'seed') => aad('wallets', walletId, kind);
const userDataAad = (id: string, kind: number) => aad('user_data', id, String(kind));
const deviceAad = (accountId: string) => aad('sessions', accountId, viewKeyKind);

/** The `user_data.kind` of an item: its oneof field number. */
export function userDataKind(item: UserDataItem): number {
  const field = UserDataItemSchema.fields.find((f) => f.localName === item.item.case);
  if (field === undefined) {
    throw new Error('the user data item is empty');
  }
  return field.number;
}

function isUnauthenticated(err: unknown): boolean {
  return ConnectError.from(err).code === Code.Unauthenticated;
}

function clients(transport: Transport) {
  return { auth: createClient(AuthService, transport), vault: createClient(VaultService, transport) };
}

type Clients = ReturnType<typeof clients>;

interface Context {
  deps: VaultDeps;
  clients: Clients;
  passkeys: () => Passkeys;
  deviceKeys: DeviceKeyStore;
}

function context(deps: VaultDeps): Context {
  return {
    deps,
    clients: clients(deps.transport),
    passkeys: () => deps.passkeys ?? browserPasskeys(),
    deviceKeys: deps.deviceKeys ?? indexedDbDeviceKeys(),
  };
}

/** Registers a new passkey with both raw keys wrapped by its KEK. Returns the credential id. */
async function register(
  ctx: Context,
  credentialName: string,
  viewRaw: Uint8Array,
  seedRaw: Uint8Array,
): Promise<{ accountId: string; credentialId: Uint8Array }> {
  const begin = await ctx.clients.auth.beginRegistration({});
  const passkeys = ctx.passkeys();
  const made = await createPasskey(passkeys, begin.optionsJson);
  const prf = made.prfSecret ?? (await passkeyPrf(passkeys, made.credentialId, ctx.deps.rpId));
  let kek: CryptoKey;
  try {
    kek = await deriveKek(prf);
  } finally {
    wipe(prf);
  }
  const finish = await ctx.clients.auth.finishRegistration({
    credentialJson: made.credentialJson,
    wrappedViewKey: await seal(kek, viewRaw, vaultKeyAad(made.credentialId, viewKeyKind)),
    wrappedSeedKey: await seal(kek, seedRaw, vaultKeyAad(made.credentialId, seedKeyKind)),
    credentialName,
  });
  return { accountId: finish.accountId, credentialId: made.credentialId };
}

/** Wraps the view key with a new device key and stores it on the session. */
async function storeDeviceKey(ctx: Context, accountId: string, viewRaw: Uint8Array): Promise<void> {
  const deviceKey = await newDeviceKey();
  await ctx.clients.auth.setDeviceKey({ deviceWrappedViewKey: await seal(deviceKey, viewRaw, deviceAad(accountId)) });
  await ctx.deviceKeys.put(accountId, deviceKey);
}

export interface RevealedSeed {
  mnemonic: string;
  passphrase: string;
}

/** The opened vault of one account. Every method that needs the seed asks the passkey first. */
export interface Vault {
  readonly accountId: string;
  /** The passkey of this session. */
  readonly credentialId: Uint8Array;
  /** Reads and opens all rows of the account again. */
  refresh(): Promise<void>;
  wallets(): VaultWallet[];
  wallet(walletId: string): VaultWallet;
  /** Makes or restores a wallet. It asks the passkey, except for the first wallet right after the passkey prompt of the session. */
  createWallet(wallet: NewWallet): Promise<VaultWallet>;
  deleteWallet(walletId: string): Promise<void>;
  /** Scans and watches a wallet. Close it when done. */
  openWallet(walletId: string): Promise<BrowserWalletApi>;
  userData(walletId?: string): VaultUserData[];
  /** Inserts or replaces a user data row. Returns its id. */
  putUserData(item: UserDataItem, options?: { id?: string; walletId?: string }): Promise<string>;
  deleteUserData(id: string): Promise<void>;
  /** The BIP39 words and passphrase of a wallet. It asks the passkey. */
  revealSeed(walletId: string): Promise<RevealedSeed>;
  /** Adds the Truthcoin addresses to a wallet made before them. It asks the passkey. */
  addTruthcoinAddresses(walletId: string): Promise<VaultWallet>;
  /** Adds a new passkey to the account. It asks the current passkey, then makes the new one. */
  addPasskey(credentialName: string): Promise<void>;
  sessions(): Promise<Session[]>;
  /** Ends a session. The current session also loses its device key. */
  revokeSession(session: Session): Promise<void>;
  /** Ends the session and deletes the device key of this account. */
  signOut(): Promise<void>;
}

/** Makes an account with a new passkey. The account has no wallet until `createWallet`. */
export function createAccount(deps: VaultDeps, credentialName: string): Promise<Vault> {
  return PasskeyVault.createAccount(deps, credentialName);
}

/** Signs in with a discoverable passkey, on a new device or after a sign-out. */
export function signIn(deps: VaultDeps, mode: SignInMode = 'prompt'): Promise<Vault> {
  return PasskeyVault.signIn(deps, mode);
}

/** Opens the vault of the session cookie with the device key, with no prompt. Null when a sign-in is necessary. */
export function reopen(deps: VaultDeps): Promise<Vault | null> {
  return PasskeyVault.reopen(deps);
}

/**
 * The encrypted wallets and user data of one account, opened with the view key. No seed stays in it. The seed key
 * stays only while the account has no wallet, so that the first wallet needs no second passkey prompt.
 */
class PasskeyVault implements Vault, SeedSource {
  private firstWalletKey: CryptoKey | undefined;
  private walletRows: WalletRow[] = [];
  private openWallets: VaultWallet[] = [];
  private openUserData: VaultUserData[] = [];
  private vaultKeys: VaultKey[] = [];

  private constructor(
    private readonly ctx: Context,
    readonly accountId: string,
    /** The passkey of this session. Sends ask this passkey. */
    readonly credentialId: Uint8Array,
    private readonly viewKey: CryptoKey,
  ) {}

  static async createAccount(deps: VaultDeps, credentialName: string): Promise<PasskeyVault> {
    const ctx = context(deps);
    const viewRaw = randomKeyBytes();
    const seedRaw = randomKeyBytes();
    try {
      const { accountId, credentialId } = await register(ctx, credentialName, viewRaw, seedRaw);
      await storeDeviceKey(ctx, accountId, viewRaw);
      const vault = new PasskeyVault(ctx, accountId, credentialId, await importKey(own(viewRaw)));
      vault.firstWalletKey = await importKey(own(seedRaw));
      await vault.refresh();
      return vault;
    } finally {
      wipe(viewRaw);
      wipe(seedRaw);
    }
  }

  static async signIn(deps: VaultDeps, mode: SignInMode): Promise<PasskeyVault> {
    const ctx = context(deps);
    const begin = await ctx.clients.auth.beginLogin({});
    const got = await getPasskey(ctx.passkeys(), begin.optionsJson, mode);
    let kek: CryptoKey;
    try {
      kek = await deriveKek(got.prfSecret);
    } finally {
      wipe(got.prfSecret);
    }
    const finish = await ctx.clients.auth.finishLogin({ credentialJson: got.credentialJson });
    const viewRaw = await open(
      kek,
      finish.wrappedViewKey,
      vaultKeyAad(finish.credentialId, viewKeyKind),
      'vault_keys',
    );
    try {
      const session = await ctx.clients.auth.getSession({});
      await storeDeviceKey(ctx, session.accountId, viewRaw);
      const vault = new PasskeyVault(ctx, session.accountId, finish.credentialId, await importKey(own(viewRaw)));
      await vault.refresh();
      if (vault.wallets().length === 0) {
        vault.firstWalletKey = await importKey(
          await open(kek, vault.ownVaultKey().wrappedSeedKey, vaultKeyAad(finish.credentialId, seedKeyKind), 'vault_keys'),
        );
      }
      return vault;
    } finally {
      wipe(viewRaw);
    }
  }

  static async reopen(deps: VaultDeps): Promise<PasskeyVault | null> {
    const ctx = context(deps);
    let session: Awaited<ReturnType<typeof ctx.clients.auth.getSession>>;
    try {
      session = await ctx.clients.auth.getSession({});
    } catch (err) {
      if (isUnauthenticated(err)) {
        return null;
      }
      throw err;
    }
    if (session.deviceWrappedViewKey.length === 0) {
      return null;
    }
    const deviceKey = await ctx.deviceKeys.get(session.accountId);
    if (deviceKey === undefined) {
      return null;
    }
    const viewRaw = await open(deviceKey, session.deviceWrappedViewKey, deviceAad(session.accountId), 'sessions');
    const vault = new PasskeyVault(ctx, session.accountId, session.credentialId, await importKey(viewRaw));
    await vault.refresh();
    return vault;
  }

  async refresh(): Promise<void> {
    const res = await this.ctx.clients.vault.getVault({});
    const wallets: VaultWallet[] = [];
    for (const row of res.wallets) {
      const viewBytes = await open(this.viewKey, row.viewCiphertext, walletAad(row.id, 'view'), 'wallets');
      wallets.push({
        id: row.id,
        position: row.position,
        view: fromBinary(WalletViewSchema, viewBytes),
        viewBytes,
        watchOnly: row.seedCiphertext.length === 0,
      });
    }
    const userData: VaultUserData[] = [];
    for (const row of res.userData) {
      const plain = await open(this.viewKey, row.ciphertext, userDataAad(row.id, row.kind), 'user_data');
      userData.push({ id: row.id, walletId: row.walletId, item: fromBinary(UserDataItemSchema, plain) });
    }
    this.walletRows = res.wallets;
    this.vaultKeys = res.vaultKeys;
    this.openWallets = wallets.sort((a, b) => a.position - b.position);
    this.openUserData = userData;
  }

  wallets(): VaultWallet[] {
    return this.openWallets;
  }

  wallet(walletId: string): VaultWallet {
    const wallet = this.openWallets.find((w) => w.id === walletId);
    if (wallet === undefined) {
      throw new Error(`no wallet ${walletId} in the vault`);
    }
    return wallet;
  }

  async createWallet(wallet: NewWallet): Promise<VaultWallet> {
    const id = await this.putWallet(wallet, this.firstWalletKey ?? (await this.seedKey()));
    this.firstWalletKey = undefined;
    await this.refresh();
    return this.wallet(id);
  }

  openWallet(walletId: string): Promise<BrowserWalletApi> {
    return BrowserWallet.open({
      seeds: this,
      wallet: this.wallet(walletId),
      transport: this.ctx.deps.transport,
      revealHolds: () =>
        this.userData(walletId).flatMap(({ item: { item } }) =>
          item.case === 'truthcoinBallot' && item.value.revealTx.length > 0 && item.value.revealTxid.length === 0
            ? [{ sealTxid: item.value.sealTxid, voterKeyIndex: item.value.voterKeyIndex }]
            : [],
        ),
    });
  }

  async deleteWallet(walletId: string): Promise<void> {
    await this.ctx.clients.vault.deleteWallet({ id: walletId });
    await this.refresh();
  }

  /** User data of one wallet, or of the account when `walletId` is empty. */
  userData(walletId = ''): VaultUserData[] {
    return this.openUserData.filter((d) => d.walletId === walletId);
  }

  async putUserData(item: UserDataItem, options: { id?: string; walletId?: string } = {}): Promise<string> {
    const id = options.id ?? crypto.randomUUID();
    const kind = userDataKind(item);
    const ciphertext = await seal(this.viewKey, toBinary(UserDataItemSchema, item), userDataAad(id, kind));
    await this.ctx.clients.vault.putUserData({ id, walletId: options.walletId ?? '', kind, ciphertext });
    await this.refresh();
    return id;
  }

  async deleteUserData(id: string): Promise<void> {
    await this.ctx.clients.vault.deleteUserData({ id });
    await this.refresh();
  }

  async revealSeed(walletId: string): Promise<RevealedSeed> {
    return this.withSeed(walletId, (seed) => {
      const { mnemonic, passphrase } = fromBinary(WalletSeedSchema, seed);
      return { mnemonic, passphrase };
    });
  }

  async withSeed<T>(walletId: string, use: (walletSeed: Uint8Array) => T | Promise<T>): Promise<T> {
    const row = this.walletRows.find((w) => w.id === walletId);
    if (row === undefined) {
      throw new Error(`no wallet ${walletId} in the vault`);
    }
    if (row.seedCiphertext.length === 0) {
      throw new Error('a watch-only wallet has no seed');
    }
    const seedKey = await this.seedKey();
    const seed = await open(seedKey, row.seedCiphertext, walletAad(walletId, 'seed'), 'wallets');
    try {
      return await use(seed);
    } finally {
      wipe(seed);
    }
  }

  addTruthcoinAddresses(walletId: string): Promise<VaultWallet> {
    return this.addViewAddresses(walletId, 'truthcoinAddresses', (seed) => truthcoinAddresses(seed, 0, truthcoinAddressCount));
  }

  addCoinshiftAddresses(walletId: string): Promise<VaultWallet> {
    return this.addViewAddresses(walletId, 'coinshiftAddresses', (seed) => coinshiftAddresses(seed, 0, coinshiftAddressCount));
  }

  /** Derives the `field` addresses of a wallet view that has none, and stores the view. */
  private async addViewAddresses(
    walletId: string,
    field: 'truthcoinAddresses' | 'coinshiftAddresses',
    derive: (walletSeed: Uint8Array) => Uint8Array[],
  ): Promise<VaultWallet> {
    const row = this.walletRows.find((w) => w.id === walletId);
    if (row === undefined) {
      throw new Error(`no wallet ${walletId} in the vault`);
    }
    const view = this.wallet(walletId).view;
    if (view[field].length === 0) {
      await loadWalletCore();
      view[field] = await this.withSeed(walletId, derive);
      await this.ctx.clients.vault.putWallet({
        id: walletId,
        position: row.position,
        viewCiphertext: await seal(this.viewKey, toBinary(WalletViewSchema, view), walletAad(walletId, 'view')),
        seedCiphertext: row.seedCiphertext,
      });
      await this.refresh();
    }
    return this.wallet(walletId);
  }

  async addPasskey(credentialName: string): Promise<void> {
    const kek = await this.kek();
    const row = this.ownVaultKey();
    const viewRaw = await open(kek, row.wrappedViewKey, vaultKeyAad(this.credentialId, viewKeyKind), 'vault_keys');
    try {
      const seedRaw = await open(kek, row.wrappedSeedKey, vaultKeyAad(this.credentialId, seedKeyKind), 'vault_keys');
      try {
        await register(this.ctx, credentialName, viewRaw, seedRaw);
      } finally {
        wipe(seedRaw);
      }
    } finally {
      wipe(viewRaw);
    }
    await this.refresh();
  }

  async sessions(): Promise<Session[]> {
    return (await this.ctx.clients.auth.listSessions({})).sessions;
  }

  async revokeSession(session: Session): Promise<void> {
    if (session.current) {
      await this.signOut();
      return;
    }
    await this.ctx.clients.auth.revokeSession({ idHash: session.idHash });
  }

  async signOut(): Promise<void> {
    await this.ctx.clients.auth.logout({});
    await this.ctx.deviceKeys.delete(this.accountId);
  }

  private ownVaultKey(): VaultKey {
    const row = this.vaultKeys.find((k) => equalBytes(k.credentialId, this.credentialId));
    if (row === undefined) {
      throw new Error('the vault has no keys for the passkey of this session');
    }
    return row;
  }

  private async kek(): Promise<CryptoKey> {
    const prf = await passkeyPrf(this.ctx.passkeys(), this.credentialId, this.ctx.deps.rpId);
    try {
      return await deriveKek(prf);
    } finally {
      wipe(prf);
    }
  }

  private async seedKey(): Promise<CryptoKey> {
    const kek = await this.kek();
    const raw = await open(kek, this.ownVaultKey().wrappedSeedKey, vaultKeyAad(this.credentialId, seedKeyKind), 'vault_keys');
    return importKey(raw);
  }

  private async putWallet(wallet: NewWallet, seedKey: CryptoKey): Promise<string> {
    await loadWalletCore();
    const passphrase = wallet.passphrase ?? '';
    const mnemonic = wallet.mnemonic ?? mnemonicGenerate(12);
    mnemonicValidate(mnemonic);
    const view = fromBinary(WalletViewSchema, walletViewFromSeed(mnemonic, passphrase, wallet.network));
    const id = crypto.randomUUID();
    view.name = wallet.name;
    view.kind = WalletKind.KEYS;
    view.createdAt = timestampNow();
    view.gradientJson = wallet.gradientJson || JSON.stringify(walletGradientFromId(id));
    const seed = toBinary(WalletSeedSchema, create(WalletSeedSchema, { mnemonic, passphrase }));
    try {
      view.truthcoinAddresses = truthcoinAddresses(seed, 0, truthcoinAddressCount);
      await this.ctx.clients.vault.putWallet({
        id,
        position: this.openWallets.reduce((max, w) => Math.max(max, w.position + 1), 0),
        viewCiphertext: await seal(this.viewKey, toBinary(WalletViewSchema, view), walletAad(id, 'view')),
        seedCiphertext: await seal(seedKey, seed, walletAad(id, 'seed')),
      });
    } finally {
      wipe(seed);
    }
    return id;
  }
}
