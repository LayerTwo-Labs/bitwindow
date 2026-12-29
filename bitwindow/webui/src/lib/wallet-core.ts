import init, * as wasm from '@/gen/wallet-core/wallet_core';
import { InsufficientFunds } from '@/lib/wallet/types';

const shortfall = /^inputs hold (\d+) sats, but outputs and fee need (\d+) sats/;

/** Runs build, with the coin shortfall of the wallet core as InsufficientFunds. */
function withFunds<T>(build: () => T): T {
  try {
    return build();
  } catch (err) {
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

/** An L1 output of the wallet, at receive or change address `index`. */
export interface L1Utxo {
  /** Internal byte order. */
  txid: Uint8Array;
  vout: number;
  valueSats: bigint;
  change: boolean;
  index: number;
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
  /** Position of `address` in `WalletView.thunderAddresses`. */
  addressIndex: number;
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

/** Load the wasm module. Call it before the other functions. */
export function loadWalletCore(module?: BufferSource | WebAssembly.Module): Promise<void> {
  loaded ??= init(module === undefined ? undefined : { module_or_path: module }).then(
    () => undefined,
    (err: unknown) => {
      loaded = undefined;
      throw err;
    },
  );
  return loaded;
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

/** Unsigned send. Change goes to change address `changeIndex`, as the last output. */
export function buildL1Send(
  view: Uint8Array,
  utxos: L1Utxo[],
  recipients: L1Recipient[],
  feeRateSatVb: number,
  changeIndex: number,
): L1Built {
  return withFunds(() => wasm.buildL1Send(view, utxos, recipients, feeRateSatVb, changeIndex));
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
