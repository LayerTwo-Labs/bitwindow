export type ChainId = 'l1' | 'thunder';

export interface WalletBalance {
  confirmedSats: bigint;
  pendingSats: bigint;
}

export interface WalletTx {
  txid: string;
  chain: ChainId;
  amountSats: bigint;
  feeSats?: bigint;
  blockHeight?: number;
  time?: number;
}

export interface SendPreview {
  feeSats: bigint;
  totalSats: bigint;
  changeSats: bigint;
}

export interface Wallet {
  readonly kind: 'node' | 'browser';
  isUnlocked(): boolean;
  balance(chain: ChainId): Promise<WalletBalance>;
  transactions(chain: ChainId): Promise<WalletTx[]>;
  receiveAddress(chain: ChainId): Promise<string>;
  previewSend(chain: ChainId, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<SendPreview>;
  /** Returns the txid. */
  send(chain: ChainId, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<string>;
  depositToSidechain(slot: number, sidechainAddress: string, amountSats: bigint, feeSats: bigint): Promise<string>;
  withdrawFromSidechain(
    chain: Exclude<ChainId, 'l1'>,
    l1Address: string,
    amountSats: bigint,
    feeSats: bigint,
    mainchainFeeSats: bigint,
  ): Promise<string>;
  signMessage(chain: ChainId, address: string, message: string): Promise<string>;
}

export interface BrowserWalletStore {
  exists(): Promise<boolean>;
  /** Makes a new BIP39 wallet of 12 words. */
  create(password: string): Promise<{ mnemonic: string }>;
  restore(mnemonic: string, password: string): Promise<void>;
  unlock(password: string): Promise<Wallet>;
  lock(): void;
  exportMnemonic(password: string): Promise<string>;
  wipe(): Promise<void>;
}

/** A call on a locked wallet. */
export class WalletLocked extends Error {
  constructor() {
    super('the wallet is locked');
    this.name = 'WalletLocked';
  }
}

/** An unlock or export with the wrong password. */
export class WrongPassword extends Error {
  constructor() {
    super('wrong password');
    this.name = 'WrongPassword';
  }
}

/** A send the wallet coins cannot pay for. */
export class InsufficientFunds extends Error {
  constructor(
    readonly neededSats: bigint,
    readonly availableSats: bigint,
  ) {
    super(`the wallet holds ${availableSats} sats, the send needs ${neededSats} sats`);
    this.name = 'InsufficientFunds';
  }
}
