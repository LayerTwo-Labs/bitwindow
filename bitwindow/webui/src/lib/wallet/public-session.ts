import { type Client, Code, ConnectError, createClient, type Transport } from '@connectrpc/connect';
import { BitNamesService } from '@/gen/web/v1/bitnames_pb';
import { BmmService } from '@/gen/web/v1/bmm_pb';
import { Chain, ChainService, type FeeEstimate } from '@/gen/web/v1/chain_pb';
import { CoinshiftService } from '@/gen/web/v1/coinshift_pb';
import { FaucetService } from '@/gen/web/v1/faucet_pb';
import { PriceService } from '@/gen/web/v1/price_pb';
import { equalBytes, fromHex, toHex } from '@/lib/wallet/bytes';
import type { PublicReadClient } from '@/lib/wallet/public-read';
import type { BrowserWalletApi } from '@/lib/wallet/types';
import { type AccountPow, workerAccountPow } from '@/lib/wallet/account-pow';
import { type AccountProof, accountProof, createAccount, type NewWallet, reopen, signIn, type Vault, type VaultDeps, type VaultWallet } from '@/lib/wallet/vault';
import { ImmediateUnsupported, immediateSignInSupported, NoPasskeyHere, PasskeyCancelled } from '@/lib/wallet/webauthn';
import type { WalletNetwork } from '@/lib/wallet-core';

/** The passkey name the server stores for a passkey of this app. */
export const passkeyName = 'BitWindow';

export type PublicSessionState =
  | { status: 'loading' }
  | { status: 'signedOut' }
  /** Signed in to an account that has no wallet yet. */
  | { status: 'noWallet'; vault: Vault }
  | { status: 'open'; vault: Vault; wallet: BrowserWalletApi; walletId: string }
  | { status: 'failed'; error: Error };

/** The parts of a new wallet that the user picks. The network comes from the server. */
export type WalletSeedInput = Pick<NewWallet, 'name' | 'mnemonic' | 'passphrase' | 'gradientJson'>;

/** The test network faucet of the server. */
export type FaucetClient = Pick<Client<typeof FaucetService>, 'getFaucet' | 'claimCoins'>;

/** The faucet client over a transport to the web API. */
export function faucetClient(transport: Transport): FaucetClient {
  return createClient(FaucetService, transport);
}

/** The BMM bids that the server saw. */
export type BmmClient = Pick<Client<typeof BmmService>, 'listBids' | 'getBids'>;

export interface PublicSessionDeps {
  vault: VaultDeps;
  read: PublicReadClient;
  /** Default: the faucet of the vault transport. */
  faucet?: FaucetClient;
  /** Default: the bids of the vault transport. */
  bmm?: BmmClient;
  /** Remembers the wallet the user picked, by account, and that this browser used a passkey of this app. */
  storage?: Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>;
  /** Default: the browser capability. */
  immediateSignIn?: () => Promise<boolean>;
  /** Default: a Web Worker. */
  accountPow?: AccountPow;
}

/** What Continue with Passkey does. */
export type PasskeyStep =
  /** The browser used a passkey of this app before: sign in. */
  | 'signIn'
  /** Sign in if the device holds a passkey of this app, else make a new one. */
  | 'signInOrCreate'
  /** The browser cannot tell if a passkey exists: try a sign-in, and offer a new passkey if the user has none. */
  | 'signInFirst';

/** The result of a sign-in that can find no passkey. */
export type PasskeyOutcome = 'signedIn' | 'noPasskeyFound';

/** The step of Continue with Passkey, from what the browser knows. */
export function passkeyStep(usedBefore: boolean, immediateSignIn: boolean): PasskeyStep {
  if (usedBefore) {
    return 'signIn';
  }
  return immediateSignIn ? 'signInOrCreate' : 'signInFirst';
}

const passkeyUsedKey = 'bitwindow.passkeyUsed';

/** The Core chain name of the server node as a wallet network. */
export function walletNetwork(chain: string): WalletNetwork {
  switch (chain) {
    case 'regtest':
      return 'regtest';
    case 'signet':
      return 'signet';
    case 'main':
      return 'ecash';
    default:
      throw new Error(`the server node runs chain "${chain}", which the browser wallet does not support`);
  }
}

const activeKey = (accountId: string) => `bitwindow.publicWallet.${accountId}`;

/** The vault and the open wallet of public mode, from sign-in to sign-out. */
export class PublicSession {
  private state: PublicSessionState = { status: 'loading' };
  private readonly listeners = new Set<() => void>();
  private readonly walletListeners = new Set<(err?: Error) => void>();
  private unwatch: (() => void) | undefined;
  private network: Promise<WalletNetwork> | undefined;
  private proof: Promise<AccountProof> | undefined;
  private markSettled!: () => void;
  private readonly settledOnce = new Promise<void>((resolve) => {
    this.markSettled = resolve;
  });

  constructor(private readonly deps: PublicSessionDeps) {}

  /** Resolves when the session leaves the loading state for the first time. */
  settled(): Promise<void> {
    return this.settledOnce;
  }

  /** The test network faucet of the server. */
  get faucet(): FaucetClient {
    return this.deps.faucet ?? faucetClient(this.deps.vault.transport);
  }

  /** The BMM bids of the server. */
  get bmm(): BmmClient {
    return this.deps.bmm ?? createClient(BmmService, this.deps.vault.transport);
  }

  /** The Coinshift swaps of the server. */
  get swaps(): Client<typeof CoinshiftService> {
    return createClient(CoinshiftService, this.deps.vault.transport);
  }

  /** The BitNames names and claims of the server. */
  get bitnames(): Client<typeof BitNamesService> {
    return createClient(BitNamesService, this.deps.vault.transport);
  }

  /** The coin price history of the server. */
  get prices(): Client<typeof PriceService> {
    return createClient(PriceService, this.deps.vault.transport);
  }

  /** The node reads of the server. */
  get read(): PublicReadClient {
    return this.deps.read;
  }

  /** The raw L1 transaction of a txid in hex, from the server. */
  /** The L1 fee estimates of the server, shortest target first. */
  async feeEstimates(): Promise<FeeEstimate[]> {
    const chain = createClient(ChainService, this.deps.vault.transport);
    return (await chain.getFeeEstimates({})).estimates.sort((a, b) => a.targetBlocks - b.targetBlocks);
  }

  async rawTransaction(txid: string): Promise<string> {
    const chain = createClient(ChainService, this.deps.vault.transport);
    const [tx] = (await chain.getTransactions({ chain: Chain.L1, txids: [fromHex(txid).reverse()] })).transactions;
    if (tx === undefined) {
      throw new ConnectError(`the server has no transaction ${txid}`, Code.NotFound);
    }
    return toHex(tx.raw);
  }

  snapshot = (): PublicSessionState => this.state;

  /** Listens to changes of the session state. Returns the unsubscribe function. */
  subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  /** Listens to changes of the open wallet, or to the error that closed its stream. */
  subscribeWallet(listener: (err?: Error) => void): () => void {
    this.walletListeners.add(listener);
    return () => this.walletListeners.delete(listener);
  }

  /** The vault of a signed-in session, with or without a wallet. */
  vault(): Vault {
    if (this.state.status !== 'open' && this.state.status !== 'noWallet') {
      throw new Error('sign in with a passkey first');
    }
    return this.state.vault;
  }

  /** The open session. Throws when no wallet is open. */
  open(): Extract<PublicSessionState, { status: 'open' }> {
    if (this.state.status !== 'open') {
      throw new Error('sign in to use the wallet');
    }
    return this.state;
  }

  /** The network of the server node, which every wallet of this app uses. */
  walletNetwork(): Promise<WalletNetwork> {
    this.network ??= this.deps.read.orchestrator.getMainchainBlockchainInfo({}).then(
      (info) => walletNetwork(info.chain),
      (err: unknown) => {
        this.network = undefined;
        throw err;
      },
    );
    return this.network;
  }

  /** Opens the vault of the session cookie with the device key. Signed out when that is not possible. */
  async start(): Promise<void> {
    try {
      const vault = await reopen(this.deps.vault);
      if (vault === null) {
        this.set({ status: 'signedOut' });
        return;
      }
      this.deps.storage?.setItem(passkeyUsedKey, '1');
      await this.show(vault, this.remembered(vault));
    } catch (err) {
      this.set({ status: 'failed', error: err instanceof Error ? err : new Error(String(err)) });
    }
  }

  /** Signs in, or makes an account with a new passkey only where the device tells that it has none. See passkeyStep. */
  async continueWithPasskey(): Promise<PasskeyOutcome> {
    const usedBefore = this.deps.storage?.getItem(passkeyUsedKey) === '1';
    const immediate = usedBefore ? false : await (this.deps.immediateSignIn ?? immediateSignInSupported)();
    switch (passkeyStep(usedBefore, immediate)) {
      case 'signIn':
        await this.enter(await signIn(this.deps.vault));
        return 'signedIn';
      case 'signInOrCreate': {
        let vault: Vault;
        try {
          vault = await signIn(this.deps.vault, 'immediate');
        } catch (err) {
          if (err instanceof NoPasskeyHere) {
            await this.createPasskey();
            return 'signedIn';
          }
          if (err instanceof ImmediateUnsupported) {
            return this.signInWithExistingPasskey();
          }
          throw err;
        }
        await this.enter(vault);
        return 'signedIn';
      }
      case 'signInFirst':
        return this.signInWithExistingPasskey();
    }
  }

  /** Signs in with a passkey the user picks. noPasskeyFound when the user has none or closes the prompt. */
  async signInWithExistingPasskey(): Promise<PasskeyOutcome> {
    let vault: Vault;
    try {
      vault = await signIn(this.deps.vault);
    } catch (err) {
      if (err instanceof PasskeyCancelled) {
        return 'noPasskeyFound';
      }
      throw err;
    }
    await this.enter(vault);
    return 'signedIn';
  }

  /** Solves the account challenge ahead of a new account. Unless `always`, only on a device with no passkey of this app. */
  prepareAccount(always = false): void {
    if (this.proof !== undefined || (!always && this.deps.storage?.getItem(passkeyUsedKey) === '1')) {
      return;
    }
    const proof = this.solveProof();
    this.proof = proof;
    proof.catch(() => {
      if (this.proof === proof) {
        this.proof = undefined;
      }
    });
  }

  /** Makes an account with a new passkey. */
  async createPasskey(): Promise<void> {
    const proof = await this.takeProof();
    await this.enter(await createAccount(this.deps.vault, passkeyName, proof));
  }

  private solveProof(): Promise<AccountProof> {
    return accountProof(this.deps.vault, this.deps.accountPow ?? workerAccountPow);
  }

  /** The prepared proof, or a new one when none is ready or it expired. A proof works one time. */
  private async takeProof(): Promise<string> {
    const prepared = this.proof ?? this.solveProof();
    this.proof = undefined;
    const got = await prepared;
    return got.expiresAt > Date.now() ? got.proof : (await this.solveProof()).proof;
  }

  /** Signs in with a passkey of another device or of a passkey provider. */
  async signInFromOtherDevice(): Promise<void> {
    await this.enter(await signIn(this.deps.vault, 'otherDevice'));
  }

  /** Adds a wallet to the vault of the signed-in session and opens it. */
  async addWallet(wallet: WalletSeedInput): Promise<void> {
    const vault = this.vault();
    const made = await vault.createWallet({ ...wallet, network: await this.walletNetwork() });
    await this.show(vault, made);
  }

  /** Opens another wallet of the vault. */
  async switchWallet(walletId: string): Promise<void> {
    const { vault } = this.open();
    await this.show(vault, vault.wallet(walletId));
  }

  /** Ends the session on the server and forgets the device key. */
  async signOut(): Promise<void> {
    await this.vault().signOut();
    this.closeWallet();
    this.set({ status: 'signedOut' });
  }

  /** Removes a passkey of the account. The server ends the sessions of that passkey, so this one signs out with it. */
  async deletePasskey(credentialId: Uint8Array): Promise<void> {
    const vault = this.vault();
    await vault.deletePasskey(credentialId);
    if (equalBytes(credentialId, vault.credentialId)) {
      this.closeWallet();
      this.set({ status: 'signedOut' });
    }
  }

  private async enter(vault: Vault): Promise<void> {
    this.deps.storage?.setItem(passkeyUsedKey, '1');
    await this.show(vault, this.remembered(vault));
  }

  private remembered(vault: Vault): VaultWallet | undefined {
    const id = this.deps.storage?.getItem(activeKey(vault.accountId));
    return vault.wallets().find((w) => w.id === id) ?? vault.wallets()[0];
  }

  private async show(vault: Vault, target: VaultWallet | undefined): Promise<void> {
    if (target === undefined) {
      this.closeWallet();
      this.set({ status: 'noWallet', vault });
      return;
    }
    const wallet = await vault.openWallet(target.id);
    this.closeWallet();
    this.unwatch = wallet.subscribe((err) => {
      for (const listener of this.walletListeners) {
        listener(err);
      }
    });
    this.deps.storage?.setItem(activeKey(vault.accountId), target.id);
    this.set({ status: 'open', vault, wallet, walletId: target.id });
  }

  private closeWallet(): void {
    if (this.state.status === 'open') {
      this.state.wallet.close();
    }
    this.unwatch?.();
    this.unwatch = undefined;
  }

  private set(state: PublicSessionState): void {
    this.state = state;
    this.markSettled();
    for (const listener of this.listeners) {
      listener();
    }
  }
}
