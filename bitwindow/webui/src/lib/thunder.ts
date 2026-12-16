export type PendingBundle = { totalSats: bigint; count: number; txids: Set<string> };

type Outpoint = { Regular?: { txid?: string } };
type Output = { content?: { Withdrawal?: { value?: number; value_sats?: number } } };

/** Reads the withdrawals in the bundle JSON of GetPendingWithdrawalBundle. Empty JSON is no bundle. */
export function parsePendingBundle(json: string): PendingBundle {
  const out: PendingBundle = { totalSats: 0n, count: 0, txids: new Set() };
  if (!json.trim()) {
    return out;
  }
  const bundle = JSON.parse(json) as { spend_utxos?: [Outpoint, Output][] } | null;
  for (const [outpoint, output] of bundle?.spend_utxos ?? []) {
    const withdrawal = output?.content?.Withdrawal;
    const value = withdrawal?.value_sats ?? withdrawal?.value;
    if (value === undefined) {
      continue;
    }
    out.totalSats += BigInt(value);
    out.count += 1;
    if (outpoint?.Regular?.txid) {
      out.txids.add(outpoint.Regular.txid);
    }
  }
  return out;
}

/** Default Thunder fee of a send, in sats. */
export const thunderFeeSats = 1000n;

/** Default mainchain fee of a withdrawal, in sats. */
export const withdrawMainFeeSats = 10_000n;
