import { type Timestamp, timestampDate } from '@bufbuild/protobuf/wkt';
import type { DenialInfo } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import type { UnspentOutput as BitwindowdUtxo } from '@/gen/wallet/v1/wallet_pb';
import type { UnspentOutput } from '@/gen/walletmanager/v1/walletmanager_pb';
import { formatCoin, parseCoin } from '@/lib/format';
import type { Tone } from '@/lib/l1';
import { compactDuration } from '@/lib/mempool-watch';
import { outpointKey, utxoKey, utxoTime } from '@/lib/utxos';

/** The fee of one hop, in sats. It matches server/engines/deniability_engine.go. */
export const feePerHopSats = 10_000;

export const dustSats = 546;

/** The smallest UTXO that pays for [hops] and [targetSizes]. It matches DenialMinValue in the deniability engine. */
export function minValueSats(hops: number, targetSizes: number[] = []): number {
  return (
    hops * (feePerHopSats + dustSats) +
    dustSats +
    targetSizes.reduce((sum, s) => sum + Math.max(s, dustSats) - dustSats, 0)
  );
}

/** The most hops that a UTXO of [valueSats] pays for. */
export function maxHops(valueSats: number): number {
  return Math.max(Math.floor((valueSats - dustSats) / (feePerHopSats + dustSats)), 0);
}

export type DenialFields = { hops: string; minutes: string; hours: string; days: string };

export const normalDefaults: DenialFields = { hops: '3', minutes: '15', hours: '0', days: '0' };

export const paranoidDefaults: DenialFields = { hops: '6', minutes: '0', hours: '0', days: '2' };

/** A wallet UTXO and the denial that bitwindowd holds for it. */
export type DenialCoin = {
  output: string;
  txid: string;
  vout: number;
  valueSats: number;
  receivedAt: Date | null;
  denial?: DenialInfo;
};

/** The denial of each UTXO that bitwindowd lists, by "txid:vout". */
export function denialsByOutput(utxos: BitwindowdUtxo[]): Map<string, DenialInfo> {
  const denials = new Map<string, DenialInfo>();
  for (const utxo of utxos) {
    if (!utxo.denialInfo) {
      continue;
    }
    const sep = utxo.output.lastIndexOf(':');
    denials.set(outpointKey(utxo.output.slice(0, sep), Number(utxo.output.slice(sep + 1))), utxo.denialInfo);
  }
  return denials;
}

export function denialCoin(utxo: UnspentOutput, denials: Map<string, DenialInfo>): DenialCoin {
  const output = utxoKey(utxo);
  return {
    output,
    txid: utxo.txid.toLowerCase(),
    vout: utxo.vout,
    valueSats: Number(utxo.amountSats),
    receivedAt: utxoTime(utxo),
    denial: denials.get(output),
  };
}

function timeOf(ts: Timestamp | undefined): Date | null {
  return ts ? timestampDate(ts) : null;
}

/** True when the denial still has a hop to run. A next time of the epoch means no next hop. */
export function hasScheduledNext(info: DenialInfo): boolean {
  const next = timeOf(info.nextExecutionTime);
  return next !== null && next.getTime() !== 0;
}

export type DenialStatus = 'none' | 'ongoing' | 'paused' | 'completed' | 'cancelled';

export const denialStatusLabel: Record<DenialStatus, string> = {
  none: '-',
  ongoing: 'Ongoing',
  paused: 'Paused',
  completed: 'Completed',
  cancelled: 'Cancelled',
};

export function denialStatus(coin: DenialCoin): DenialStatus {
  const info = coin.denial;
  if (!info) {
    return 'none';
  }
  // A later pause or cancel of the plan does not apply to the change of a hop.
  if (info.isChange) {
    return 'completed';
  }
  if (info.cancelTime) {
    return 'cancelled';
  }
  if (info.pausedAt) {
    return 'paused';
  }
  return hasScheduledNext(info) ? 'ongoing' : 'completed';
}

/** The denial state with its hops, such as "Paused (1/3)". */
export function denialStatusWithHops(coin: DenialCoin): string {
  const hops = coin.denial?.hopsCompleted ?? 0;
  const total = coin.denial?.numHops ?? 0;
  switch (denialStatus(coin)) {
    case 'none':
      return '-';
    case 'completed':
      return `Done (${hops})`;
    case 'cancelled':
      return `Cancelled (${hops})`;
    case 'paused':
      return `Paused (${hops}/${total})`;
    case 'ongoing':
      return `Active (${hops}/${total})`;
  }
}

/** The state of a denial in the Modern look, such as "Active" or "No deniability". */
export function denialStateText(coin: DenialCoin): string {
  const status = denialStatus(coin);
  return status === 'none' ? 'No deniability' : status === 'ongoing' ? 'Active' : denialStatusLabel[status];
}

/** True while the denial of the UTXO runs or waits. */
export function denialRuns(coin: DenialCoin): boolean {
  const status = denialStatus(coin);
  return status === 'ongoing' || status === 'paused';
}

/** "1 hop", "3 hops". */
export function hopsText(count: number): string {
  return `${count} ${hopWord(count)}`;
}

/** True when the UTXO matches the lowercase query by output, state or denial ID. */
export function denialMatches(coin: DenialCoin, query: string): boolean {
  return (
    coin.output.toLowerCase().includes(query) ||
    denialStateText(coin).toLowerCase().includes(query) ||
    `${coin.denial?.id ?? 0n}` === query
  );
}

/** A delay as "2 days 3 hr", with no zero parts. */
export function delayText(fields: DenialFields): string {
  const n = (text: string) => parseWhole(text) ?? 0;
  const [d, h, m] = [n(fields.days), n(fields.hours), n(fields.minutes)];
  const parts = [
    ...(d > 0 ? [`${d} ${d === 1 ? 'day' : 'days'}`] : []),
    ...(h > 0 ? [`${h} hr`] : []),
    ...(m > 0 ? [`${m} min`] : []),
  ];
  return parts.length === 0 ? '0 min' : parts.join(' ');
}

/** A set of defaults as "3 hops, up to 15 min". */
export function defaultsText(fields: DenialFields): string {
  return `${hopsText(hopsOf(fields.hops))}, up to ${delayText(fields)}`;
}

/** True when the fields hold exactly the defaults. */
export function usesDefaults(fields: DenialFields, defaults: DenialFields): boolean {
  return (
    fields.hops === defaults.hops &&
    fields.minutes === defaults.minutes &&
    fields.hours === defaults.hours &&
    fields.days === defaults.days
  );
}

/** True when the user can pause, resume or cancel the denial from this UTXO. */
export function denialCanControl(coin: DenialCoin): boolean {
  const status = denialStatus(coin);
  return !coin.denial?.isChange && (status === 'ongoing' || status === 'paused');
}

/** Hops as done/total, or "0" when the UTXO has no denial. */
export function denialHopsLabel(coin: DenialCoin): string {
  return coin.denial ? `${coin.denial.hopsCompleted}/${coin.denial.numHops}` : '0';
}

/** The hop transactions of a denial up to the one that made the UTXO. */
export function denialHopTxids(info: DenialInfo): string[] {
  return [...new Set(info.executions.map((e) => e.toTxid))].slice(0, info.hopsCompleted);
}

/** Time until the next hop, such as "in 2h05m", or "-" when no hop is scheduled. */
export function denialNextLabel(info: DenialInfo, now: Date): string {
  const next = timeOf(info.nextExecutionTime);
  if (!next || next.getTime() === 0) {
    return '-';
  }
  const left = next.getTime() - now.getTime();
  return left < 1000 ? 'now' : `in ${compactDuration(left)}`;
}

export function denialNextTime(info: DenialInfo): Date | null {
  return hasScheduledNext(info) ? timeOf(info.nextExecutionTime) : null;
}

/** The status line of the UTXO details, such as "Ongoing (1/3 hops)". */
export function denialDetailStatus(coin: DenialCoin): string {
  const status = denialStatus(coin);
  if (status === 'none') {
    return 'No deniability';
  }
  if (status === 'ongoing') {
    return `Ongoing (${coin.denial?.hopsCompleted}/${coin.denial?.numHops} hops)`;
  }
  return denialStatusLabel[status];
}

export const denialStatusTone: Record<DenialStatus, Tone> = {
  none: 'neutral',
  ongoing: 'info',
  paused: 'warning',
  completed: 'success',
  cancelled: 'error',
};

export type DenialAction = 'deny' | 'pause' | 'resume' | 'cancel';

export const denialActionLabel: Record<DenialAction, string> = {
  deny: 'Deny',
  pause: 'Pause',
  resume: 'Resume',
  cancel: 'Cancel',
};

/** The first action of a UTXO: Pause, Resume or Deny. */
export function denialPrimaryAction(coin: DenialCoin): DenialAction {
  if (!denialCanControl(coin)) {
    return 'deny';
  }
  return denialStatus(coin) === 'paused' ? 'resume' : 'pause';
}

/** The UTXOs that Deny All starts a denial on. */
export function coinsWithoutDenial(coins: DenialCoin[]): DenialCoin[] {
  return coins.filter((c) => {
    const info = c.denial;
    if (!info) {
      return true;
    }
    return info.cancelTime !== undefined || (!hasScheduledNext(info) && (info.isChange || !info.pausedAt));
  });
}

/** What the Deny All strip says about the coins of the active wallet. */
export function denyAllState(input: {
  coinsRead: boolean;
  readError: string | null;
  utxoCount: number;
  withoutDenial: number;
}): { text: string; canDeny: boolean } {
  if (input.readError !== null) {
    return { text: 'Could not read the UTXOs', canDeny: false };
  }
  if (!input.coinsRead) {
    return { text: 'Reading the UTXOs', canDeny: false };
  }
  if (input.utxoCount === 0) {
    return { text: 'This wallet has no UTXOs to deny', canDeny: false };
  }
  if (input.withoutDenial === 0) {
    return { text: 'All UTXOs already have active deniability', canDeny: false };
  }
  return { text: `Click here to start deniability on all ${input.withoutDenial} UTXOs`, canDeny: true };
}

export type DenialSort = 'txid' | 'id' | 'status' | 'hops' | 'next' | 'timestamp' | 'amount';

// A UTXO with no value for the column sorts after the others.
const missing = Number.MAX_SAFE_INTEGER;
const missingText = '￿';

/** The sort value of a UTXO in a column of the denial table. */
export function denialSortValue(coin: DenialCoin, column: DenialSort): string | number {
  const info = coin.denial;
  switch (column) {
    case 'txid':
      return coin.output;
    case 'id':
      return Number(info?.id ?? 0n);
    case 'status':
      return info ? denialStatusLabel[denialStatus(coin)] : missingText;
    case 'hops':
      return info ? info.hopsCompleted : missing;
    case 'next':
      return info?.nextExecutionTime ? (timeOf(info.nextExecutionTime)?.getTime() ?? missing) : missing;
    case 'timestamp':
      return coin.receivedAt?.getTime() ?? missing;
    case 'amount':
      return coin.valueSats;
  }
}

/** The whole number of a field, or null when the text is no whole number. */
export function parseWhole(text: string): number | null {
  return /^[+-]?\d+$/.test(text.trim()) ? Number(text.trim()) : null;
}

export function hopsOf(text: string): number {
  return parseWhole(text) ?? 3;
}

export function delaySeconds(fields: DenialFields): number {
  const n = (text: string) => parseWhole(text) ?? 0;
  return n(fields.minutes) * 60 + n(fields.hours) * 3600 + n(fields.days) * 86400;
}

export function hopWord(count: number): string {
  return count === 1 ? 'hop' : 'hops';
}

/** The target sizes in sats that the user entered, for the first [hops] fields. */
export function targetSizes(texts: string[], hops: number): number[] {
  return texts
    .slice(0, Math.max(hops, 0))
    .map((t) => Number(parseCoin(t.trim()) ?? 0n))
    .filter((s) => s > 0);
}

/** The UTXOs of a batch that pay for [hops]. */
export function payingCoins(coins: DenialCoin[], hops: number): DenialCoin[] {
  return coins.filter((c) => c.valueSats >= minValueSats(hops));
}

/** Why the denial cannot start, or null. A batch has no single [valueSats]. */
export function denialInputError(input: {
  hops: number;
  delaySeconds: number;
  batch: DenialCoin[] | null;
  valueSats: number | null;
  sizes: number[];
  symbol: string;
}): string | null {
  const { hops, batch, sizes } = input;
  if (hops < 1) {
    return 'Enter 1 hop or more.';
  }
  if (input.delaySeconds < 1) {
    return 'Enter a delay of 1 minute or more.';
  }
  const paying = batch ? payingCoins(batch, hops) : [];
  if (batch && paying.length === 0) {
    return `No UTXO can pay for ${hops} ${hopWord(hops)}.`;
  }
  const value = batch ? Math.min(...paying.map((c) => c.valueSats)) : input.valueSats;
  if (value !== null && value < minValueSats(hops)) {
    const most = maxHops(value);
    return most === 0
      ? 'This UTXO is too small to pay for a hop.'
      : `This UTXO can pay for ${most} ${hopWord(most)} at most.`;
  }
  if (sizes.some((s) => s < dustSats)) {
    return `Enter a target size of ${formatCoin(dustSats, input.symbol)} or more.`;
  }
  if (value !== null && value < minValueSats(hops, sizes)) {
    return 'Target sizes sum exceeds available balance after fees';
  }
  return null;
}

/**
 * The target sizes spread over the hops at random places. The value at a hop is its target size; 0 lets the
 * engine split that hop at random. Null when the user entered no size.
 */
export function spreadTargetSizes(sizes: number[], hops: number, random: () => number = Math.random): bigint[] | null {
  if (sizes.length === 0) {
    return null;
  }
  const spread = new Array<number>(hops).fill(0);
  const places = Array.from({ length: hops }, (_, i) => i);
  for (let i = places.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [places[i], places[j]] = [places[j], places[i]];
  }
  for (let i = 0; i < sizes.length && i < places.length; i++) {
    spread[places[i]] = sizes[i];
  }
  return spread.map((s) => BigInt(s));
}
