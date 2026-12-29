'use client';

import { ValueRow } from '@/components/modern/parts';
import { useExplorer } from '@/lib/core-network';
import { shortId } from '@/lib/format';

/** A row with the short TXID of an L1 transaction. A tap opens the transaction in the block explorer in a new tab. */
export function TxidRow({ txid, label = 'TXID', keep }: { txid: string; label?: string; keep?: number }) {
  const explorer = useExplorer();
  return (
    <ValueRow
      label={label}
      value={shortId(txid, keep)}
      title={txid}
      onClick={explorer ? () => void window.open(explorer.tx(txid), '_blank', 'noopener,noreferrer') : undefined}
    />
  );
}
