export type ChainId = 'l1' | 'thunder';

export interface WalletBalance {
  confirmedSats: bigint;
  /** Mempool receives minus mempool spends. Can be negative. */
  pendingSats: bigint;
  /** Coinbase outputs that cannot be spent yet. Not part of the other two. */
  maturingSats: bigint;
}

export interface WalletTx {
  /** Hex in display order. */
  txid: string;
  chain: ChainId;
  /** Received minus sent. */
  amountSats: bigint;
  feeSats?: bigint;
  /** Unset for a mempool transaction, and for a block the wallet does not name. */
  blockHeight?: number;
  /** Unix seconds. */
  time?: number;
  /** False while no block holds the transaction. */
  confirmed: boolean;
  /** Unset when the wallet does not know the tip. */
  confirmations?: number;
}

/** Where a sidechain coin came from. */
export type CoinOrigin = 'regular' | 'deposit' | 'coinbase' | 'returned' | 'payout';

/** What a sidechain coin holds. */
export type CoinKind = 'value' | 'withdrawal' | 'swapOffer' | 'swapReserved' | 'swapProven' | 'unknown';

/** One unspent coin of a sidechain wallet. */
export interface ChainCoin {
  /** "txid:vout". */
  outpoint: string;
  address: string;
  /** The value, and for a withdrawal also its mainchain fee. */
  valueSats: bigint;
  origin: CoinOrigin;
  kind: CoinKind;
  /** False while no block holds the coin. */
  confirmed: boolean;
  spendable: boolean;
}

export interface SendPreview {
  feeSats: bigint;
  totalSats: bigint;
  changeSats: bigint;
}

/** One wallet, of the node in node mode or of the browser vault in public mode. */
export interface Wallet {
  readonly kind: 'node' | 'browser';
  isUnlocked(): boolean;
  balance(chain: ChainId): Promise<WalletBalance>;
  transactions(chain: ChainId): Promise<WalletTx[]>;
  coins(chain: Exclude<ChainId, 'l1'>): Promise<ChainCoin[]>;
  receiveAddress(chain: ChainId): Promise<string>;
  previewSend(chain: ChainId, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<SendPreview>;
  /** Returns the txid. */
  send(chain: ChainId, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<string>;
  previewDeposit(slot: number, sidechainAddress: string, amountSats: bigint, feeRateSatVb?: number): Promise<SendPreview>;
  /** Returns the L1 txid. */
  depositToSidechain(slot: number, sidechainAddress: string, amountSats: bigint, feeRateSatVb?: number): Promise<string>;
  /** Returns the sidechain txid. */
  withdrawFromSidechain(
    chain: Exclude<ChainId, 'l1'>,
    l1Address: string,
    amountSats: bigint,
    feeSats: bigint,
    mainchainFeeSats: bigint,
  ): Promise<string>;
  signMessage(chain: ChainId, address: string, message: string): Promise<string>;
}

/** Called on each change of the watched state, or with the error that closed the stream. */
export type WalletListener = (err?: Error) => void;

/** A live feed of wallet changes. */
export interface WatchStream {
  /** Returns the unsubscribe function. */
  subscribe(listener: WalletListener): () => void;
  close(): void;
}

/** A browser wallet with its Watch stream. */
export type WatchedWallet = Wallet & WatchStream;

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
