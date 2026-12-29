import type { Utxo } from '@/gen/web/v1/chain_pb';
import type { WalletNetwork } from '@/lib/wallet-core';
import { toHex } from '@/lib/wallet/bytes';

/** Truthcoin blocks from its block until Truthcoin lets a coinbase output spend. */
export const truthcoinCoinbaseMaturity = 50;

/** Mainchain blocks from its deposit block until Truthcoin lets a deposit output spend. */
export function truthcoinDepositMaturity(network: WalletNetwork): number {
  return network === 'signet' ? 1 : 50;
}

export interface TruthcoinMaturityHeights {
  network: WalletNetwork;
  l1Tip: number;
  truthcoinTip: number;
  /** The L1 block height of each deposit, by display txid. Null for a deposit older than the read window. */
  depositHeights: ReadonlyMap<string, number | null>;
}

/** The display txid of the L1 deposit of utxo, or undefined for an output that is not a deposit. */
export function truthcoinDepositTxid(utxo: Utxo): string | undefined {
  const kind = utxo.truthcoinOutpoint?.kind;
  return kind?.case === 'deposit' ? toHex(kind.value.txid.slice().reverse()) : undefined;
}

/** True when Truthcoin lets the next block spend utxo. */
export function truthcoinOutputMature(utxo: Utxo, h: TruthcoinMaturityHeights): boolean {
  const kind = utxo.truthcoinOutpoint?.kind;
  switch (kind?.case) {
    case 'coinbase':
      return utxo.height !== undefined && h.truthcoinTip + 1 - utxo.height >= truthcoinCoinbaseMaturity;
    case 'deposit': {
      const height = h.depositHeights.get(toHex(kind.value.txid.slice().reverse()));
      return height === null || (height !== undefined && h.l1Tip - height >= truthcoinDepositMaturity(h.network));
    }
    default:
      return true;
  }
}
