import init, * as wasm from '@/gen/thunder-wasm/thunder_wasm';

/** Output content as the Thunder node RPC returns it. */
export type ThunderOutputContent =
  | { Value: number }
  | { Withdrawal: { value_sats: number; main_fee_sats: number; main_address: string } };

/** UTXO as the Thunder node RPC `get_utxos` returns it. */
export interface ThunderUtxo {
  outpoint: unknown;
  output: { address: string; content: ThunderOutputContent };
}

export interface ThunderKeys {
  address: string;
  verifyingKey: string;
}

export interface ThunderInput {
  utxo: ThunderUtxo;
  /** Key index of the UTXO address. The node wallet starts at 1. */
  keyIndex: number;
}

export interface ThunderTransferRequest {
  inputs: ThunderInput[];
  recipients: { address: string; valueSats: bigint }[];
  feeSats: bigint;
  changeAddress: string;
}

export interface ThunderWithdrawalRequest {
  inputs: ThunderInput[];
  mainchainAddress: string;
  amountSats: bigint;
  feeSats: bigint;
  mainchainFeeSats: bigint;
  /** Receives the change, and the refund if the withdrawal fails. */
  changeAddress: string;
}

export interface ThunderSignedTransaction {
  txid: string;
  /** Argument for the Thunder node RPC `submit_transaction`. */
  transaction: Record<string, unknown>;
}

let loaded: Promise<void> | undefined;

/** Load the wasm module. Call it before the other functions. */
export function loadThunderWasm(module?: BufferSource | WebAssembly.Module): Promise<void> {
  loaded ??= init(module === undefined ? undefined : { module_or_path: module }).then(
    () => undefined,
    (err: unknown) => {
      loaded = undefined;
      throw err;
    },
  );
  return loaded;
}

function toSatsNumber(sats: bigint): number {
  if (sats < 0n || sats > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new RangeError(`sats out of range: ${sats}`);
  }
  return Number(sats);
}

function inputsJson(inputs: ThunderInput[]) {
  return inputs.map(({ utxo, keyIndex }) => ({ utxo, keyIndex }));
}

/** Address and verifying key at `index` of a 64-byte BIP39 seed, as the node wallet derives them. */
export function deriveKeys(seed: Uint8Array, index: number): ThunderKeys {
  return JSON.parse(wasm.deriveKeys(seed, index));
}

export function buildAndSignTransfer(seed: Uint8Array, request: ThunderTransferRequest): ThunderSignedTransaction {
  const json = JSON.stringify({
    inputs: inputsJson(request.inputs),
    recipients: request.recipients.map((r) => ({ address: r.address, valueSats: toSatsNumber(r.valueSats) })),
    feeSats: toSatsNumber(request.feeSats),
    changeAddress: request.changeAddress,
  });
  return JSON.parse(wasm.buildAndSignTransfer(seed, json));
}

export function buildAndSignWithdrawal(seed: Uint8Array, request: ThunderWithdrawalRequest): ThunderSignedTransaction {
  const json = JSON.stringify({
    inputs: inputsJson(request.inputs),
    mainchainAddress: request.mainchainAddress,
    amountSats: toSatsNumber(request.amountSats),
    feeSats: toSatsNumber(request.feeSats),
    mainchainFeeSats: toSatsNumber(request.mainchainFeeSats),
    changeAddress: request.changeAddress,
  });
  return JSON.parse(wasm.buildAndSignWithdrawal(seed, json));
}

/** Deposit address (`s9_<base58>_<checksum>`) of a base58 address. */
export function formatAddress(address: string): string {
  return wasm.formatAddress(address);
}

/** Base58 address of a base58 or deposit address. Throws on a bad checksum. */
export function parseAddress(address: string): string {
  return wasm.parseAddress(address);
}
