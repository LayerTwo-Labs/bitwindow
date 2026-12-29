import type { PublicReadClient } from '@/lib/wallet/public-read';
import type { BrowserWalletApi } from '@/lib/wallet/types';
import { createAccount, type NewWallet, reopen, signIn, type Vault, type VaultDeps, type VaultWallet } from '@/lib/wallet/vault';
import type { WalletNetwork } from '@/lib/wallet-core';

/** The passkey name the server stores for a passkey of this app. */
export const passkeyName = 'BitWindow';

export type PublicSessionState =
  | { status: 'loading' }
  | { status: 'signedOut' }
  | { status: 'open'; vault: Vault; wallet: BrowserWalletApi; walletId: string }
  | { status: 'failed'; error: Error };

/** The parts of a new wallet that the user picks. The network comes from the server. */
export type WalletSeedInput = Pick<NewWallet, 'name' | 'mnemonic' | 'passphrase'>;

export interface PublicSessionDeps {
  vault: VaultDeps;
  read: PublicReadClient;
  /** Remembers the wallet the user picked, by account. */
  activeWallets?: Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>;
}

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
  private markSettled!: () => void;
  private readonly settledOnce = new Promise<void>((resolve) => {
    this.markSettled = resolve;
  });

  constructor(private readonly deps: PublicSessionDeps) {}

  /** Resolves when the session leaves the loading state for the first time. */
  settled(): Promise<void> {
    return this.settledOnce;
  }

  /** The node reads of the server. */
  get read(): PublicReadClient {
    return this.deps.read;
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
      await this.show(vault, this.remembered(vault));
    } catch (err) {
      this.set({ status: 'failed', error: err instanceof Error ? err : new Error(String(err)) });
    }
  }

  /** Makes an account with a new passkey and its first wallet, then opens it. */
  async createAccount(wallet: WalletSeedInput): Promise<void> {
    const vault = await createAccount(this.deps.vault, passkeyName, { ...wallet, network: await this.walletNetwork() });
    await this.show(vault, vault.wallets()[0]);
  }

  /** Signs in with a passkey of this browser or of a passkey provider. */
  async signIn(): Promise<void> {
    const vault = await signIn(this.deps.vault);
    await this.show(vault, this.remembered(vault));
  }

  /** Adds a wallet to the vault of the open session and opens it. */
  async addWallet(wallet: WalletSeedInput): Promise<void> {
    const { vault } = this.open();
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
    const { vault } = this.open();
    await vault.signOut();
    this.closeWallet();
    this.set({ status: 'signedOut' });
  }

  private remembered(vault: Vault): VaultWallet | undefined {
    const id = this.deps.activeWallets?.getItem(activeKey(vault.accountId));
    return vault.wallets().find((w) => w.id === id) ?? vault.wallets()[0];
  }

  private async show(vault: Vault, target: VaultWallet | undefined): Promise<void> {
    if (target === undefined) {
      throw new Error('the account has no wallet');
    }
    const wallet = await vault.openWallet(target.id);
    this.closeWallet();
    this.unwatch = wallet.subscribe((err) => {
      for (const listener of this.walletListeners) {
        listener(err);
      }
    });
    this.deps.activeWallets?.setItem(activeKey(vault.accountId), target.id);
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
