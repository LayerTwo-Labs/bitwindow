'use client';

import { ValueRow } from '@/components/modern/parts';
import { copyText } from '@/components/ui';
import { useExplorer } from '@/lib/core-network';
import { shortId } from '@/lib/format';

/** The chain of a transaction: the block explorer knows only L1 transactions. */
export type TxidLayer = 'l1' | 'sidechain';

/** A row with the short TXID. A tap opens an L1 transaction in the block explorer in a new tab, and copies a sidechain TXID. */
export function TxidRow({
  txid,
  label = 'TXID',
  keep,
  layer = 'l1',
}: {
  txid: string;
  label?: string;
  keep?: number;
  layer?: TxidLayer;
}) {
  const explorer = useExplorer();
  const open = layer === 'l1' && explorer ? () => void window.open(explorer.tx(txid), '_blank', 'noopener,noreferrer') : undefined;
  return (
    <ValueRow
      label={label}
      value={shortId(txid, keep)}
      title={txid}
      onClick={layer === 'sidechain' ? () => void copyText(txid) : open}
    />
  );
}
