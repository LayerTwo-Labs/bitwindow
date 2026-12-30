import type { ThunderOutPoint, Utxo } from '@/gen/web/v1/chain_pb';
import { toHex } from '@/lib/wallet/bytes';

/** Mainchain blocks from its deposit block until Thunder or BitNames lets a deposit output spend. */
export const depositMaturity = 50;
/** Sidechain blocks from its block until Thunder or BitNames lets a coinbase output spend. */
export const coinbaseMaturity = 50;

export interface MaturityHeights {
  l1Tip: number;
  thunderTip: number;
  /** The L1 block height of each deposit, by display txid. Null for a deposit older than the read window. */
  depositHeights: ReadonlyMap<string, number | null>;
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
  return outpointMature(utxo.thunderOutpoint, utxo.height, h.thunderTip, h);
}

/** True when BitNames lets the next block spend utxo. */
export function bitnamesOutputMature(utxo: Utxo, h: BitNamesMaturityHeights): boolean {
  return outpointMature(utxo.bitnamesOutpoint, utxo.height, h.bitnamesTip, h);
}

export interface BitNamesMaturityHeights {
  l1Tip: number;
  bitnamesTip: number;
  /** The L1 block height of each deposit, by display txid. Null for a deposit older than the read window. */
  depositHeights: ReadonlyMap<string, number | null>;
}

function outpointMature(
  outpoint: ThunderOutPoint | undefined,
  height: number | undefined,
  sideTip: number,
  h: { l1Tip: number; depositHeights: ReadonlyMap<string, number | null> },
): boolean {
  const kind = outpoint?.kind;
  switch (kind?.case) {
    case 'coinbase':
      return height !== undefined && sideTip + 1 - height >= coinbaseMaturity;
    case 'deposit': {
      const depositHeight = h.depositHeights.get(toHex(kind.value.txid.slice().reverse()));
      return depositHeight === null || (depositHeight !== undefined && h.l1Tip - depositHeight >= depositMaturity);
    }
    default:
      return true;
  }
}
