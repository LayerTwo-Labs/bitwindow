import type { FrozenOutpoint, UnspentOutput } from '@/gen/walletmanager/v1/walletmanager_pb';
import { formatCoin } from '@/lib/format';
import type { Tone } from '@/lib/l1';

/** "txid:vout", with the txid in lower case. */
export function outpointKey(txid: string, vout: number): string {
  return `${txid.toLowerCase()}:${vout}`;
}

export function utxoKey(utxo: UnspentOutput): string {
  return outpointKey(utxo.txid, utxo.vout);
}

/** The outpoints of a "txid:vout,txid:vout" list. */
export function parseOutpoints(text: string): FrozenOutpointInit[] {
  return text
    .split(',')
    .map((part) => part.trim())
    .filter(Boolean)
    .flatMap((part) => {
      const sep = part.lastIndexOf(':');
      const vout = Number(part.slice(sep + 1));
      if (sep <= 0 || !Number.isInteger(vout) || vout < 0) {
        return [];
      }
      return [{ txid: part.slice(0, sep).toLowerCase(), vout }];
    });
}

/** The wallet coins that text names, and whether the wallet holds every one. */
export function pickCoins(text: string, utxos: UnspentOutput[]): { inputs: UnspentOutput[]; complete: boolean } {
  const parts = new Set(
    text
      .split(',')
      .map((part) => part.trim().toLowerCase())
      .filter(Boolean),
  );
  const wanted = new Set(parseOutpoints(text).map((o) => outpointKey(o.txid, o.vout)));
  const inputs = utxos.filter((u) => wanted.has(utxoKey(u)));
  return { inputs, complete: wanted.size === parts.size && inputs.length === wanted.size };
}

export type FrozenOutpointInit = { txid: string; vout: number };

export type CoinHold = 'none' | 'frozen' | 'locked';

/** The holds on the coins: the frozen set and the inputs of the saved transactions. */
export type CoinHolds = { frozen: Set<string>; locked: Set<string> };

export function coinHolds(frozen: FrozenOutpoint[], drafts: FrozenOutpoint[]): CoinHolds {
  return {
    frozen: new Set(frozen.map((o) => outpointKey(o.txid, o.vout))),
    locked: new Set(drafts.map((o) => outpointKey(o.txid, o.vout))),
  };
}

export function holdOf(holds: CoinHolds, key: string): CoinHold {
  if (holds.locked.has(key)) {
    return 'locked';
  }
  return holds.frozen.has(key) ? 'frozen' : 'none';
}

export function isHeld(holds: CoinHolds, key: string): boolean {
  return holdOf(holds, key) !== 'none';
}

/** The frozen set after a freeze or an unfreeze of one coin. */
export function withFrozen(frozen: FrozenOutpoint[], key: string, freeze: boolean): FrozenOutpointInit[] {
  const rest = frozen.map((o) => ({ txid: o.txid, vout: o.vout })).filter((o) => outpointKey(o.txid, o.vout) !== key);
  if (!freeze) {
    return rest;
  }
  const [txid, vout] = [key.slice(0, key.lastIndexOf(':')), Number(key.slice(key.lastIndexOf(':') + 1))];
  return [...rest, { txid, vout }];
}

export function utxoStatus(utxo: UnspentOutput, holds: CoinHolds): string {
  switch (holdOf(holds, utxoKey(utxo))) {
    case 'locked':
      return 'Locked';
    case 'frozen':
      return 'Frozen';
    default:
      return utxo.confirmations === 0 ? 'Pending' : 'Spendable';
  }
}

export function utxoTone(status: string): Tone {
  if (status === 'Locked' || status === 'Frozen') {
    return 'info';
  }
  return status === 'Pending' ? 'warning' : 'success';
}

/** "Yes", "No", or null when the split engine has not checked the coin. */
export function utxoSplitText(utxo: UnspentOutput): string | null {
  return utxo.splittable === undefined ? null : utxo.splittable ? 'Yes' : 'No';
}

/** The second line of the status of a coin row. [denial] is the denial state of the coin, such as "Active (1/3)". */
export function utxoStatusDetail(utxo: UnspentOutput, denial: string | null = null): string {
  if (utxo.confirmations === 0) {
    return utxo.isChange ? 'Change, 0 conf.' : '0 conf.';
  }
  if (denial !== null) {
    return `Deniability ${denial}`;
  }
  const split = utxoSplitText(utxo);
  return split === null ? '' : `Split: ${split.toLowerCase()}`;
}

export function utxoTime(utxo: UnspentOutput): Date | null {
  return utxo.receivedAt ? new Date(Number(utxo.receivedAt.seconds) * 1000 + Math.floor(utxo.receivedAt.nanos / 1e6)) : null;
}

export function utxoMatchesSearch(utxo: UnspentOutput, query: string, label = utxo.label): boolean {
  return utxoKey(utxo).includes(query) || utxo.address.toLowerCase().includes(query) || label.toLowerCase().includes(query);
}

export type UtxoSort = 'label' | 'frozen' | 'address' | 'date' | 'value';

const holdRank: Record<CoinHold, number> = { none: 0, frozen: 1, locked: 2 };

export function sortUtxos(
  utxos: UnspentOutput[],
  column: UtxoSort,
  ascending: boolean,
  holds: CoinHolds,
  labelOf: (utxo: UnspentOutput) => string = (utxo) => utxo.label,
): UnspentOutput[] {
  const compare = (a: UnspentOutput, b: UnspentOutput): number => {
    switch (column) {
      case 'label':
        return labelOf(a).localeCompare(labelOf(b));
      case 'frozen':
        return holdRank[holdOf(holds, utxoKey(a))] - holdRank[holdOf(holds, utxoKey(b))];
      case 'address':
        return a.address.localeCompare(b.address);
      case 'value':
        return a.amountSats < b.amountSats ? -1 : a.amountSats > b.amountSats ? 1 : 0;
      case 'date': {
        const diff = (utxoTime(a)?.getTime() ?? 0) - (utxoTime(b)?.getTime() ?? 0);
        return diff !== 0 ? diff : utxoKey(a).localeCompare(utxoKey(b));
      }
    }
  };
  return [...utxos].sort((a, b) => (ascending ? compare(a, b) : compare(b, a)));
}

/** A group of coins in one value range. */
export type UtxoBucket = { label: string; valueSats: bigint; count: number; outpoints: string[] };

/** Upper bounds in sats of the buckets: 0.001, 0.01, 0.1, 1 and 10 coins. */
const bucketBounds = [100_000n, 1_000_000n, 10_000_000n, 100_000_000n, 1_000_000_000n];
export const bucketLabels = ['< 0.001', '0.001–0.01', '0.01–0.1', '0.1–1', '1–10', '> 10'];
export const phoneBucketLabels = ['<.001', '.001–.01', '.01–.1', '.1–1', '1–10', '>10'];

/** The coins sorted into the six buckets, smallest first. A bucket with no coins stays in the list. */
export function utxoBuckets(utxos: UnspentOutput[], labels = bucketLabels): UtxoBucket[] {
  const buckets = labels.map((label) => ({ label, valueSats: 0n, count: 0, outpoints: [] as string[] }));
  for (const utxo of utxos) {
    let index = bucketBounds.findIndex((bound) => utxo.amountSats < bound);
    if (index < 0) {
      index = bucketBounds.length;
    }
    const bucket = buckets[index];
    bucket.valueSats += utxo.amountSats;
    bucket.count += 1;
    bucket.outpoints.push(utxoKey(utxo));
  }
  return buckets;
}

/** True when more than one coin sits in buckets that each hold less than 5% of the value. */
export function hasSmallUtxos(buckets: UtxoBucket[]): boolean {
  const total = buckets.reduce((sum, b) => sum + b.valueSats, 0n);
  if (total === 0n) {
    return false;
  }
  const small = buckets.filter((b) => b.count > 0 && b.valueSats * 100n < total * 5n);
  return small.reduce((sum, b) => sum + b.count, 0) > 1;
}

/** What "Pay from" shows: the coin selection strategy, or the coins the user picked by hand. */
export function payFromLabel(selected: UnspentOutput[], unit: string, strategy: string): string {
  if (selected.length === 0) {
    return strategy;
  }
  const total = selected.reduce((sum, u) => sum + u.amountSats, 0n);
  return `${selected.length} ${selected.length === 1 ? 'UTXO' : 'UTXOs'} · ${formatCoin(total, unit)}`;
}
