import type { Utxo } from '@/gen/web/v1/chain_pb';
import { toHex } from '@/lib/wallet/bytes';

/** Mainchain blocks from its deposit block until Thunder lets a deposit output spend. */
export const depositMaturity = 50;
/** Thunder blocks from its block until Thunder lets a coinbase output spend. */
export const coinbaseMaturity = 50;

export interface MaturityHeights {
  l1Tip: number;
  thunderTip: number;
  /** The L1 block height of each deposit, by display txid. Null for a deposit older than the read window. */
  depositHeights: ReadonlyMap<string, number | null>;
}

/** The display txid of the L1 deposit of utxo, or undefined for an output that is not a deposit. */
export function depositTxid(utxo: Utxo): string | undefined {
  const kind = utxo.thunderOutpoint?.kind;
  return kind?.case === 'deposit' ? toHex(kind.value.txid.slice().reverse()) : undefined;
}

/** True when Thunder lets the next block spend utxo. */
export function thunderOutputMature(utxo: Utxo, h: MaturityHeights): boolean {
  const kind = utxo.thunderOutpoint?.kind;
  switch (kind?.case) {
    case 'coinbase':
      return utxo.height !== undefined && h.thunderTip + 1 - utxo.height >= coinbaseMaturity;
    case 'deposit': {
      const height = h.depositHeights.get(toHex(kind.value.txid.slice().reverse()));
      return height === null || (height !== undefined && h.l1Tip - height >= depositMaturity);
    }
    default:
      return true;
  }
}
