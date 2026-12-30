import { fromHex } from '@/lib/wallet/bytes';
import type { TruthcoinTradeQuote, TruthcoinTxPow } from '@/lib/wallet-core';

/** The most blocks that the prev_block_hash of a trade may be below the Truthcoin tip. */
export const maxTradeBlockAge = 10;

/**
 * LMSR share counts with the prices of a market. Only the share differences set a cost, so the counts start at `floor`.
 * Set `floor` to the shares that a sell takes out.
 */
export function marketShares(prices: number[], beta: number, floor: bigint): bigint[] {
  if (prices.length === 0 || prices.some((p) => !(p > 0))) {
    throw new Error('the market has an outcome with no price');
  }
  const low = Math.min(...prices);
  return prices.map((p) => BigInt(Math.round(beta * Math.log(p / low))) + floor);
}

/** The LMSR price of outcome `index` after a trade. */
export function priceAfter(shares: bigint[], beta: number, index: number): number {
  const top = Math.max(...shares.map(Number));
  const weights = shares.map((s) => Math.exp((Number(s) - top) / beta));
  const total = weights.reduce((a, b) => a + b, 0);
  return weights[index] / total;
}

/** A buy quote in the JSON form of the node market_buy preview. */
export function buyQuoteJson(quote: TruthcoinTradeQuote, beta: number, outcomeIndex: number, minerFeeSats: bigint): string {
  return JSON.stringify({
    cost_sats: Number(quote.netCostSats),
    trading_fee_sats: Number(quote.feeSats),
    new_price: priceAfter(quote.newShares, beta, outcomeIndex),
    miner_fee_sats: Number(minerFeeSats),
  });
}

/** A sell quote in the JSON form of the node market_sell preview. */
export function sellQuoteJson(quote: TruthcoinTradeQuote, beta: number, outcomeIndex: number): string {
  return JSON.stringify({
    proceeds_sats: Number(quote.sellGrossSats),
    trading_fee_sats: Number(quote.feeSats),
    net_proceeds_sats: -Number(quote.netCostSats),
    new_price: priceAfter(quote.newShares, beta, outcomeIndex),
  });
}

/** The TX-PoW settings of a market from its market_get JSON, or undefined when the market has none. */
export function marketTxPow(market: { tx_pow_hash_selector?: number; tx_pow_ordering?: number; tx_pow_difficulty?: number }): TruthcoinTxPow | undefined {
  const difficulty = market.tx_pow_difficulty ?? 0;
  if (difficulty === 0) {
    return undefined;
  }
  return { hashSelector: market.tx_pow_hash_selector ?? 0, ordering: market.tx_pow_ordering ?? 0, difficulty };
}

/** The tip hash that a trade names. Throws when the wallet state is more than `maxTradeBlockAge` blocks behind the node. */
export function tradePrevBlockHash(tip: { height: number; hash: Uint8Array } | undefined, nodeHeight: number): Uint8Array {
  if (tip === undefined || tip.hash.length !== 32) {
    throw new Error('the wallet has no Truthcoin tip yet');
  }
  if (nodeHeight - tip.height > maxTradeBlockAge) {
    throw new Error(`the Truthcoin tip of the wallet is ${nodeHeight - tip.height} blocks old`);
  }
  return tip.hash;
}

/** Calls `search` on nonce ranges of `chunk` until it finds a nonce. */
export async function findPowNonce(
  search: (start: bigint, count: bigint) => bigint | undefined | Promise<bigint | undefined>,
  chunk = 50_000n,
  signal?: AbortSignal,
): Promise<bigint> {
  for (let start = 0n; ; start += chunk) {
    signal?.throwIfAborted();
    const nonce = await search(start, chunk);
    if (nonce !== undefined) {
      return nonce;
    }
  }
}

const decoder = new TextDecoder();
const encoder = new TextEncoder();

interface TxJson {
  transaction: { inputs: unknown[]; outputs: { address: string; content: Record<string, unknown> }[] };
}

const txJson = (raw: Uint8Array): TxJson => JSON.parse(decoder.decode(raw)) as TxJson;

/** The number of inputs of a signed transaction. The signer spends a prefix of the coins it gets. */
export function txInputCount(raw: Uint8Array): number {
  return txJson(raw).transaction.inputs.length;
}

/** The plain value outputs of a signed transaction, with their output index. */
export function txValueOutputs(raw: Uint8Array): { vout: number; address: string; valueSats: bigint }[] {
  return txJson(raw).transaction.outputs.flatMap((o, vout) =>
    typeof o.content.Value === 'number' ? [{ vout, address: o.address, valueSats: BigInt(o.content.Value) }] : [],
  );
}

/** The signed transaction and the trailing byte field of a `{ transaction, <field> }` signer result. */
export function splitSigned(bytes: Uint8Array, field: string): { transaction: Uint8Array; value: Uint8Array } {
  const text = decoder.decode(bytes);
  const head = '{"transaction":';
  const tail = `,"${field}":`;
  const cut = text.lastIndexOf(tail);
  if (!text.startsWith(head) || cut < 0 || !text.endsWith('}')) {
    throw new Error(`the signer result has no ${field}`);
  }
  const value = JSON.parse(text.slice(cut + tail.length, -1)) as number[];
  return { transaction: encoder.encode(text.slice(head.length, cut)), value: Uint8Array.from(value) };
}

/** A decision as a ballot normalizes it. */
export interface BallotDecision {
  kind: 'binary' | 'scaled' | 'category';
  options: string[];
  scaleMin: number | null;
  scaleMax: number | null;
}

/** The node normalized vote: a scaled value maps to 0..1, and null is Inconclusive. */
export function normalizeVote(decision: BallotDecision, value: number | null): number {
  if (value === null) {
    return decision.kind === 'category' ? decision.options.length : 0.5;
  }
  if (decision.kind === 'scaled' && decision.scaleMin !== null && decision.scaleMax !== null) {
    const range = decision.scaleMax - decision.scaleMin;
    return range === 0 ? 0.5 : (value - decision.scaleMin) / range;
  }
  return value;
}

/** The voting period of a decision id: its period index plus one. */
export function decisionVotingPeriod(decisionIdHex: string): number {
  const bytes = fromHex(decisionIdHex);
  if (bytes.length !== 4) {
    throw new Error(`decision id ${decisionIdHex} is not 4 bytes`);
  }
  const id = new DataView(bytes.buffer, bytes.byteOffset, 4).getUint32(0);
  return ((id >>> 16) & 0x7fff) + 1;
}
