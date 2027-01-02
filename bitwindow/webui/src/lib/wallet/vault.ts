import { create, fromBinary, toBinary } from '@bufbuild/protobuf';
import { timestampNow } from '@bufbuild/protobuf/wkt';
import { type CallOptions, Code, ConnectError, createClient, type Transport } from '@connectrpc/connect';
import { AuthService, type Session } from '@/gen/web/v1/auth_pb';
import { ChallengeService } from '@/gen/web/v1/challenge_pb';
import { type Passkey, PasskeyService } from '@/gen/web/v1/passkey_pb';
import { type UserDataItem, UserDataItemSchema } from '@/gen/web/v1/user_data_pb';
import { type VaultKey, VaultService, type Wallet as WalletRow } from '@/gen/web/v1/vault_pb';
import { WalletKind, WalletSeedSchema, type WalletView, WalletViewSchema } from '@/gen/web/v1/wallet_data_pb';
import { recoveredSiteRecords, recoverSites } from '@/lib/connect/recovery';
import { siteAllocationKey, siteRecords } from '@/lib/connect/site-addresses';
import { type AccountPow, accountChallenge, proofHeader } from '@/lib/wallet/account-pow';
import { vaultClaims, vaultSent } from '@/lib/wallet/browser-bitnames';
import { BrowserWallet } from '@/lib/wallet/browser-wallet';
import { equalBytes, own, toBase64Url, wipe } from '@/lib/wallet/bytes';
import {
  aad,
  type ChatKeyStore,
  type DeviceKeyStore,
  deriveKek,
  importKey,
  indexedDbChatKeys,
  indexedDbDeviceKeys,
  newDeviceKey,
  open,
  randomKeyBytes,
  seal,
} from '@/lib/wallet/crypto';
import type { BrowserWalletApi } from '@/lib/wallet/types';
import {
  browserPasskeys,
  browserRemovePasskey,
  createPasskey,
  getPasskey,
  type Passkeys,
  passkeyPrf,
  type RemovePasskey,
  type SignInMode,
} from '@/lib/wallet/webauthn';
import {
  type BitNamesSigningKey,
  bitnamesAddresses,
  bitnamesEncryptionSecrets,
  bitnamesSigningKeys,
  coinshiftAddresses,
  loadWalletCore,
  mnemonicGenerate,
  mnemonicValidate,
  solanaAddress,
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
  /** Default: IndexedDB. */
  chatKeys?: ChatKeyStore;
  /** Unix milliseconds. Default: Date.now. */
  now?: () => number;
  /** The WebAuthn relying party id of the server. Unset means the page domain. */
  rpId?: string;
  /** Default: the Signal API of the browser, if it has one. */
  removePasskey?: RemovePasskey;
}

export interface NewWallet {
  name: string;
  network: WalletNetwork;
  /** Restore from these words. Unset makes 12 new words. */
  mnemonic?: string;
  passphrase?: string;
  /** The seed can have payments already. The wallet finds its payment accounts, except on regtest. */
  imported?: boolean;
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
  /** Asks the passkey and adds the Solana address to the view of a wallet made before it. */
  addSolanaAddress(walletId: string): Promise<VaultWallet>;
  /** Asks the passkey and adds the BitNames addresses and message decrypt keys to the view of a wallet. */
  addBitnamesAddresses(walletId: string): Promise<VaultWallet>;
  /**
   * Gives the BitNames signing keys of `need` to `use`. It asks the passkey only when this device holds no keys of the
   * wallet that cover `need` and are younger than 24 hours. A prompt derives the keys of `need` and `derive`.
   */
  withChatKeys<T>(
    walletId: string,
    keys: { need: number[]; derive: number[] },
    use: (signingKeys: BitNamesSigningKey[]) => T | Promise<T>,
  ): Promise<T>;
}

/** How long chat signing keys stay on the device after the passkey prompt. */
export const chatKeyLifetimeMs = 24 * 60 * 60 * 1000;

/** The Truthcoin addresses that a wallet view holds, from key index 0. */
export const truthcoinAddressCount = 1000;

/** The Coinshift addresses that a wallet view holds after its first Coinshift receive. */
export const coinshiftAddressCount = 1000;

/** The BitNames addresses that a wallet view holds after its first BitNames receive. */
export const bitnamesAddressCount = 1000;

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
const chatKeysAad = (walletId: string, expiresAt: number) => aad('chat_keys', walletId, String(expiresAt));

const chatKeyBytes = 32;

/** key index (u32 BE) || key (32), for each key. */
function encodeChatKeys(keys: BitNamesSigningKey[]): Uint8Array {
  const out = new Uint8Array(keys.length * (4 + chatKeyBytes));
  const view = new DataView(out.buffer);
  keys.forEach((k, i) => {
    view.setUint32(i * (4 + chatKeyBytes), k.keyIndex);
    out.set(k.key, i * (4 + chatKeyBytes) + 4);
  });
  return out;
}

function decodeChatKeys(raw: Uint8Array): BitNamesSigningKey[] {
  const view = new DataView(raw.buffer, raw.byteOffset, raw.byteLength);
  const keys: BitNamesSigningKey[] = [];
  for (let at = 0; at + 4 + chatKeyBytes <= raw.length; at += 4 + chatKeyBytes) {
    keys.push({ keyIndex: view.getUint32(at), key: raw.slice(at + 4, at + 4 + chatKeyBytes) });
  }
  return keys;
}

/** The `user_data.kind` of an item: its oneof field number. */
export function userDataKind(item: UserDataItem): number {
  const field = UserDataItemSchema.fields.find((f) => f.localName === item.item.case);
  if (field === undefined) {
    throw new Error('the user data item is empty');
  }
  return field.number;
}

/** The message of FinishLogin for a passkey that no account holds. */
export const noAccountMessage = 'no account uses this passkey';

/** The picked passkey opens no account, because its setup did not finish or the account removed it. */
export class PasskeyNoAccount extends Error {
  /** Asks the password manager to remove this passkey. Unset when the browser cannot. */
  readonly remove?: () => Promise<void>;

  constructor(remove?: () => Promise<void>) {
    super(noAccountMessage);
    this.name = 'PasskeyNoAccount';
    this.remove = remove;
  }
}

function isUnauthenticated(err: unknown): boolean {
  return ConnectError.from(err).code === Code.Unauthenticated;
}

function clients(transport: Transport) {
  return {
    auth: createClient(AuthService, transport),
    challenge: createClient(ChallengeService, transport),
    passkey: createClient(PasskeyService, transport),
    vault: createClient(VaultService, transport),
  };
}

/** The header that carries the token of FinishStepUp on a call that changes keys or wallets. */
export const stepUpHeader = 'Bw-Step-Up';

function stepUpOptions(token: string) {
  return { headers: { [stepUpHeader]: token } };
}

/** One user-verified passkey prompt: a token for one call, and the KEK of the passkey that answered. */
interface StepUp {
  token: string;
  credentialId: Uint8Array;
  kek: CryptoKey;
}

type Clients = ReturnType<typeof clients>;

interface Context {
  deps: VaultDeps;
  clients: Clients;
  passkeys: () => Passkeys;
  deviceKeys: DeviceKeyStore;
  chatKeys: ChatKeyStore;
  now: () => number;
}

function context(deps: VaultDeps): Context {
  return {
    deps,
    clients: clients(deps.transport),
    passkeys: () => deps.passkeys ?? browserPasskeys(),
    deviceKeys: deps.deviceKeys ?? indexedDbDeviceKeys(),
    chatKeys: deps.chatKeys ?? indexedDbChatKeys(),
    now: deps.now ?? Date.now,
  };
}

/** Registers a new passkey with both raw keys wrapped by its KEK. Returns the credential id. `begin` carries the step-up or the proof header. */
async function register(
  ctx: Context,
  credentialName: string,
  viewRaw: Uint8Array,
  seedRaw: Uint8Array,
  begin: CallOptions,
): Promise<{ accountId: string; credentialId: Uint8Array }> {
  const options = (await ctx.clients.auth.beginRegistration({}, begin)).optionsJson;
  const passkeys = ctx.passkeys();
  const made = await createPasskey(passkeys, options);
  const prf = made.prfSecret ?? (await passkeyPrf(passkeys, made.credentialId, ctx.deps.rpId, made.transports));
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
  /** Deletes a wallet. It asks the passkey. */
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
  listPasskeys(): Promise<Passkey[]>;
  /** Removes a passkey, its keys and its sessions. It asks the passkey. The server refuses the last passkey. */
  deletePasskey(credentialId: Uint8Array): Promise<void>;
  sessions(): Promise<Session[]>;
  /** Ends a session. The current session also loses its device key. */
  revokeSession(session: Session): Promise<void>;
  /** Ends the session and deletes the device key of this account. */
  signOut(): Promise<void>;
}

/** A solved account challenge: the value of the proof header, for one new account. */
export interface AccountProof {
  proof: string;
  /** Unix milliseconds. */
  expiresAt: number;
}

/** Gets an account challenge from the server and solves it with `pow`. */
export async function accountProof(deps: VaultDeps, pow: AccountPow): Promise<AccountProof> {
  const { challenge } = await clients(deps.transport).challenge.getChallenge({});
  if (challenge === undefined) {
    throw new Error('the server sent no account challenge');
  }
  const counter = await pow(accountChallenge(challenge));
  return {
    proof: `${challenge.token}.${counter}`,
    expiresAt: challenge.expiresAt ? Number(challenge.expiresAt.seconds) * 1000 : 0,
  };
}

/** Makes an account with a new passkey and a solved account challenge. The account has no wallet until `createWallet`. */
export function createAccount(deps: VaultDeps, credentialName: string, proof: string): Promise<Vault> {
  return PasskeyVault.createAccount(deps, credentialName, proof);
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
  private watchesSites = false;
  private readonly refreshListeners = new Set<() => void>();

  private constructor(
    private readonly ctx: Context,
    readonly accountId: string,
    /** The passkey of this session. Sends ask this passkey. */
    readonly credentialId: Uint8Array,
    private readonly viewKey: CryptoKey,
  ) {}

  static async createAccount(deps: VaultDeps, credentialName: string, proof: string): Promise<PasskeyVault> {
    const ctx = context(deps);
    const viewRaw = randomKeyBytes();
    const seedRaw = randomKeyBytes();
    try {
      const { accountId, credentialId } = await register(ctx, credentialName, viewRaw, seedRaw, {
        headers: { [proofHeader]: proof },
      });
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
    const finish = await ctx.clients.auth.finishLogin({ credentialJson: got.credentialJson }).catch((err: unknown) => {
      const e = ConnectError.from(err);
      if (e.code !== Code.NotFound || e.rawMessage !== noAccountMessage) {
        throw err;
      }
      const remove = ctx.deps.removePasskey ?? browserRemovePasskey();
      const rpId = ctx.deps.rpId ?? globalThis.location?.hostname;
      throw new PasskeyNoAccount(remove && rpId ? () => remove(got.credentialId, rpId) : undefined);
    });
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
    await vault.deleteExpiredChatKeys();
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
    for (const listener of this.refreshListeners) {
      listener();
    }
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
    const id = await this.putWallet(wallet, this.firstWalletKey ?? (await this.seedKey(await this.kek(), this.credentialId)));
    this.firstWalletKey = undefined;
    await this.refresh();
    return this.wallet(id);
  }

  openWallet(walletId: string): Promise<BrowserWalletApi> {
    if (!this.watchesSites) {
      this.watchesSites = true;
      globalThis.addEventListener?.('storage', (e) => {
        if (e.key === siteAllocationKey) {
          void this.refresh();
        }
      });
    }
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
      claims: vaultClaims(this, walletId),
      sent: vaultSent(this, walletId),
      sites: () => [...siteRecords(this, walletId), ...recoveredSiteRecords(this.wallet(walletId).view)],
      onRefresh: (listener) => {
        this.refreshListeners.add(listener);
        return () => this.refreshListeners.delete(listener);
      },
    });
  }

  async deleteWallet(walletId: string): Promise<void> {
    const { token } = await this.stepUp();
    await this.ctx.chatKeys.delete(this.accountId, walletId);
    await this.ctx.clients.vault.deleteWallet({ id: walletId }, stepUpOptions(token));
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
    this.seedRow(walletId);
    return this.openSeed(walletId, await this.seedKey(await this.kek(), this.credentialId), use);
  }

  /** Like `withSeed`, and the same prompt gives a step-up token for one call. */
  private async withSeedStepUp<T>(
    walletId: string,
    use: (walletSeed: Uint8Array) => T | Promise<T>,
  ): Promise<{ value: T; token: string }> {
    this.seedRow(walletId);
    const { token, credentialId, kek } = await this.stepUp();
    return { value: await this.openSeed(walletId, await this.seedKey(kek, credentialId), use), token };
  }

  private seedRow(walletId: string): WalletRow {
    const row = this.walletRows.find((w) => w.id === walletId);
    if (row === undefined) {
      throw new Error(`no wallet ${walletId} in the vault`);
    }
    if (row.seedCiphertext.length === 0) {
      throw new Error('a watch-only wallet has no seed');
    }
    return row;
  }

  private async openSeed<T>(walletId: string, seedKey: CryptoKey, use: (walletSeed: Uint8Array) => T | Promise<T>): Promise<T> {
    const row = this.seedRow(walletId);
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

  async addSolanaAddress(walletId: string): Promise<VaultWallet> {
    const view = this.wallet(walletId).view;
    if (view.solanaAddress.length > 0) {
      return this.wallet(walletId);
    }
    await loadWalletCore();
    const { value, token } = await this.withSeedStepUp(walletId, solanaAddress);
    view.solanaAddress = value;
    return this.putView(walletId, view, token);
  }

  async addBitnamesAddresses(walletId: string): Promise<VaultWallet> {
    const view = this.wallet(walletId).view;
    if (view.bitnamesAddresses.length > 0 && view.bitnamesMessageKeys.length > 0) {
      return this.wallet(walletId);
    }
    await loadWalletCore();
    const { value, token } = await this.withSeedStepUp(walletId, (seed) => ({
      addresses: bitnamesAddresses(seed, 0, bitnamesAddressCount),
      messageKeys: bitnamesEncryptionSecrets(seed, 0, bitnamesAddressCount),
    }));
    view.bitnamesAddresses = value.addresses;
    view.bitnamesMessageKeys = value.messageKeys;
    return this.putView(walletId, view, token);
  }

  async withChatKeys<T>(
    walletId: string,
    keys: { need: number[]; derive: number[] },
    use: (signingKeys: BitNamesSigningKey[]) => T | Promise<T>,
  ): Promise<T> {
    const deviceKey = await this.ctx.deviceKeys.get(this.accountId);
    if (deviceKey === undefined) {
      throw new Error('this device has no device key for the account');
    }
    let signingKeys = await this.storedChatKeys(walletId, deviceKey);
    if (signingKeys === undefined || !keys.need.every((i) => signingKeys?.some((k) => k.keyIndex === i))) {
      await loadWalletCore();
      const indexes = [...new Set([...keys.need, ...keys.derive])];
      signingKeys = await this.withSeed(walletId, (seed) => bitnamesSigningKeys(seed, indexes));
      const expiresAt = this.ctx.now() + chatKeyLifetimeMs;
      const raw = encodeChatKeys(signingKeys);
      try {
        const ciphertext = await seal(deviceKey, raw, chatKeysAad(walletId, expiresAt));
        await this.ctx.chatKeys.put(this.accountId, walletId, { ciphertext, expiresAt });
      } finally {
        wipe(raw);
      }
    }
    try {
      return await use(signingKeys);
    } finally {
      for (const k of signingKeys) {
        wipe(k.key);
      }
    }
  }

  private async deleteExpiredChatKeys(): Promise<void> {
    for (const w of this.openWallets) {
      const stored = await this.ctx.chatKeys.get(this.accountId, w.id);
      if (stored !== undefined && stored.expiresAt <= this.ctx.now()) {
        await this.ctx.chatKeys.delete(this.accountId, w.id);
      }
    }
  }

  /** The chat signing keys of a wallet on this device. It deletes expired keys. */
  private async storedChatKeys(walletId: string, deviceKey: CryptoKey): Promise<BitNamesSigningKey[] | undefined> {
    const stored = await this.ctx.chatKeys.get(this.accountId, walletId);
    if (stored === undefined) {
      return undefined;
    }
    if (stored.expiresAt <= this.ctx.now()) {
      await this.ctx.chatKeys.delete(this.accountId, walletId);
      return undefined;
    }
    const raw = await open(deviceKey, stored.ciphertext, chatKeysAad(walletId, stored.expiresAt), 'chat_keys');
    try {
      return decodeChatKeys(raw);
    } finally {
      wipe(raw);
    }
  }

  /** Derives the `field` addresses of a wallet view that has none, and stores the view. */
  private async addViewAddresses(
    walletId: string,
    field: 'truthcoinAddresses' | 'coinshiftAddresses',
    derive: (walletSeed: Uint8Array) => Uint8Array[],
  ): Promise<VaultWallet> {
    const view = this.wallet(walletId).view;
    if (view[field].length === 0) {
      await loadWalletCore();
      const { value, token } = await this.withSeedStepUp(walletId, derive);
      view[field] = value;
      return this.putView(walletId, view, token);
    }
    return this.wallet(walletId);
  }

  /** Seals and stores the view of a wallet. */
  private async putView(walletId: string, view: WalletView, stepUpToken: string): Promise<VaultWallet> {
    const row = this.walletRows.find((w) => w.id === walletId);
    if (row === undefined) {
      throw new Error(`no wallet ${walletId} in the vault`);
    }
    await this.ctx.clients.vault.putWallet(
      {
        id: walletId,
        position: row.position,
        viewCiphertext: await seal(this.viewKey, toBinary(WalletViewSchema, view), walletAad(walletId, 'view')),
        seedCiphertext: row.seedCiphertext,
      },
      stepUpOptions(stepUpToken),
    );
    await this.refresh();
    return this.wallet(walletId);
  }

  async addPasskey(credentialName: string): Promise<void> {
    const { token, credentialId, kek } = await this.stepUp();
    const row = this.vaultKey(credentialId);
    const viewRaw = await open(kek, row.wrappedViewKey, vaultKeyAad(credentialId, viewKeyKind), 'vault_keys');
    try {
      const seedRaw = await open(kek, row.wrappedSeedKey, vaultKeyAad(credentialId, seedKeyKind), 'vault_keys');
      try {
        await register(this.ctx, credentialName, viewRaw, seedRaw, stepUpOptions(token));
      } finally {
        wipe(seedRaw);
      }
    } finally {
      wipe(viewRaw);
    }
    await this.refresh();
  }

  async listPasskeys(): Promise<Passkey[]> {
    return (await this.ctx.clients.passkey.listPasskeys({})).passkeys;
  }

  async deletePasskey(credentialId: Uint8Array): Promise<void> {
    const { token } = await this.stepUp();
    await this.ctx.clients.passkey.deletePasskey({ credentialId }, stepUpOptions(token));
    if (equalBytes(credentialId, this.credentialId)) {
      await this.ctx.chatKeys.deleteAccount(this.accountId);
      await this.ctx.deviceKeys.delete(this.accountId);
      return;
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
    await this.ctx.chatKeys.deleteAccount(this.accountId);
    await this.ctx.deviceKeys.delete(this.accountId);
  }

  private ownVaultKey(): VaultKey {
    return this.vaultKey(this.credentialId);
  }

  private vaultKey(credentialId: Uint8Array): VaultKey {
    const row = this.vaultKeys.find((k) => equalBytes(k.credentialId, credentialId));
    if (row === undefined) {
      throw new Error('the vault has no keys for this passkey');
    }
    return row;
  }

  /** One prompt with user verification. Any passkey of the account can answer. */
  private async stepUp(): Promise<StepUp> {
    const begin = await this.ctx.clients.passkey.beginStepUp({});
    const got = await getPasskey(this.ctx.passkeys(), begin.optionsJson);
    let kek: CryptoKey;
    try {
      kek = await deriveKek(got.prfSecret);
    } finally {
      wipe(got.prfSecret);
    }
    const finish = await this.ctx.clients.passkey.finishStepUp({ credentialJson: got.credentialJson });
    if (!this.vaultKeys.some((k) => equalBytes(k.credentialId, got.credentialId))) {
      await this.refresh();
    }
    return { token: finish.stepUpToken, credentialId: got.credentialId, kek };
  }

  private async kek(): Promise<CryptoKey> {
    const prf = await passkeyPrf(this.ctx.passkeys(), this.credentialId, this.ctx.deps.rpId);
    try {
      return await deriveKek(prf);
    } finally {
      wipe(prf);
    }
  }

  private async seedKey(kek: CryptoKey, credentialId: Uint8Array): Promise<CryptoKey> {
    const raw = await open(kek, this.vaultKey(credentialId).wrappedSeedKey, vaultKeyAad(credentialId, seedKeyKind), 'vault_keys');
    return importKey(raw);
  }

  private async putWallet(wallet: NewWallet, seedKey: CryptoKey): Promise<string> {
    await loadWalletCore();
    const passphrase = wallet.passphrase ?? '';
    const mnemonic = wallet.mnemonic ?? mnemonicGenerate(12);
    mnemonicValidate(mnemonic);
    const viewBytes = walletViewFromSeed(mnemonic, passphrase, wallet.network);
    const view = fromBinary(WalletViewSchema, viewBytes);
    const id = crypto.randomUUID();
    view.name = wallet.name;
    view.kind = WalletKind.KEYS;
    view.createdAt = timestampNow();
    view.gradientJson = wallet.gradientJson || JSON.stringify(walletGradientFromId(id));
    const seed = toBinary(WalletSeedSchema, create(WalletSeedSchema, { mnemonic, passphrase }));
    try {
      view.truthcoinAddresses = truthcoinAddresses(seed, 0, truthcoinAddressCount);
      view.solanaAddress = solanaAddress(seed);
      if (wallet.imported && wallet.network !== 'regtest') {
        view.recoveredSites = await recoverSites(this.ctx.deps.transport, { view: viewBytes, walletSeed: seed });
      }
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
