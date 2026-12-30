import type { ThunderOutPoint, Utxo } from '@/gen/web/v1/chain_pb';
import { toHex } from '@/lib/wallet/bytes';

/** Mainchain blocks from its deposit block until Thunder or BitNames lets a deposit output spend. */
export const depositMaturity = 50;
/** Sidechain blocks from its block until Thunder or BitNames lets a coinbase output spend. */
export const coinbaseMaturity = 50;

export interface MaturityHeights {
  l1Tip: number;
  thunderTip: number;
}

/** The display txid of the L1 deposit of utxo, or undefined for an output that is not a deposit. */
export function depositTxid(utxo: Utxo): string | undefined {
  return outpointDepositTxid(utxo.thunderOutpoint);
}

/** The display txid of the L1 deposit of a BitNames utxo, or undefined for an output that is not a deposit. */
export function bitnamesDepositTxid(utxo: Utxo): string | undefined {
  return outpointDepositTxid(utxo.bitnamesOutpoint);
}

function outpointDepositTxid(outpoint: ThunderOutPoint | undefined): string | undefined {
  const kind = outpoint?.kind;
  return kind?.case === 'deposit' ? toHex(kind.value.txid.slice().reverse()) : undefined;
}

/** True when Thunder lets the next block spend utxo. */
export function thunderOutputMature(utxo: Utxo, h: MaturityHeights): boolean {
  return outpointMature(utxo.thunderOutpoint, utxo, h.thunderTip, h.l1Tip);
}

/** True when BitNames lets the next block spend utxo. */
export function bitnamesOutputMature(utxo: Utxo, h: BitNamesMaturityHeights): boolean {
  return outpointMature(utxo.bitnamesOutpoint, utxo, h.bitnamesTip, h.l1Tip);
}

export interface BitNamesMaturityHeights {
  l1Tip: number;
  bitnamesTip: number;
}

function outpointMature(outpoint: ThunderOutPoint | undefined, utxo: Utxo, sideTip: number, l1Tip: number): boolean {
  switch (outpoint?.kind.case) {
    case 'coinbase':
      return utxo.height !== undefined && sideTip + 1 - utxo.height >= coinbaseMaturity;
    case 'deposit':
      return depositSpendable(utxo.spendableL1Height, l1Tip);
    default:
      return true;
  }
}

/** True when the sidechain lets the next block spend a deposit. A deposit with no known L1 block is older than the server index. */
export function depositSpendable(spendableL1Height: number | undefined, l1Tip: number): boolean {
  return spendableL1Height === undefined || l1Tip >= spendableL1Height;
}
