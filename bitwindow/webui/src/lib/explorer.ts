import { create } from '@bufbuild/protobuf';
import type { GetBlockResponse } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { type Block, BlockSchema } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { logTime } from '@/lib/logs';
import { DecodedForm, type DecodeTransactionResponse, type TransactionInput } from '@/gen/walletmanager/v1/walletmanager_pb';

export const explorerPath = '/explorer';

/** The explorer page, open at the block hash. */
export function blockPath(hash: string): string {
  return `${explorerPath}?block=${hash}`;
}

/** Keeps keep characters at each end of a long value, with an ellipsis between. */
export function middleEllipsis(value: string, keep = 20): string {
  return value.length <= keep * 2 + 1 ? value : `${value.slice(0, keep)}…${value.slice(-keep)}`;
}

/** The next block hash, or "None" for the chain tip. */
export function nextBlockHashText(block: Block): string {
  return block.nextBlockHash === '' ? 'None' : block.nextBlockHash;
}

export type BlockQuery = { height: number } | { hash: string };

/** A typed search as a block height or a block hash. Empty text gives null. */
export function blockQuery(input: string): BlockQuery | null {
  const query = input.trim();
  if (query === '') {
    return null;
  }
  const height = asHeight(query);
  return height === null ? { hash: query } : { height };
}

/** The text as a height that fits the int32 height field, or null. Longer digit runs are hashes. */
function asHeight(query: string): number | null {
  if (!/^[+-]?\d+$/.test(query)) {
    return null;
  }
  const n = Number(query);
  return n >= -(2 ** 31) && n < 2 ** 31 ? n : null;
}

/** The text for a failed block search. */
export function blockSearchError(query: string, error: string): string {
  const raw = error.toLowerCase();
  const isHeight = asHeight(query.trim()) !== null;
  if (isHeight && (raw.includes('out of range') || raw.includes('not found'))) {
    return `No block at height ${query.trim()}.`;
  }
  if (!isHeight && (raw.includes('not found') || raw.includes('hex') || raw.includes('length'))) {
    return 'No block with this hash.';
  }
  return 'Could not load the block. Make sure the node runs, and try again.';
}

/** The block as getblock of the node gives it, in the form of the bitwindowd block list. */
export function blockFromNode(block: GetBlockResponse): Block {
  return create(BlockSchema, {
    hash: block.hash,
    height: block.height,
    blockTime: block.time,
    merkleRoot: block.merkleRoot,
    version: block.version,
    previousBlockHash: block.previousBlockHash,
    nonce: block.nonce,
    bits: block.bits,
    difficulty: block.difficulty,
    txids: block.txids,
    txCount: block.txids.length,
    confirmations: block.confirmations,
    size: block.size,
    weight: block.weight,
    versionHex: block.versionHex,
    nextBlockHash: block.nextBlockHash,
    strippedSize: block.strippedSize,
  });
}

/** Adds the blocks of the next page. A block the list holds already stays once. */
export function mergeBlocks(pages: Block[][]): Block[] {
  const seen = new Set<number>();
  const blocks: Block[] = [];
  for (const page of pages) {
    for (const block of page) {
      if (!seen.has(block.height)) {
        seen.add(block.height);
        blocks.push(block);
      }
    }
  }
  return blocks.sort((a, b) => b.height - a.height);
}

export function blockDate(block: Block): Date {
  return new Date(Number(block.blockTime?.seconds ?? 0n) * 1000);
}

/** The text of a block transaction table with no rows. */
export function txidTableEmptyText(count: number): string {
  return count > 0
    ? `The hosted index lists ${count} ${count === 1 ? 'transaction' : 'transactions'} in this block, but not their IDs`
    : 'No transactions in block';
}

/** The text for a failed decode of a txid, a raw transaction or a PSBT. */
export function decodeErrorText(error: string): string {
  const raw = error.toLowerCase();
  if (raw.includes('not a valid')) {
    return 'Not a valid txid, transaction hex, or PSBT.';
  }
  if (raw.includes('no txindex')) {
    return 'This node keeps no transaction index, so it finds only wallet and mempool txids. Paste the raw transaction hex instead.';
  }
  if (raw.includes('not found')) {
    return 'That txid was not found in the active wallet or on chain.';
  }
  if (raw.includes('connection') || raw.includes('unavailable') || raw.includes('refused')) {
    return 'Could not reach the orchestrator. Make sure your daemon is running and try again.';
  }
  return 'Could not decode this transaction. Check the input and try again.';
}

export function decodedFormLabel(form: DecodedForm): string {
  switch (form) {
    case DecodedForm.PSBT:
      return 'PSBT';
    case DecodedForm.RAW_TX:
      return 'Raw transaction';
    case DecodedForm.TXID:
      return 'Transaction (by id)';
    default:
      return 'Transaction';
  }
}

function isCoinbase(tx: DecodeTransactionResponse): boolean {
  return tx.inputs.some((input) => input.isCoinbase);
}

/** The fee of the transaction. A coinbase pays none. */
export function decodedFeeText(tx: DecodeTransactionResponse, coin: (sats: bigint) => string): string {
  if (isCoinbase(tx)) {
    return '-';
  }
  return tx.hasFee ? coin(tx.feeSats) : 'Unknown';
}

/** The fee rate of the transaction, or "Unknown" when its fee or size is unknown. */
export function decodedFeeRateText(tx: DecodeTransactionResponse, unit: string): string {
  if (isCoinbase(tx)) {
    return '-';
  }
  if (!tx.hasFee || tx.vsizeVbytes <= 0) {
    return 'Unknown';
  }
  return `${tx.feeRateSatVb.toFixed(2)} ${unit}`;
}

/** The sum of the inputs. A coinbase spends none. */
export function decodedTotalInputText(tx: DecodeTransactionResponse, coin: (sats: bigint) => string): string {
  if (isCoinbase(tx)) {
    return '-';
  }
  return tx.hasTotalInput ? coin(tx.totalInputSats) : 'Unknown';
}

/** The size lines, or "Unknown" for a PSBT that does not show how an input spends. */
export function decodedSizeLines(tx: DecodeTransactionResponse): [string, string][] {
  const sized = tx.vsizeVbytes > 0;
  return [
    ['Size', sized ? `${tx.sizeBytes} bytes` : 'Unknown'],
    ['Virtual Size', sized ? `${tx.vsizeVbytes} vbytes` : 'Unknown'],
    ['Weight', sized ? `${tx.weightWu} WU` : 'Unknown'],
  ];
}

export function inputAmountText(input: TransactionInput, coin: (sats: bigint) => string): string {
  if (input.isCoinbase) {
    return 'N/A';
  }
  return input.valueSats !== 0n || input.address !== '' ? coin(input.valueSats) : 'Unknown';
}

export function inputAddressText(input: TransactionInput): string {
  if (input.isCoinbase) {
    return 'Coinbase';
  }
  return input.address === '' ? 'Unknown' : input.address;
}

export function previousOutputText(input: TransactionInput): string {
  return input.isCoinbase ? 'Coinbase' : `${input.prevTxid.slice(0, 8)}...:${input.prevVout}`;
}

/** The PSBT signature state, as "1/2 inputs signed". */
export function signedInputsText(tx: DecodeTransactionResponse): string {
  return `${tx.signedInputs}/${tx.inputs.length} inputs signed`;
}

const txidPattern = /^[0-9a-fA-F]{64}$/;

/** The txids of the text, one per line, or the error text for the Merkle tree tool. */
export function merkleTxids(text: string): { txids: string[] } | { error: string } {
  if (text.trim() === '') {
    return { error: 'Please enter transaction IDs (one per line)' };
  }
  const txids = text
    .split('\n')
    .map((line) => line.trim())
    .filter((line) => line !== '');
  for (const txid of txids) {
    if (!txidPattern.test(txid)) {
      return { error: `Invalid transaction ID format: ${txid}\n(must be 64 hex characters)` };
    }
  }
  return { txids };
}

/** The age of time in words, or its day and clock after a day. */
export function ageText(time: Date, now: Date): string {
  const minutes = Math.floor((now.getTime() - time.getTime()) / 60_000);
  const ago = (count: number, unit: string) => `${count} ${unit}${count === 1 ? '' : 's'} ago`;
  if (minutes < 1) {
    return 'Now';
  }
  if (minutes < 60) {
    return ago(minutes, 'minute');
  }
  return minutes < 24 * 60 ? ago(Math.floor(minutes / 60), 'hour') : logTime(time, now);
}

/** The positions of txids in the order of the block or of the ids. */
export function blockTransactionOrder(txids: string[], byId: boolean, ascending: boolean): number[] {
  return txids
    .map((_, i) => i)
    .sort((a, b) => {
      const order = byId ? (txids[a] < txids[b] ? -1 : txids[a] > txids[b] ? 1 : 0) : a - b;
      return ascending ? order : -order;
    });
}
