import type { Claim } from '@/lib/bitnames';
import type { PaymentSidechain } from '@/lib/connect/accounts';
import type { ConnectChain } from '@/lib/connect/protocol';
import type { BitNamesDataUpdate, TruthcoinBallot, TruthcoinTxPow, TruthcoinVote } from '@/lib/wallet-core';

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

/** An output of the wallet. */
export interface WalletUtxo {
  /** Hex in display order. */
  txid: string;
  vout: number;
  address: string;
  valueSats: bigint;
  /** Unset for a mempool output. */
  blockHeight?: number;
  change: boolean;
  /** Set when a mempool transaction of the wallet spends it. */
  spent: boolean;
}

/** An L1 deposit of the wallet to a sidechain. */
export interface WalletDeposit {
  /** Hex in display order. */
  txid: string;
  slot: number;
  destination: string;
  amountSats: bigint;
  feeSats: bigint;
  /** Unset for a mempool transaction. */
  blockHeight?: number;
  /** Unix seconds. */
  time?: number;
}

/** A sidechain whose deposit outputs mature some L1 blocks after the deposit. */
export type DepositChain = 'thunder' | 'bitnames';

/** A sidechain deposit output of the wallet that no transaction spends. */
export interface DepositOutput {
  /** The L1 deposit txid, hex in display order. */
  txid: string;
  valueSats: bigint;
  /** The L1 tip height from which the sidechain lets the next block spend it. Unset when the server does not know the L1 block. */
  spendableL1Height?: number;
}

/** An L1 send with any number of recipients, from the coins `inputs` or from all coins. */
export interface L1SendRequest {
  recipients: { address: string; valueSats: bigint }[];
  feeRateSatVb: number;
  inputs?: { txid: string; vout: number }[];
  /** The coins the wallet tries first. Unset finds the set with the lowest fee. */
  order?: 'largest' | 'smallest' | 'random';
  /** The recipient address that pays the fee from its amount. */
  feeFrom?: string;
  /** The data of one OP_RETURN output. */
  opReturn?: Uint8Array;
  /** The sidechain deposits of the send, paid before the recipients. */
  deposits?: L1SendDeposit[];
}

/** A sidechain deposit of an L1 send. */
export interface L1SendDeposit {
  slot: number;
  /** The sidechain address, bare or in deposit form. */
  destination: string;
  amountSats: bigint;
}

/** The miner fee of an L1 send: a rate, or an exact fee. */
export type L1Fee = { rateSatVb: number } | { sats: bigint };

/** The data of an OP_RETURN send: plain bytes, or a CoinNews comment that the seed signs. */
export type L1Data = { kind: 'bytes'; bytes: Uint8Array } | { kind: 'comment'; parent: Uint8Array; tlvs: Uint8Array };

export interface L1SendPreview {
  feeSats: bigint;
  vsize: bigint;
  inputs: { txid: string; vout: number; valueSats: bigint }[];
  outputs: { address?: string; valueSats: bigint; change: boolean }[];
}

/** A Truthcoin trade of one outcome. */
export interface TruthcoinTradeRequest {
  /** Hex. */
  marketId: string;
  outcomeIndex: number;
  /** Positive buys, negative sells. */
  shares: bigint;
  /** Most the trade pays, or the least it takes when negative. */
  maxCostSats: bigint;
  /** Set when the market asks for a TX-PoW. */
  pow?: TruthcoinTxPow;
  /** The wallet address that sells. Unset for a buy. */
  seller?: string;
}

export interface TruthcoinBallotRequest {
  votingPeriod: number;
  votes: TruthcoinVote[];
  /** Unset means the voter address. */
  voter?: string;
}

/** A sealed ballot after its broadcast. */
export interface TruthcoinSealed {
  txid: string;
  ballot: TruthcoinBallot;
  salt: Uint8Array;
  /** The signed reveal that spends the change of the seal. Unset when the seal has no change. */
  revealTx?: Uint8Array;
}

/** The Truthcoin wallet of public mode. Truthcoin key index 0 is the voter address. */
export interface TruthcoinWallet {
  /** The Truthcoin addresses the wallet watches, the voter address first. */
  truthcoinAddresses(): string[];
  truthcoinKeyIndex(address: string): number | undefined;
  truthcoinVoterAddress(): Promise<string>;
  truthcoinReceiveAddress(): Promise<string>;
  truthcoinBalance(): Promise<WalletBalance>;
  truthcoinTip(): { height: number; hash: Uint8Array } | undefined;
  /** Each send asks the passkey, signs and broadcasts, and returns the txid. Fee rates are in sat per byte. */
  truthcoinSend(to: string, amountSats: bigint, feeRate?: bigint): Promise<string>;
  truthcoinWithdraw(l1Address: string, amountSats: bigint, mainchainFeeSats: bigint, feeRate?: bigint): Promise<string>;
  truthcoinTrade(request: TruthcoinTradeRequest): Promise<string>;
  /** The miner fees that `truthcoinTrade` pays for the buy `request` with the coins of now. */
  truthcoinBuyMinerFeeSats(request: TruthcoinTradeRequest): Promise<bigint>;
  /** Calls `keep` with the salt before the broadcast. */
  truthcoinSealBallot(request: TruthcoinBallotRequest, keep: (salt: Uint8Array) => Promise<void>): Promise<TruthcoinSealed>;
  truthcoinRevealBallot(ballot: TruthcoinBallot, salt: Uint8Array): Promise<string>;
  /** Broadcasts a transaction that the wallet signed before. */
  truthcoinBroadcast(raw: Uint8Array): Promise<string>;
  truthcoinTransferVotecoin(dest: string, amount: bigint, sender?: string): Promise<string>;
  /** `marketAuthor` must be a wallet address. */
  truthcoinAmplifyBeta(marketId: string, amountSats: bigint, marketAuthor: string): Promise<string>;
}

/** The browser wallet of public mode, with the reads and sends that only it gives. */
export interface BrowserWalletApi extends WatchedWallet, TruthcoinWallet {
  readonly network: string;
  /** The L1 or Thunder tip height the server knows. 0 before the first state. */
  tipHeight(chain: ChainId): number;
  utxos(chain: ChainId): WalletUtxo[];
  /** The L1 addresses the wallet watches. `index` counts in the branch, or in the payment keys that `site` names. */
  l1Addresses(): { address: string; change: boolean; index: number; site?: string }[];
  /** The Thunder addresses the wallet watches, with those of sites. */
  thunderAddresses(): string[];
  /** The Solana address of the wallet, or undefined for a wallet made before it. */
  solanaAddress(): string | undefined;
  /** Asks the passkey and adds the Solana address to a wallet made before it. */
  addSolanaAddress(): Promise<void>;
  /** Asks the passkey. The ed25519 signature of message by the Solana key. */
  solanaSign(message: Uint8Array): Promise<Uint8Array>;
  /** The fee rate for a confirmation target, from the server estimates, in sat/vB. */
  feeRate(targetBlocks?: number): Promise<number>;
  previewL1(request: L1SendRequest): Promise<L1SendPreview>;
  /** Asks the passkey, signs and broadcasts. Returns the txid. */
  sendL1(request: L1SendRequest): Promise<string>;
  /** A send of `data` in one OP_RETURN, with change as the only other output. */
  previewL1Data(data: L1Data, fee: L1Fee): Promise<L1SendPreview>;
  /** Asks the passkey, signs the comment and the send, and broadcasts. Returns the txid. */
  sendL1Data(data: L1Data, fee: L1Fee): Promise<string>;
  /** The sidechain deposits of the wallet, newest first. `l1Txs` saves a read of the L1 transactions. */
  deposits(l1Txs?: WalletTx[]): Promise<WalletDeposit[]>;
  /** The unspent deposit outputs of the wallet on chain, mature or not. */
  depositOutputs(chain: DepositChain): DepositOutput[];
  readonly coinshift: CoinshiftWallet;
  readonly bitnames: BitNamesWallet;
  readonly connect: ConnectWallet;
}

/** The public data of one BitWindow Connect site, with its addresses on L1 and on one slot of a sidechain. */
export interface SiteRecord {
  origin: string;
  /** The numbered payment account. */
  accountNumber: number;
  /** The account xpub of the payment keys, or empty before the wallet derived it. */
  l1Account: string;
  /** The wallet watches the L1 addresses below this index. */
  l1Count: number;
  /** The indexes of the L1 addresses that the wallet gave to the site. */
  l1Given?: number[];
  /** The chain of the sidechain addresses. Unset for a record with L1 only. */
  sidechain?: PaymentSidechain;
  /** The slot that the sidechain addresses come from. Unset for a record with L1 only. */
  sidechainSlot?: number;
  /** The derived sidechain addresses, from position 0. */
  sidechainAddresses: Uint8Array[];
  /** The wallet watches the sidechain addresses below this position. */
  sidechainCount: number;
}

/** New public data of a payment account. */
export type SiteUpdate = Pick<SiteRecord, 'accountNumber'> &
  Partial<Pick<SiteRecord, 'l1Account' | 'l1Count' | 'sidechain' | 'sidechainSlot' | 'sidechainAddresses' | 'sidechainCount'>>;

/**
 * Writes the public data of sites. A claim resolves to false when another device made the same claim. It then leaves no
 * row, and the caller reads the sites again before it makes a new claim.
 */
export interface SiteWriter {
  add(origin: string, update: SiteUpdate): Promise<void>;
  /** Claims the payment account of `keys` for `origin`, and stores `keys` when the claim holds. */
  claimAccount(origin: string, keys: SiteUpdate): Promise<boolean>;
  /** Claims the last address below the new count of `update`, which has the `l1Account` of the site. */
  claimAddress(origin: string, update: SiteUpdate): Promise<boolean>;
}

/** The keys and addresses of the wallet for BitWindow Connect sites. */
export interface ConnectWallet {
  /** Asks the passkey. The 32-byte x-only SLIP-13 key of `origin`. It also gives `origin` a payment account while one is free. */
  siteKeys(origin: string, sites: SiteWriter): Promise<Uint8Array>;
  /** Resolves when the balances include each site address of the vault. */
  watchSites(): Promise<void>;
  /** Asks the passkey. The 64-byte BIP340 signature of sign-in `text` by the site key of `origin`. */
  signIn(origin: string, text: string): Promise<Uint8Array>;
  /** Asks the passkey. The BIP322 "simple" signature of `message` by an L1 address that `gave` knows. */
  proveAddress(origin: string, address: string, message: string): Promise<string>;
  /** True for an L1 address that the wallet gave to `origin`. */
  gave(origin: string, address: string): boolean;
  /**
   * A new address of the payment account of `origin`, which the wallet watches. It asks the passkey when the account has
   * no derived address left. Throws a SiteError at the account limit, at the gap limit, and for a sidechain that is
   * not active.
   */
  newAddress(origin: string, chain: ConnectChain, sites: SiteWriter): Promise<string>;
  /** True for an address of this wallet on `chain`, also one of any site. */
  owns(chain: ConnectChain, address: string): boolean;
  /** The sidechains that the enforcer has active. */
  activeSidechains(): Promise<{ title: string; slot: number }[]>;
  /** The fee and the change of `send`. `feeRateSatVb` applies to L1 only. */
  previewSend(chain: ConnectChain, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<SendPreview>;
  /** Asks the passkey, signs and broadcasts. Returns the txid. */
  send(chain: ConnectChain, to: string, amountSats: bigint, feeRateSatVb?: number): Promise<string>;
}

/** A new open swap of the wallet. */
export interface CoinshiftOffer {
  l1RecipientAddress: string;
  l1AmountSats: bigint;
  l2AmountSats: bigint;
  /** 0 for the parent chain default. */
  requiredConfirmations: number;
  feeSats: bigint;
}

/** The Coinshift coins and swaps of the browser wallet. Swap ids and txids are hex in display order. */
export interface CoinshiftWallet {
  /** The base58 addresses the wallet watches. */
  addresses(): string[];
  /** Coins that no swap locks. */
  balance(): Promise<WalletBalance>;
  /** Asks the passkey one time for a wallet with no Coinshift addresses yet. */
  receiveAddress(): Promise<string>;
  withdraw(l1Address: string, amountSats: bigint, feeSats: bigint, mainchainFeeSats: bigint): Promise<string>;
  createSwap(offer: CoinshiftOffer): Promise<{ swapId: string; txid: string }>;
  /** Reserves an open swap for an own address. Returns that address as the claimer. */
  acceptSwap(swapId: string, feeSats: bigint): Promise<{ txid: string; claimerAddress: string }>;
  /** The OP_RETURN data of the L1 payment of `swapId` for `claimerAddress`, as hex. */
  paymentCommitment(swapId: string, claimerAddress: string): string;
  /** Claims the escrow of a swap with the proof of its L1 payment `l1Txid`. */
  claimSwap(swapId: string, l1Txid: string, claimerAddress: string): Promise<string>;
  /** Cancels an open swap of the wallet. The escrow less the fee comes back. */
  cancelSwap(swapId: string, feeSats: bigint): Promise<string>;
}

/** A name output of the wallet. */
export interface OwnedName {
  /** Hex. */
  nameHash: string;
  /** Hex of the 20 address bytes. */
  owner: string;
  confirmed: boolean;
}

/** The BitNames coins, names and claims of the browser wallet. Txids are hex in node order. */
export interface BitNamesWallet {
  /** Hex of the 20 address bytes the wallet watches. */
  ownerHexes(): ReadonlySet<string>;
  /** Value coins that no open claim holds. */
  balance(): Promise<WalletBalance>;
  /** Asks the passkey one time for a wallet with no BitNames addresses yet. */
  receiveAddress(): Promise<string>;
  names(): OwnedName[];
  claims(): Claim[];
  /**
   * Signs the reservation and the registration with one passkey prompt, broadcasts the reservation, and gives the registration to the server.
   * The registration sets postage `paymailFeeSats`, or none when unset.
   */
  claim(name: string, feeSats: bigint, paymailFeeSats: bigint | undefined): Promise<Claim>;
  /** Broadcasts the registration copy of `claim`. */
  sendRegistration(claim: Claim): Promise<void>;
  /** Frees the change of a lost claim for new spends. */
  release(reservationTxid: string): void;
  /** `to` is a base58 BitNames address or 20 address bytes. */
  send(to: string | Uint8Array, amountSats: bigint, feeSats: bigint, memo?: Uint8Array): Promise<string>;
  update(nameHash: string, data: NameDataChange, feeSats: bigint): Promise<string>;
  withdraw(l1Address: string, amountSats: bigint, feeSats: bigint, mainchainFeeSats: bigint): Promise<string>;
  /** The plaintext of a memo to the owner `ownerHex`, with the decrypt keys of the wallet view. Unset for a memo to another key. */
  decrypt(ownerHex: string, memo: Uint8Array): string | undefined;
  /** Signs, encrypts and broadcasts a message, then keeps its text in the vault. The first send of 24 hours asks the passkey. */
  sendMessage(message: OutgoingMessage): Promise<SentMessage>;
  sentMessages(): SentMessage[];
  /** Hex txids of the BitNames transactions of the wallet that a block holds. */
  confirmedTxids(): Promise<ReadonlySet<string>>;
}

/** A name that sends or receives a message. */
export interface MessageName {
  name: string;
  /** Hex. */
  nameHash: string;
}

export interface OutgoingMessage {
  /** A name of the wallet. Its owner key signs the message. */
  from: MessageName;
  to: MessageName & { owner: Uint8Array; encryptionKey: Uint8Array };
  text: string;
  /** At least the postage of the receiver. */
  amountSats: bigint;
  feeSats: bigint;
}

/** A message the wallet sent. Only the receiver can decrypt its memo, so the vault keeps the text. */
export interface SentMessage {
  /** Hex in node order. */
  txid: string;
  recipient: string;
  text: string;
  amountSats: bigint;
  /** Unix seconds. */
  sentAt: number;
}

/** Keeps the sent messages of a wallet. */
export interface SentStore {
  list(): SentMessage[];
  put(message: SentMessage): Promise<void>;
}

/** A change of the data of a name. `own` sets the encryption key of the owner key of the name. */
export type NameDataChange = Omit<BitNamesDataUpdate, 'encryptionXpubkey'> & { encryptionKey?: 'retain' | 'delete' | 'own' };

/** Keeps the claims of a wallet. */
export interface ClaimStore {
  list(): Claim[];
  put(claim: Claim): Promise<void>;
  remove(reservationTxid: string): Promise<void>;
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
