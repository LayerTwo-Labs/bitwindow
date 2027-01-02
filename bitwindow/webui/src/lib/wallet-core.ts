import init, * as wasm from '@/gen/wallet-core/wallet_core';
import { InsufficientFunds, type L1Fee } from '@/lib/wallet/types';

const shortfall = /^inputs hold (\d+) sats, but outputs and fee need (\d+) sats/;

/** Runs build, with the coin shortfall of the wallet core as InsufficientFunds and a panic as a plain error. */
function withFunds<T>(build: () => T): T {
  try {
    return build();
  } catch (err) {
    if (err instanceof WebAssembly.RuntimeError) {
      throw new Error('The wallet could not build the transaction. Reload the page and try again.');
    }
    const m = err instanceof Error ? shortfall.exec(err.message) : null;
    if (m) {
      throw new InsufficientFunds(BigInt(m[2]), BigInt(m[1]));
    }
    throw err;
  }
}

/** Catalog network id the wallet core supports. */
export type WalletNetwork = 'signet' | 'regtest' | 'ecash';

export interface L1Address {
  index: number;
  address: string;
  scriptPubkey: Uint8Array;
}

/** An L1 output of the wallet, at receive or change address `index`, or at payment address `index` of `site`. */
export interface L1Utxo {
  /** Internal byte order. */
  txid: Uint8Array;
  vout: number;
  valueSats: bigint;
  change: boolean;
  index: number;
  /** `account` is the `connectSiteAccount` string of `origin`. */
  site?: { origin: string; account: string };
}

export interface L1Recipient {
  address: string;
  valueSats: bigint;
}

export interface L1Preview {
  inputs: { txid: Uint8Array; vout: number; valueSats: bigint }[];
  /** `address` is unset for a script with no address, such as OP_RETURN. */
  outputs: { address?: string; scriptPubkey: Uint8Array; valueSats: bigint; change: boolean }[];
  feeSats: bigint;
  vsize: bigint;
}

export interface L1Built {
  psbt: Uint8Array;
  preview: L1Preview;
}

/** `web.v1.ThunderOutPoint`. Txids and the M6ID are in internal byte order. */
export type ThunderOutPoint =
  | { regular: { txid: Uint8Array; vout: number } }
  | { coinbase: { txid: Uint8Array; vout: number } }
  | { deposit: { txid: Uint8Array; vout: number } }
  | { unsuccessfulWithdrawal: { m6id: Uint8Array; height: number; vout: number } };

/** `web.v1.WithdrawalContent`. */
export interface UtxoWithdrawal {
  mainchainAddress: string;
  mainchainFeeSats: bigint;
}

export interface ThunderUtxo {
  outpoint: ThunderOutPoint;
  /** 20 address bytes. */
  address: Uint8Array;
  /** With `withdrawal`, the payout and the mainchain fee. */
  valueSats: bigint;
  /** Position of `address` in `WalletView.thunderAddresses`, or in the Thunder addresses of `siteOrigin`. */
  addressIndex: number;
  siteOrigin?: string;
  /** Sidechain slot of the site key. Supply it with `siteOrigin`. */
  siteSlot?: number;
  withdrawal?: UtxoWithdrawal;
}

export interface ThunderRecipient {
  /** 20 address bytes. */
  address: Uint8Array;
  valueSats: bigint;
}

export interface ThunderWithdrawal {
  mainchainAddress: string;
  amountSats: bigint;
  feeSats: bigint;
  mainchainFeeSats: bigint;
  /** Receives the change, and the refund if the withdrawal fails. */
  changeAddress: Uint8Array;
}

/** A BIP300 deposit read off a raw transaction. */
export interface ParsedDeposit {
  slot: number;
  /** The address in the OP_RETURN. */
  destination: string;
  amountSats: bigint;
}

/** The deposit of a raw L1 transaction, or undefined for any other transaction. */
export function parseDeposit(raw: Uint8Array): ParsedDeposit | undefined {
  return wasm.parseDeposit(raw);
}

let loaded: Promise<void> | undefined;
let ready = false;

/** Load the wasm module. Call it before the other functions. */
export function loadWalletCore(module?: BufferSource | WebAssembly.Module): Promise<void> {
  loaded ??= init(module === undefined ? undefined : { module_or_path: module }).then(
    () => {
      ready = true;
    },
    (err: unknown) => {
      loaded = undefined;
      throw err;
    },
  );
  return loaded;
}

/** True once loadWalletCore resolved. */
export function walletCoreLoaded(): boolean {
  return ready;
}

/** A QR code with no quiet zone. */
export interface QrMatrix {
  size: number;
  /** `size * size` modules, row by row, 1 for dark. */
  modules: Uint8Array;
}

/** `text` as a QR code at error correction level L, at the smallest version that holds it. */
export function qrEncode(text: string): QrMatrix {
  return wasm.qrEncode(text);
}

/** The text of the first QR code in an RGBA frame, or undefined if no code in it decodes. */
export function qrDecode(rgba: Uint8ClampedArray, width: number, height: number): string | undefined {
  return wasm.qrDecode(new Uint8Array(rgba.buffer, rgba.byteOffset, rgba.byteLength), width, height);
}

/** A new BIP39 mnemonic. */
export function mnemonicGenerate(words: 12 | 24): string {
  return wasm.mnemonicGenerate(words);
}

/** The BIP39 mnemonic of 16 or 32 entropy bytes. */
export function mnemonicFromEntropy(entropy: Uint8Array): string {
  return wasm.mnemonicFromEntropy(entropy);
}

/** Throws if `mnemonic` is not a valid BIP39 English mnemonic. */
export function mnemonicValidate(mnemonic: string): void {
  wasm.mnemonicValidate(mnemonic);
}

/** `WalletView` message bytes with the account xpub and 1000 Thunder addresses. Name and creation time are empty. */
export function walletViewFromSeed(mnemonic: string, passphrase: string, network: WalletNetwork): Uint8Array {
  return wasm.walletViewFromSeed(mnemonic, passphrase, network);
}

export function l1Addresses(view: Uint8Array, change: boolean, start: number, count: number): L1Address[] {
  return wasm.l1Addresses(view, change, start, count);
}

/** The address of an L1 output script on `network`, unset for OP_RETURN, and its btcd script type, such as `nulldata`. */
export function l1OutputScript(scriptPubkey: Uint8Array, network: WalletNetwork): { address?: string; scriptType: string } {
  return wasm.l1OutputScript(scriptPubkey, network);
}

/** Unsigned send of `data` in one OP_RETURN, with change last at change address `changeIndex`. */
export function buildL1Data(view: Uint8Array, utxos: L1Utxo[], data: Uint8Array, fee: L1Fee, changeIndex: number): L1Built {
  return withFunds(() => wasm.buildL1Data(view, utxos, data, fee, changeIndex));
}

/** The author key and signature of a CoinNews comment on `parent` with TLV section `tlvs`. */
export function coinNewsSignComment(walletSeed: Uint8Array, parent: Uint8Array, tlvs: Uint8Array): Uint8Array {
  return wasm.coinNewsSignComment(walletSeed, parent, tlvs);
}

/**
 * Unsigned send. `opReturn` adds a 0-value OP_RETURN output with that data after the recipients.
 * Change goes to change address `changeIndex`, as the last output.
 */
export function buildL1Send(
  view: Uint8Array,
  utxos: L1Utxo[],
  recipients: L1Recipient[],
  feeRateSatVb: number,
  changeIndex: number,
  opReturn?: Uint8Array,
): L1Built {
  return withFunds(() => wasm.buildL1Send(view, utxos, recipients, feeRateSatVb, changeIndex, opReturn));
}

/** The current treasury output (CTIP) of a sidechain. */
export interface DepositCtip {
  /** Internal byte order. */
  txid: Uint8Array;
  vout: number;
  /** The raw transaction `txid`. */
  raw: Uint8Array;
}

/**
 * Unsigned BIP300 deposit: the treasury output, the OP_RETURN with the address, then change.
 * The treasury output uses the OP_DRIVECHAIN opcode of `ctip`. Throws if `ctip` is not a treasury output of `slot`.
 */
export function buildDeposit(
  view: Uint8Array,
  utxos: L1Utxo[],
  slot: number,
  ctip: DepositCtip,
  destination: string,
  amountSats: bigint,
  feeRateSatVb: number,
  changeIndex: number,
): L1Built {
  return withFunds(() =>
    wasm.buildDeposit(view, utxos, slot, ctip, destination, amountSats, feeRateSatVb, changeIndex),
  );
}

/** Raw signed transaction. Throws if an input does not match its raw previous transaction in `prevTxs`. */
export function signL1(psbt: Uint8Array, walletSeed: Uint8Array, prevTxs: Uint8Array[]): Uint8Array {
  return wasm.signL1(psbt, walletSeed, prevTxs);
}

/** BIP137 base64 signature by the L1 address at `change`/`index`. */
export function signMessage(
  view: Uint8Array,
  walletSeed: Uint8Array,
  change: boolean,
  index: number,
  message: string,
): string {
  return wasm.signMessage(view, walletSeed, change, index, message);
}

/** BIP322 "simple" signature, with the "smp" prefix, by the L1 address at `change`/`index`. */
export function signMessageBip322(
  view: Uint8Array,
  walletSeed: Uint8Array,
  change: boolean,
  index: number,
  message: string,
): string {
  return wasm.signMessageBip322(view, walletSeed, change, index, message);
}

/** The 32-byte x-only SLIP-13 site key of `origin`. */
export function connectSiteKey(walletSeed: Uint8Array, origin: string): Uint8Array {
  return wasm.connectSiteKey(walletSeed, origin);
}

/** The L1 account xpub, with its key origin, of the site at `origin`. Throws if `walletSeed` is not the seed of `view`. */
export function connectSiteAccount(view: Uint8Array, walletSeed: Uint8Array, origin: string): string {
  return wasm.connectSiteAccount(view, walletSeed, origin);
}

/** L1 payment addresses of the site at `origin`. `account` is its `connectSiteAccount` string. */
export function connectL1Addresses(
  view: Uint8Array,
  origin: string,
  account: string,
  start: number,
  count: number,
): L1Address[] {
  return wasm.connectL1Addresses(view, origin, account, start, count);
}

/**
 * 20-byte addresses `start` to `start + count - 1` of the site at `origin` on `chain`, a sidechain at `slot`. Each
 * position is the `addressIndex` or the `keyIndex` of its coins.
 */
export function connectSidechainAddresses(
  walletSeed: Uint8Array,
  origin: string,
  start: number,
  count: number,
  slot: number,
  chain: 'thunder' | 'bitnames' | 'truthcoin',
): Uint8Array[] {
  // WASM converts a missing or fractional number to a valid u32.
  if (!Number.isInteger(slot) || slot < 0 || slot > 255) throw new RangeError(`sidechain slot ${slot} is not from 0 to 255`);
  return wasm.connectSidechainAddresses(walletSeed, origin, start, count, slot, chain);
}

/** `connectSidechainAddresses` on Thunder. */
export function connectThunderAddresses(
  walletSeed: Uint8Array,
  origin: string,
  start: number,
  count: number,
  slot: number,
): Uint8Array[] {
  return connectSidechainAddresses(walletSeed, origin, start, count, slot, 'thunder');
}

/** BIP322 "simple" signature, with the "smp" prefix, by L1 payment address `index` of the site at `origin`. */
export function signSiteMessageBip322(
  view: Uint8Array,
  walletSeed: Uint8Array,
  origin: string,
  index: number,
  message: string,
): string {
  return wasm.signSiteMessageBip322(view, walletSeed, origin, index, message);
}

/** The 64-byte BIP340 signature of sign-in `text` by the site key of `origin`. */
export function connectSignIn(walletSeed: Uint8Array, origin: string, text: string): Uint8Array {
  return wasm.connectSignIn(walletSeed, origin, text);
}

/** Signed transfer, as the JSON bytes of the `submit_transaction` argument. */
export function thunderTransfer(
  walletSeed: Uint8Array,
  utxos: ThunderUtxo[],
  recipients: ThunderRecipient[],
  feeSats: bigint,
  changeAddress: Uint8Array,
): Uint8Array {
  return wasm.thunderTransfer(walletSeed, utxos, recipients, feeSats, changeAddress);
}

/** Signed withdrawal to an L1 address on `network`, as the JSON bytes of the `submit_transaction` argument. */
export function thunderWithdrawal(
  walletSeed: Uint8Array,
  network: WalletNetwork,
  utxos: ThunderUtxo[],
  withdrawal: ThunderWithdrawal,
): Uint8Array {
  return wasm.thunderWithdrawal(walletSeed, network, utxos, withdrawal);
}

/** Deposit form `s9_<base58>_<checksum>` of a Thunder address. */
export function thunderDepositAddress(address: Uint8Array): string {
  return wasm.thunderDepositAddress(address);
}

/** Address bytes of a base58 or deposit-form Thunder address. Throws on a bad checksum. */
export function parseThunderAddress(address: string): Uint8Array {
  return wasm.parseThunderAddress(address);
}

/** `web.v1.TruthcoinOutPoint`. Hashes are in internal byte order. */
export type TruthcoinOutPoint =
  | { regular: { txid: Uint8Array; vout: number } }
  | { coinbase: { txid: Uint8Array; vout: number } }
  | { deposit: { txid: Uint8Array; vout: number } }
  | { payout: { hash: Uint8Array; vout: number } }
  | { unsuccessfulWithdrawal: { m6id: Uint8Array; height: number; vout: number } };

export interface TruthcoinUtxo {
  outpoint: TruthcoinOutPoint;
  /** 20 address bytes. */
  address: Uint8Array;
  /** With `withdrawal`, the payout and the mainchain fee. */
  valueSats: bigint;
  /** Truthcoin key index of `address`. */
  keyIndex: number;
  /** Set for a coin at address `keyIndex` of `connectSidechainAddresses`. */
  siteOrigin?: string;
  /** Sidechain slot of the site key. A coin with `siteOrigin` must have it. */
  siteSlot?: number;
  withdrawal?: UtxoWithdrawal;
  /** The input of a signed reveal. A buy spends it only when no other coin can pay. */
  held?: boolean;
}

/** An output that a Truthcoin transaction spends. */
export interface TruthcoinSpentCoin {
  /** 20 address bytes. */
  address: Uint8Array;
  valueSats: bigint;
}

export interface TruthcoinRecipient {
  /** 20 address bytes. */
  address: Uint8Array;
  valueSats: bigint;
}

export interface TruthcoinWithdrawal {
  mainchainAddress: string;
  amountSats: bigint;
  mainchainFeeSats: bigint;
  /** Sat per byte. */
  feeRate: bigint;
  /** Receives the change, and the refund if the withdrawal fails. */
  changeAddress: Uint8Array;
}

/** A share move of one outcome. A sell is negative. */
export interface TruthcoinLeg {
  outcomeIndex: number;
  shares: bigint;
}

export interface TruthcoinTradeQuote {
  buyCostSats: bigint;
  sellGrossSats: bigint;
  feeSats: bigint;
  /** What the trader pays the market, or receives when negative. */
  netCostSats: bigint;
  newShares: bigint[];
}

/** The TX-PoW settings of a market. */
export interface TruthcoinTxPow {
  hashSelector: number;
  ordering: number;
  difficulty: number;
}

export interface TruthcoinTrade {
  /** 6 bytes. */
  marketId: Uint8Array;
  legs: TruthcoinLeg[];
  /** 20 address bytes. */
  trader: Uint8Array;
  /** Most the trader pays, or the least it accepts when negative. */
  maxCost: bigint;
  /** Truthcoin block hash at most 10 blocks below the tip. */
  prevBlockHash: Uint8Array;
  txPowNonce?: bigint;
}

export interface TruthcoinVote {
  /** 4 bytes. */
  decisionId: Uint8Array;
  /** The normalized vote value. */
  value: number;
}

export interface TruthcoinBallot {
  voterKeyIndex: number;
  votingPeriod: number;
  votes: TruthcoinVote[];
}

export interface TruthcoinVotecoinTransfer {
  senderKeyIndex: number;
  /** 20 address bytes. */
  dest: Uint8Array;
  /** Votecoin units. */
  amount: bigint;
}

/** 32-byte Solana address of a wallet seed at m/44'/501'/0'/0'. */
export function solanaAddress(walletSeed: Uint8Array): Uint8Array {
  return wasm.solanaAddress(walletSeed);
}

/** 64-byte ed25519 signature of message by the Solana key of a wallet seed. */
export function solanaSign(walletSeed: Uint8Array, message: Uint8Array): Uint8Array {
  return wasm.solanaSign(walletSeed, message);
}

/** Base58 text of a 32-byte Solana address. */
export function solanaAddressText(address: Uint8Array): string {
  return wasm.solanaAddressText(address);
}

/** 20-byte Truthcoin addresses of key indexes `start..start + count`. Key index 0 is the voter address. */
export function truthcoinAddresses(walletSeed: Uint8Array, start: number, count: number): Uint8Array[] {
  return wasm.truthcoinAddresses(walletSeed, start, count);
}

/** Deposit form `s13_<base58>_<checksum>` of a Truthcoin address. */
export function truthcoinDepositAddress(address: Uint8Array): string {
  return wasm.truthcoinDepositAddress(address);
}

/** Address bytes of a base58 or deposit-form Truthcoin address. */
export function parseTruthcoinAddress(address: string): Uint8Array {
  return wasm.parseTruthcoinAddress(address);
}

/** Signed transfer, as the JSON bytes of the `submit_transaction` argument. */
export function truthcoinTransfer(
  walletSeed: Uint8Array,
  utxos: TruthcoinUtxo[],
  recipients: TruthcoinRecipient[],
  feeRate: bigint,
  changeAddress: Uint8Array,
): Uint8Array {
  return withFunds(() => wasm.truthcoinTransfer(walletSeed, utxos, recipients, feeRate, changeAddress));
}

/** Miner fee of the `truthcoinTransfer` of `amountSats` to `address` with the same `coins`, `feeRate` and `change`. */
export function truthcoinTransferFee(
  coins: TruthcoinUtxo[],
  address: Uint8Array,
  amountSats: bigint,
  feeRate: bigint,
  change: Uint8Array,
): bigint {
  return withFunds(() => wasm.truthcoinTransferFee(coins, address, amountSats, feeRate, change));
}

/** Signed withdrawal to an L1 address on `network`. */
export function truthcoinWithdrawal(
  walletSeed: Uint8Array,
  network: WalletNetwork,
  utxos: TruthcoinUtxo[],
  withdrawal: TruthcoinWithdrawal,
): Uint8Array {
  return withFunds(() => wasm.truthcoinWithdrawal(walletSeed, network, utxos, withdrawal));
}

/** LMSR cost of moving the `shares` of a market by `legs`, with the node rounding and fee. */
export function truthcoinTradeQuote(shares: bigint[], beta: number, tradingFee: number, legs: TruthcoinLeg[]): TruthcoinTradeQuote {
  return wasm.truthcoinTradeQuote(shares, beta, tradingFee, legs);
}

/** An account challenge of the server, with its Argon2id parameters. */
export interface AccountChallenge {
  nonce: Uint8Array;
  difficultyBits: number;
  memoryKib: number;
  iterations: number;
  parallelism: number;
  hashBytes: number;
}

/** The first counter in `start..start + count` that solves `challenge`, or undefined. */
export function accountPowCounter(challenge: AccountChallenge, start: bigint, count: bigint): bigint | undefined {
  return wasm.accountPowCounter(challenge, start, count);
}

/** The first TX-PoW nonce in `start..start + count` for `trade`, or undefined. */
export function truthcoinTradePowNonce(
  trade: TruthcoinTrade,
  pow: TruthcoinTxPow,
  start: bigint,
  count: bigint,
): bigint | undefined {
  return wasm.truthcoinTradePowNonce(trade, pow, start, count);
}

/** Signed trade. A sell needs `traderKeyIndex` when no input belongs to the trader. */
export function truthcoinTrade(
  walletSeed: Uint8Array,
  utxos: TruthcoinUtxo[],
  trade: TruthcoinTrade,
  traderKeyIndex?: number,
): Uint8Array {
  return withFunds(() => wasm.truthcoinTrade(walletSeed, utxos, trade, traderKeyIndex));
}

/** A signed buy, as the JSON bytes of each transaction. It spends one output of exactly its max cost and miner fee. */
export type TruthcoinSignedBuy =
  /** `split` pays that output: broadcast it first. */
  | { split: Uint8Array; trade: Uint8Array }
  /** The coin at index `coin` of the utxos holds that output already. */
  | { coin: number; trade: Uint8Array };

/** Signed buy. A split pays its input to the key `traderKeyIndex` at `feeRate`, with its change to `changeAddress`. */
export function truthcoinBuy(
  walletSeed: Uint8Array,
  utxos: TruthcoinUtxo[],
  trade: TruthcoinTrade,
  traderKeyIndex: number,
  feeRate: bigint,
  changeAddress: Uint8Array,
): TruthcoinSignedBuy {
  return withFunds(() => wasm.truthcoinBuy(walletSeed, utxos, trade, traderKeyIndex, feeRate, changeAddress));
}

/** Miner fees of the buy that `truthcoinBuy` signs with the same `utxos`, `trade` and `feeRate`. `splitFeeSats` is zero with no split. */
export interface TruthcoinBuyFees {
  tradeFeeSats: bigint;
  splitFeeSats: bigint;
}

/** The miner fees of `truthcoinBuy`, with no seed. */
export function truthcoinBuyFees(utxos: TruthcoinUtxo[], trade: TruthcoinTrade, feeRate: bigint): TruthcoinBuyFees {
  return withFunds(() => wasm.truthcoinBuyFees(utxos, trade, feeRate));
}

/**
 * The least change that the node pays at the block that settles a trade, or undefined for a transaction that is no
 * trade. `getTransactionJson` is the node `get_transaction` result of a transaction that spends `coins`.
 */
export function truthcoinTradeChange(getTransactionJson: string, coins: TruthcoinSpentCoin[]): bigint | undefined {
  return wasm.truthcoinTradeChange(getTransactionJson, coins);
}

/** Signed sealed ballot, as the JSON bytes of `{ transaction, salt }`. */
export function truthcoinSealBallot(walletSeed: Uint8Array, utxos: TruthcoinUtxo[], ballot: TruthcoinBallot, feeRate: bigint): Uint8Array {
  return withFunds(() => wasm.truthcoinSealBallot(walletSeed, utxos, ballot, feeRate));
}

/** Signed reveal of the ballot that `truthcoinSealBallot` sealed with `salt`. */
export function truthcoinRevealBallot(
  walletSeed: Uint8Array,
  utxos: TruthcoinUtxo[],
  ballot: TruthcoinBallot,
  salt: Uint8Array,
  feeRate: bigint,
): Uint8Array {
  return withFunds(() => wasm.truthcoinRevealBallot(walletSeed, utxos, ballot, salt, feeRate));
}

/** Signed Votecoin transfer. */
export function truthcoinTransferVotecoin(
  walletSeed: Uint8Array,
  utxos: TruthcoinUtxo[],
  transfer: TruthcoinVotecoinTransfer,
  feeRate: bigint,
): Uint8Array {
  return withFunds(() => wasm.truthcoinTransferVotecoin(walletSeed, utxos, transfer, feeRate));
}

/** Signed amplify beta. An input must belong to `marketAuthor`. */
export function truthcoinAmplifyBeta(
  walletSeed: Uint8Array,
  utxos: TruthcoinUtxo[],
  amplify: { marketId: Uint8Array; amountSats: bigint; marketAuthor: Uint8Array },
): Uint8Array {
  return withFunds(() => wasm.truthcoinAmplifyBeta(walletSeed, utxos, amplify));
}

/** A Coinshift output of the wallet. Coinshift has the outpoint kinds of Thunder. */
export interface CoinshiftUtxo {
  outpoint: ThunderOutPoint;
  /** 20 address bytes. */
  address: Uint8Array;
  /** With `withdrawal`, the payout and the mainchain fee. */
  valueSats: bigint;
  /** Position of `address` in `WalletView.coinshiftAddresses`. */
  addressIndex: number;
  withdrawal?: UtxoWithdrawal;
  /** Set for a SwapPending output. Only a claim or a cancel of its swap can spend it. */
  swapId?: Uint8Array;
}

/** A SwapPending output of a swap, read from the chain. */
export interface CoinshiftEscrowUtxo {
  outpoint: ThunderOutPoint;
  /** 20 address bytes of the swap creator. */
  address: Uint8Array;
  valueSats: bigint;
  /** 32 bytes. */
  swapId: Uint8Array;
}

export type CoinshiftRecipient = ThunderRecipient;

export type CoinshiftWithdrawal = ThunderWithdrawal;

/** An open swap: the filler pays `l1AmountSats` to `l1RecipientAddress` and gets `l2AmountSats` ECX. */
export interface CoinshiftSwapCreate {
  /** L1 address on the wallet network. */
  l1RecipientAddress: string;
  l1AmountSats: bigint;
  l2AmountSats: bigint;
  /** Unset for the parent chain default. */
  requiredConfirmations?: number;
  feeSats: bigint;
  changeAddress: Uint8Array;
}

export interface CoinshiftCreatedSwap {
  /** 32 bytes. */
  swapId: Uint8Array;
  /** JSON bytes of the `submit_transaction` argument. */
  transaction: Uint8Array;
}

/** A reservation of an open swap for `claimer`. An input must belong to `claimer`. */
export interface CoinshiftSwapAccept {
  swapId: Uint8Array;
  /** 20 address bytes. */
  claimer: Uint8Array;
  feeSats: bigint;
  changeAddress: Uint8Array;
}

/** A claim of the escrow of a swap, with the proof of the L1 payment. */
export interface CoinshiftSwapClaim {
  swapId: Uint8Array;
  /** 20 address bytes that the L1 payment commits to. It receives the escrow. */
  claimer: Uint8Array;
  /** Position of `claimer` in `WalletView.coinshiftAddresses`. */
  claimerAddressIndex: number;
  /** Consensus-encoded MerkleBlock, as `gettxoutproof` returns it. */
  merkleBlock: Uint8Array;
  /** Consensus-encoded L1 payment. */
  rawTx: Uint8Array;
}

/** 20-byte addresses at positions `start..start + count` of `WalletView.coinshiftAddresses`. */
export function coinshiftAddresses(walletSeed: Uint8Array, start: number, count: number): Uint8Array[] {
  return wasm.coinshiftAddresses(walletSeed, start, count);
}

/** Deposit form `s15_<base58>_<checksum>` of a Coinshift address. */
export function coinshiftDepositAddress(address: Uint8Array): string {
  return wasm.coinshiftDepositAddress(address);
}

/** Address bytes of a base58 or deposit-form Coinshift address. Throws on a bad checksum. */
export function parseCoinshiftAddress(address: string): Uint8Array {
  return wasm.parseCoinshiftAddress(address);
}

/** Data of the OP_RETURN output that an L1 payment needs to claim `swapId` for `claimer`. */
export function coinshiftPaymentCommitment(swapId: Uint8Array, claimer: Uint8Array): Uint8Array {
  return wasm.coinshiftPaymentCommitment(swapId, claimer);
}

/** Signed transfer, as the JSON bytes of the `submit_transaction` argument. */
export function coinshiftTransfer(
  walletSeed: Uint8Array,
  utxos: CoinshiftUtxo[],
  recipients: CoinshiftRecipient[],
  feeSats: bigint,
  changeAddress: Uint8Array,
): Uint8Array {
  return withFunds(() => wasm.coinshiftTransfer(walletSeed, utxos, recipients, feeSats, changeAddress));
}

/** Signed withdrawal to an L1 address on `network`, as the JSON bytes of the `submit_transaction` argument. */
export function coinshiftWithdrawal(
  walletSeed: Uint8Array,
  network: WalletNetwork,
  utxos: CoinshiftUtxo[],
  withdrawal: CoinshiftWithdrawal,
): Uint8Array {
  return withFunds(() => wasm.coinshiftWithdrawal(walletSeed, network, utxos, withdrawal));
}

/** Signed open swap. The swap creator is the address of the first utxo. */
export function coinshiftSwapCreate(
  walletSeed: Uint8Array,
  network: WalletNetwork,
  utxos: CoinshiftUtxo[],
  swap: CoinshiftSwapCreate,
): CoinshiftCreatedSwap {
  return withFunds(() => wasm.coinshiftSwapCreate(walletSeed, network, utxos, swap));
}

/** Signed reservation, as the JSON bytes of the `submit_transaction` argument. */
export function coinshiftSwapAccept(
  walletSeed: Uint8Array,
  utxos: CoinshiftUtxo[],
  accept: CoinshiftSwapAccept,
): Uint8Array {
  return withFunds(() => wasm.coinshiftSwapAccept(walletSeed, utxos, accept));
}

/** Signed claim that pays all of `escrow` to the claimer, as the JSON bytes of the `submit_transaction` argument. */
export function coinshiftSwapClaim(
  walletSeed: Uint8Array,
  escrow: CoinshiftEscrowUtxo[],
  claim: CoinshiftSwapClaim,
): Uint8Array {
  return wasm.coinshiftSwapClaim(walletSeed, escrow, claim);
}

/** A cancel of an open swap that nobody reserved. It takes all of the escrow back. */
export interface CoinshiftSwapCancel {
  swapId: Uint8Array;
  /** Position of the swap creator in `WalletView.coinshiftAddresses`. */
  creatorAddressIndex: number;
  feeSats: bigint;
  /** 20 address bytes. Receives the escrow less the fee. */
  refundAddress: Uint8Array;
}

/** Signed cancel, as the JSON bytes of the `submit_transaction` argument. `escrow` must hold each SwapPending output of the swap. */
export function coinshiftSwapCancel(
  walletSeed: Uint8Array,
  escrow: CoinshiftEscrowUtxo[],
  cancel: CoinshiftSwapCancel,
): Uint8Array {
  return withFunds(() => wasm.coinshiftSwapCancel(walletSeed, escrow, cancel));
}

/** A BitNames value output of the wallet. BitNames has the outpoint kinds of Thunder. */
export interface BitNamesUtxo {
  outpoint: ThunderOutPoint;
  /** 20 address bytes. */
  address: Uint8Array;
  valueSats: bigint;
  /** Transaction key index of `address`. */
  keyIndex: number;
  /** Set for a coin at address `keyIndex` of `connectSidechainAddresses`. */
  siteOrigin?: string;
  /** Sidechain slot of the site key. A coin with `siteOrigin` must have it. */
  siteSlot?: number;
}

/** A BitNames output of the wallet that holds a name. */
export interface BitNamesNameUtxo {
  outpoint: ThunderOutPoint;
  /** 20 address bytes. */
  address: Uint8Array;
  keyIndex: number;
}

export interface BitNamesRecipient {
  /** 20 address bytes. */
  address: Uint8Array;
  valueSats: bigint;
  memo?: Uint8Array;
}

/** A reservation and its registration, signed together. Txids are in internal byte order. */
export interface BitNamesClaimed {
  nameHash: Uint8Array;
  reservationTxid: Uint8Array;
  /** JSON bytes of the `submit_transaction` argument. */
  reservation: Uint8Array;
  registrationTxid: Uint8Array;
  /** JSON bytes of the `submit_transaction` argument. */
  registration: Uint8Array;
}

/** A change of one field of the data of a name. */
export type BitNamesFieldUpdate<T> = 'retain' | 'delete' | { set: T };

export interface BitNamesDataUpdate {
  /** 32 bytes. */
  commitment?: BitNamesFieldUpdate<Uint8Array>;
  /** "a.b.c.d:port". */
  socketAddrV4?: BitNamesFieldUpdate<string>;
  /** "[addr]:port". */
  socketAddrV6?: BitNamesFieldUpdate<string>;
  /** 64 bytes, as `bitnamesEncryptionXpubkey` gives them. */
  encryptionXpubkey?: BitNamesFieldUpdate<Uint8Array>;
  paymailFeeSats?: BitNamesFieldUpdate<bigint>;
}

/** 20-byte BitNames addresses of transaction keys `start..start + count`. */
export function bitnamesAddresses(walletSeed: Uint8Array, start: number, count: number): Uint8Array[] {
  return wasm.bitnamesAddresses(walletSeed, start, count);
}

/** Deposit form `s2_<base58>_<checksum>` of a BitNames address. */
export function bitnamesDepositAddress(address: Uint8Array): string {
  return wasm.bitnamesDepositAddress(address);
}

/** Address bytes of a base58 or deposit-form BitNames address. Throws on a bad checksum. */
export function parseBitnamesAddress(address: string): Uint8Array {
  return wasm.parseBitnamesAddress(address);
}

/** The 32-byte hash of a plaintext name. */
export function bitnamesNameHash(name: string): Uint8Array {
  return wasm.bitnamesNameHash(name);
}

/** 64-byte encryption xpubkey of transaction key `keyIndex`. */
export function bitnamesEncryptionXpubkey(walletSeed: Uint8Array, keyIndex: number): Uint8Array {
  return wasm.bitnamesEncryptionXpubkey(walletSeed, keyIndex);
}

/** Signed transfer, as the JSON bytes of the `submit_transaction` argument. */
export function bitnamesTransfer(
  walletSeed: Uint8Array,
  utxos: BitNamesUtxo[],
  recipients: BitNamesRecipient[],
  feeSats: bigint,
  changeAddress: Uint8Array,
): Uint8Array {
  return withFunds(() => wasm.bitnamesTransfer(walletSeed, utxos, recipients, feeSats, changeAddress));
}

/** A reservation of `name` and the registration that spends it. Both pay `feeSats`. Key `keyIndex` owns the name and the change. The registration sets postage `paymailFeeSats`, or none when unset. */
export function bitnamesClaim(
  walletSeed: Uint8Array,
  utxos: BitNamesUtxo[],
  claim: { name: string; keyIndex: number; feeSats: bigint; paymailFeeSats: bigint | undefined },
): BitNamesClaimed {
  return withFunds(() => wasm.bitnamesClaim(walletSeed, utxos, claim));
}

/** Signed update of the data of the name in `nameUtxo`. `utxos` pay the fee. */
export function bitnamesUpdate(
  walletSeed: Uint8Array,
  nameUtxo: BitNamesNameUtxo,
  utxos: BitNamesUtxo[],
  data: BitNamesDataUpdate,
  feeSats: bigint,
  changeAddress: Uint8Array,
): Uint8Array {
  return withFunds(() => wasm.bitnamesUpdate(walletSeed, nameUtxo, utxos, data, feeSats, changeAddress));
}

/** ECIES ciphertext of `plaintext` for a 64-byte encryption xpubkey. */
export function bitnamesEncrypt(recipientXpubkey: Uint8Array, plaintext: Uint8Array): Uint8Array {
  return wasm.bitnamesEncrypt(recipientXpubkey, plaintext);
}

/** Plaintext of an ECIES ciphertext for the encryption key of `keyIndex`. */
export function bitnamesDecrypt(walletSeed: Uint8Array, keyIndex: number, ciphertext: Uint8Array): Uint8Array {
  return wasm.bitnamesDecrypt(walletSeed, keyIndex, ciphertext);
}

/** Signed BitNames withdrawal to an L1 address on `network`, as the JSON bytes of the `submit_transaction` argument. */
export function bitnamesWithdrawal(
  walletSeed: Uint8Array,
  network: WalletNetwork,
  utxos: BitNamesUtxo[],
  withdrawal: ThunderWithdrawal,
): Uint8Array {
  return withFunds(() => wasm.bitnamesWithdrawal(walletSeed, network, utxos, withdrawal));
}

/** The 32-byte encryption secrets of transaction keys `start..start + count`. They decrypt messages and cannot spend. */
export function bitnamesEncryptionSecrets(walletSeed: Uint8Array, start: number, count: number): Uint8Array[] {
  return wasm.bitnamesEncryptionSecrets(walletSeed, start, count);
}

/** Plaintext of an ECIES ciphertext for a secret from `bitnamesEncryptionSecrets`. Throws for a ciphertext to another key. */
export function bitnamesDecryptWith(secret: Uint8Array, ciphertext: Uint8Array): Uint8Array {
  return wasm.bitnamesDecryptWith(secret, ciphertext);
}

/** A signature of an arbitrary message, as the node RPC `sign_arbitrary_msg_as_addr` gives it. */
export interface BitNamesSignature {
  verifying_key: string;
  signature: string;
}

/** Signs `message` with BitNames transaction key `keyIndex`. */
export function bitnamesSignMessage(walletSeed: Uint8Array, keyIndex: number, message: string): BitNamesSignature {
  return JSON.parse(new TextDecoder().decode(wasm.bitnamesSignMessage(walletSeed, keyIndex, message))) as BitNamesSignature;
}

/** The 20 address bytes of the key that signed `message`. Throws for a bad signature. */
export function bitnamesVerifyMessage(signature: BitNamesSignature, message: string): Uint8Array {
  return wasm.bitnamesVerifyMessage(new TextEncoder().encode(JSON.stringify(signature)), message);
}

/** A 32-byte BitNames signing key of transaction key `keyIndex`. */
export interface BitNamesSigningKey {
  keyIndex: number;
  key: Uint8Array;
}

/** The signing keys of `keyIndexes`. They spend only BitNames coins of those keys. */
export function bitnamesSigningKeys(walletSeed: Uint8Array, keyIndexes: number[]): BitNamesSigningKey[] {
  return wasm.bitnamesSigningKeys(walletSeed, keyIndexes);
}

/** `bitnamesTransfer` signed with `signingKeys`, with no seed. Throws for a coin with `siteOrigin`. */
export function bitnamesTransferWithKeys(
  signingKeys: BitNamesSigningKey[],
  utxos: BitNamesUtxo[],
  recipients: BitNamesRecipient[],
  feeSats: bigint,
  changeAddress: Uint8Array,
): Uint8Array {
  return withFunds(() => wasm.bitnamesTransferWithKeys(signingKeys, utxos, recipients, feeSats, changeAddress));
}

/** `bitnamesSignMessage` signed with `signingKeys`, with no seed. */
export function bitnamesSignMessageWithKeys(
  signingKeys: BitNamesSigningKey[],
  keyIndex: number,
  message: string,
): BitNamesSignature {
  return JSON.parse(
    new TextDecoder().decode(wasm.bitnamesSignMessageWithKeys(signingKeys, keyIndex, message)),
  ) as BitNamesSignature;
}
