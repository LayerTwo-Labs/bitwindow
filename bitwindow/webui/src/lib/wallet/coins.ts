/** A coin the wallet can spend. */
export type Coin = {
  txid: string;
  vout: number;
  valueSats: bigint;
  address: string;
  /** Zero for a coin in the mempool. */
  blockHeight: number;
};

/** The change below this goes to the fee, as the orchestrator does for a fixed fee. */
export const changeDustSats = 546n;

/** The weight of one signed P2WPKH input, with a 72-byte signature. */
export const p2wpkhInputWeight = 41 * 4 + 1 + 1 + 72 + 1 + 33;

const p2wpkhScriptLength = 22;

function varIntLength(n: number): number {
  return n < 0xfd ? 1 : n <= 0xffff ? 3 : 5;
}

function outputWeight(scriptLength: number): number {
  return (8 + varIntLength(scriptLength) + scriptLength) * 4;
}

/** The virtual size of a segwit transaction of P2WPKH inputs and outputs with these script lengths. */
export function txVBytes(inputCount: number, outputScriptLengths: number[]): number {
  const overhead = (4 + varIntLength(inputCount) + varIntLength(outputScriptLengths.length) + 4) * 4 + 2;
  const weight =
    overhead + inputCount * p2wpkhInputWeight + outputScriptLengths.reduce((sum, len) => sum + outputWeight(len), 0);
  return Math.ceil(weight / 4);
}

/** The Bitcoin Core dust limit of an output at the default 3 sat/vB dust relay fee. */
export function dustSats(script: Uint8Array): bigint {
  if (script[0] === 0x6a) {
    return 0n;
  }
  const isWitness = script.length >= 4 && script.length <= 42 && (script[0] === 0 || (script[0] >= 0x51 && script[0] <= 0x60));
  const spendSize = isWitness ? 32 + 4 + 1 + Math.floor(107 / 4) + 4 : 148;
  const outputSize = 8 + varIntLength(script.length) + script.length;
  return BigInt((outputSize + spendSize) * 3);
}

/** Confirmed coins first, then the largest. */
export function spendOrder(coins: Coin[]): Coin[] {
  return [...coins].sort((a, b) => {
    const confirmed = Number(b.blockHeight > 0) - Number(a.blockHeight > 0);
    if (confirmed !== 0) {
      return confirmed;
    }
    return a.valueSats === b.valueSats ? 0 : a.valueSats < b.valueSats ? 1 : -1;
  });
}

export type Selection = { inputs: Coin[]; feeSats: bigint; changeSats: bigint };

/** The fee of a rate or a fixed fee in sats. */
export type FeeRule = { satPerVByte: number } | { fixedSats: bigint };

function feeFor(rule: FeeRule, inputCount: number, outputScriptLengths: number[]): bigint {
  if ('fixedSats' in rule) {
    return rule.fixedSats;
  }
  return BigInt(Math.ceil(txVBytes(inputCount, outputScriptLengths) * rule.satPerVByte));
}

/**
 * Picks coins in spend order until they pay the outputs and the fee. Change below changeDustSats goes to the fee.
 * Returns null when the coins cannot pay.
 */
export function selectCoins(coins: Coin[], outputs: { valueSats: bigint; scriptLength: number }[], fee: FeeRule): Selection | null {
  const target = outputs.reduce((sum, o) => sum + o.valueSats, 0n);
  const lengths = outputs.map((o) => o.scriptLength);
  const inputs: Coin[] = [];
  let total = 0n;
  for (const coin of spendOrder(coins)) {
    inputs.push(coin);
    total += coin.valueSats;
    const feeNoChange = feeFor(fee, inputs.length, lengths);
    if (total < target + feeNoChange) {
      continue;
    }
    const feeWithChange = feeFor(fee, inputs.length, [...lengths, p2wpkhScriptLength]);
    const change = total - target - feeWithChange;
    if (change >= changeDustSats) {
      return { inputs, feeSats: feeWithChange, changeSats: change };
    }
    return { inputs, feeSats: total - target, changeSats: 0n };
  }
  return null;
}
