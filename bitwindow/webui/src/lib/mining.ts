import { timestampDate } from '@bufbuild/protobuf/wkt';
import { type MiningPoolShare, MiningPoolWindow } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  type CatalogPool,
  type HashratePoint,
  HashrateRange,
  type Target,
  TargetKind,
  WorkMode,
} from '@/gen/stratum/v1/stratum_pb';

export const soloKey = 'solo';
export const customKey = 'custom';
const poolKeyPrefix = 'pool:';
const registryKeyPrefix = 'registry:';

export const soloDescription = 'Your node builds each block. A block that you find pays the full reward to you.';
export const poolDescription = 'The pool splits each block among its miners. You get smaller payouts more often.';
export const customDescription = 'Send the work to a Stratum pool that you type in.';

export const hashrateRanges: [HashrateRange, string][] = [
  [HashrateRange.HOUR, '1 h'],
  [HashrateRange.DAY, '24 h'],
  [HashrateRange.WEEK, '7 d'],
];

export const poolWindows = [
  MiningPoolWindow.MINING_POOL_WINDOW_24H,
  MiningPoolWindow.MINING_POOL_WINDOW_3D,
  MiningPoolWindow.MINING_POOL_WINDOW_1W,
];

export const workModes: [WorkMode, string][] = [
  [WorkMode.LOW, 'Low'],
  [WorkMode.MID, 'Mid'],
  [WorkMode.HIGH, 'High'],
];

/** The Mining tab of a network slot: Stratum on eCash, block generation on regtest, the signing server on signet, none elsewhere. */
export type MiningKind = 'stratum' | 'regtest' | 'signet' | null;

export function miningKind(slot: string): MiningKind {
  switch (slot) {
    case 'ecash':
      return 'stratum';
    case 'regtest':
      return 'regtest';
    case 'signet':
      return 'signet';
    default:
      return null;
  }
}

/** The picker key of a target that the server holds. */
export function targetKey(target: Target | undefined): string {
  switch (target?.kind) {
    case TargetKind.POOL:
      return `${poolKeyPrefix}${target.poolId}`;
    case TargetKind.CUSTOM:
      return customKey;
    default:
      return soloKey;
  }
}

/** The catalog pool id of a picker key, or null for solo, custom and registry keys. */
export function poolIdOfKey(key: string): string | null {
  return key.startsWith(poolKeyPrefix) ? key.slice(poolKeyPrefix.length) : null;
}

/** The stratum URL of a registry key, or null for other keys. */
export function registryUrlOfKey(key: string): string | null {
  return key.startsWith(registryKeyPrefix) ? key.slice(registryKeyPrefix.length) : null;
}

export function targetDescription(key: string): string {
  if (key === soloKey) {
    return soloDescription;
  }
  return key === customKey ? customDescription : poolDescription;
}

/** Two stratum URLs name the same pool when they differ only in case, spaces or a trailing slash. */
export function samePoolUrl(a: string, b: string): boolean {
  const normal = (url: string) => url.trim().toLowerCase().replace(/\/+$/, '');
  return normal(a) !== '' && normal(a) === normal(b);
}

export function poolWindowLabel(window: MiningPoolWindow): string {
  switch (window) {
    case MiningPoolWindow.MINING_POOL_WINDOW_3D:
      return '3 d';
    case MiningPoolWindow.MINING_POOL_WINDOW_1W:
      return '7 d';
    default:
      return '24 h';
  }
}

/** "12.3%". */
export function formatShare(share: number): string {
  return `${(share * 100).toFixed(1)}%`;
}

/** "2%" or "1.5%". */
export function formatPoolFee(feeBps: number): string {
  return `${(feeBps / 100).toFixed(feeBps % 100 === 0 ? 0 : 1)}%`;
}

export function blocksText(count: number): string {
  return `${count} ${count === 1 ? 'block' : 'blocks'}`;
}

/** The registered pool that serves a stratum URL, or null. */
export function shareFor(shares: MiningPoolShare[], stratumUrl: string): MiningPoolShare | null {
  if (stratumUrl.trim() === '') {
    return null;
  }
  return shares.find((share) => samePoolUrl(share.pool?.stratumUrl ?? '', stratumUrl)) ?? null;
}

export type TargetItem = {
  value: string;
  label: string;
  subtitle: string;
  section: string;
  search: string;
  trailing: string[];
};

/** The rows of the "Mine to" picker: solo, the pools with the most blocks first, then a custom pool. */
export function targetItems(catalog: CatalogPool[], shares: MiningPoolShare[], window: MiningPoolWindow): TargetItem[] {
  const shareLabel = (share: MiningPoolShare) =>
    `${(share.share * 100).toFixed(0)}% of blocks · ${poolWindowLabel(window)}`;
  const pools: { item: TargetItem; blocks: number }[] = [];
  for (const pool of catalog) {
    const share = shareFor(shares, pool.url);
    const reach = share ? shareLabel(share) : pool.hashrate !== undefined ? formatHashrate(pool.hashrate) : '—';
    pools.push({
      blocks: share?.blockCount ?? -1,
      item: {
        value: `${poolKeyPrefix}${pool.id}`,
        label: pool.name,
        subtitle: poolDescription,
        section: 'Pools',
        search: `${pool.name} ${pool.url}`,
        trailing: [reach, ...(pool.fee ? [`${pool.fee} fee`] : [])],
      },
    });
  }
  for (const share of shares) {
    const url = share.pool?.stratumUrl ?? '';
    if (url === '' || catalog.some((pool) => samePoolUrl(pool.url, url))) {
      continue;
    }
    pools.push({
      blocks: share.blockCount,
      item: {
        value: `${registryKeyPrefix}${url}`,
        label: share.pool?.name ?? '',
        subtitle: poolDescription,
        section: 'Pools',
        search: `${share.pool?.name ?? ''} ${url}`,
        trailing: [shareLabel(share), `${formatPoolFee(share.pool?.feeBps ?? 0)} fee`],
      },
    });
  }
  pools.sort((a, b) => b.blocks - a.blocks);
  return [
    {
      value: soloKey,
      label: 'Solo, your node',
      subtitle: soloDescription,
      section: 'Your node',
      search: 'Solo, your node',
      trailing: ['No fee'],
    },
    ...pools.map((p) => p.item),
    {
      value: customKey,
      label: 'Custom pool',
      subtitle: customDescription,
      section: 'Other',
      search: 'Custom pool',
      trailing: [],
    },
  ];
}

/** The picker rows whose name or URL holds the query. */
export function filterTargetItems(items: TargetItem[], query: string): TargetItem[] {
  const q = query.trim().toLowerCase();
  return q === '' ? items : items.filter((item) => item.search.toLowerCase().includes(q));
}

const hashrateUnits = ['H/s', 'KH/s', 'MH/s', 'GH/s', 'TH/s', 'PH/s', 'EH/s'];

/** A hashrate with a unit, such as "6.02 TH/s". */
export function formatHashrate(hashesPerSecond: number): string {
  let rate = hashesPerSecond;
  let unit = 0;
  while (rate >= 999.5 && unit < hashrateUnits.length - 1) {
    rate /= 1000;
    unit++;
  }
  return `${unit === 0 ? rate.toFixed(0) : rate.toPrecision(3)} ${hashrateUnits[unit]}`;
}

const difficultySuffixes = ['', 'K', 'M', 'G', 'T', 'P', 'E'];

/** A difficulty or share with a K/M/G/T suffix, such as "1.23M". */
export function formatDifficulty(difficulty: number): string {
  if (difficulty <= 0) {
    return '0';
  }
  if (difficulty < 1) {
    return difficulty.toPrecision(3);
  }
  let value = difficulty;
  let suffix = 0;
  while (value >= 1000 && suffix < difficultySuffixes.length - 1) {
    value /= 1000;
    suffix++;
  }
  return suffix === 0 ? value.toFixed(0) : `${value.toFixed(2)}${difficultySuffixes[suffix]}`;
}

const durationUnits: [string, number][] = [
  ['y', 365 * 86400],
  ['w', 7 * 86400],
  ['d', 86400],
  ['h', 3600],
  ['m', 60],
  ['s', 1],
];

/** A duration in its two largest units, such as "45s", "14m14s", "3h05m" or "5w". */
export function compactDuration(totalSeconds: number): string {
  const seconds = Math.floor(totalSeconds);
  if (seconds <= 0) {
    return '0s';
  }
  let i = durationUnits.findIndex(([, size]) => seconds >= size);
  const [name, size] = durationUnits[i];
  const head = `${Math.floor(seconds / size)}${name}`;
  if (++i === durationUnits.length) {
    return head;
  }
  const [subName, subSize] = durationUnits[i];
  const sub = Math.floor((seconds % size) / subSize);
  if (sub === 0) {
    return head;
  }
  const width = `${Math.floor(size / subSize) - 1}`.length;
  return `${head}${`${sub}`.padStart(width, '0')}${subName}`;
}

/** A past time relative to now, such as "14m14s ago". */
export function formatAgo(time: Date, now: Date): string {
  return `${compactDuration((now.getTime() - time.getTime()) / 1000)} ago`;
}

const longestSeconds = 365 * 100000 * 86400;

/** The seconds the hashrate needs on average to find a block, or null at zero hashrate. */
export function expectedSecondsToBlock(networkDifficulty: number, hashesPerSecond: number): number | null {
  if (hashesPerSecond <= 0 || networkDifficulty <= 0) {
    return null;
  }
  const seconds = (networkDifficulty * 2 ** 32) / hashesPerSecond;
  return seconds >= longestSeconds ? longestSeconds : Math.round(seconds);
}

/** The status of a found block: immature until it has 100 confirmations. */
export function blockStatus(confirmations: number): string {
  if (confirmations < 0) {
    return 'Orphaned';
  }
  if (confirmations >= 100) {
    return 'Mature';
  }
  return `Immature · ${confirmations} of 100`;
}

/** Five times under the plot, oldest first. */
export function chartLabels(points: { time: Date }[], range: HashrateRange): string[] {
  if (points.length === 0) {
    return [];
  }
  const two = (n: number) => `${n}`.padStart(2, '0');
  const label = (at: Date) =>
    range === HashrateRange.WEEK
      ? `${two(at.getDate())}.${two(at.getMonth() + 1)}`
      : `${two(at.getHours())}:${two(at.getMinutes())}`;
  const n = points.length;
  return [0, Math.floor(n / 4), Math.floor(n / 2), Math.floor((n * 3) / 4), n - 1].map((i) => label(points[i].time));
}

/** The points of a hashrate chart as dates and values. */
export function chartPoints(points: HashratePoint[]): { time: Date; value: number }[] {
  return points.map((p) => ({ time: p.time ? timestampDate(p.time) : new Date(0), value: p.hashrate }));
}

/** The SVG path of a line and of the area under it, in a box of width by height. */
export function areaPaths(values: number[], width: number, height: number): { line: string; area: string } | null {
  if (values.length < 2) {
    return null;
  }
  const most = values.reduce((top, v) => (v > top ? v : top), 0);
  const top = most <= 0 ? 1 : most;
  const step = width / (values.length - 1);
  const coords = values.map((v, i) => `${(step * i).toFixed(2)},${(height * (1 - v / top)).toFixed(2)}`);
  const line = `M${coords.join('L')}`;
  return { line, area: `${line}L${width},${height}L0,${height}Z` };
}

export function workModeLabel(mode: WorkMode): string {
  return workModes.find(([m]) => m === mode)?.[1] ?? '—';
}

export type MiningSettingsInput = { port: string; threads: string; minDifficulty: string };

/** The parsed settings of the form, or the error of the first bad field. */
export function parseMiningSettings(
  input: MiningSettingsInput,
): { port: number; threads: number; minDifficulty: number } | { error: string } {
  const port = parseWhole(input.port);
  if (port === null || port < 1 || port > 65535) {
    return { error: 'The port must be a number from 1 to 65535' };
  }
  const threads = parseWhole(input.threads);
  if (threads === null || threads < 1) {
    return { error: 'The thread count must be 1 or more' };
  }
  const difficultyText = input.minDifficulty.trim();
  const minDifficulty = difficultyText === '' ? 0 : parseWhole(difficultyText);
  if (minDifficulty === null || minDifficulty < 0) {
    return { error: 'The minimum difficulty must be a number of 0 or more' };
  }
  return { port, threads, minDifficulty };
}

function parseWhole(text: string): number | null {
  const t = text.trim();
  return /^-?\d+$/.test(t) ? Number(t) : null;
}

/** The interval of the auto-mine field, or null while the text is no number. At least one second. */
export function parseInterval(text: string): number | null {
  return /^\d+$/.test(text.trim()) ? Math.max(1, Number(text.trim())) : null;
}

export function poolsSubtitle(blockCount: number, registrySource: string): string {
  const source = registrySource === '' ? '' : ` Pool list from ${registrySource}.`;
  if (blockCount === 0) {
    return `No blocks recorded in this window yet.${source}`;
  }
  return `Who mined the last ${blocksText(blockCount)}, read from each coinbase.${source}`;
}

/** The largest hash a difficulty of one allows. */
export const maxTarget = 0xffffn << 208n;

const scale = 4294967296n;

/** The largest hash that meets a difficulty. */
export function targetOf(difficulty: number): bigint {
  const scaled = BigInt(Math.round(difficulty * Number(scale)));
  if (scaled <= 0n) {
    return maxTarget;
  }
  return (maxTarget * scale) / scaled;
}

/** A target as a 64-digit hash. */
export function hashOf(target: bigint): string {
  return target.toString(16).padStart(64, '0');
}

/** The count of zeros a hash of this difficulty starts with. */
export function leadingZeros(difficulty: number): number {
  const hash = hashOf(targetOf(difficulty));
  let zeros = 0;
  while (zeros < hash.length && hash[zeros] === '0') {
    zeros++;
  }
  return zeros;
}

const magnitudes: [number, string][] = [
  [1e15, 'quadrillion'],
  [1e12, 'trillion'],
  [1e9, 'billion'],
  [1e6, 'million'],
  [1e3, 'thousand'],
];

/** A rate in plain words, such as "7.33 trillion". */
export function spellCount(value: number): string {
  for (const [size, word] of magnitudes) {
    if (value >= size) {
      return `${(value / size).toPrecision(3)} ${word}`;
    }
  }
  return value.toFixed(0);
}

/** A long value with its middle cut, such as a hash. */
export function truncateMiddle(value: string, keep = 8): string {
  return value.length <= keep * 2 + 1 ? value : `${value.slice(0, keep)}…${value.slice(-keep)}`;
}

export const blocksFoundInfo =
  'Blocks your miners found since the server started. The reward goes to your payout address.';
export const expectedTimeInfo = 'How long a block takes on average, at this hashrate. Luck decides the real time.';
export const recentSharesInfo =
  'Each row is one piece of proof that your miner works. The pool counts these, and it pays you for them.';
export const poolAddressInfo = "Type this into your miner's pool settings.";

/** How fast the miners guess, and how long a block takes at that speed. */
export function hashrateInfo(hashrate: number, networkHashrate: number, networkDifficulty: number): string {
  const opening = 'How many guesses per second your miners make.';
  if (hashrate <= 0) {
    return `${opening} No miner is connected.`;
  }
  const spelled = `${formatHashrate(hashrate)} is ${spellCount(hashrate)} guesses each second.`;
  const expected = expectedSecondsToBlock(networkDifficulty, hashrate);
  if (networkHashrate <= 0 || expected === null) {
    return `${opening} ${spelled}`;
  }
  return `${opening} ${spelled} The whole network makes ${networkHashrateText(networkHashrate)}, so your miner is expected to find a block every ${compactDuration(expected)}.`;
}

/** How close the best share came to a block, in zeros. */
export function bestShareInfo(bestShare: number, won: boolean, networkDifficulty: number): string {
  const needed = leadingZeros(networkDifficulty);
  const reached = bestShare <= 0 ? 0 : leadingZeros(bestShare);
  if (won) {
    return `The closest your miner came to a block. Your best guess reached ${reached} zeros, and it won a block.`;
  }
  const opening = `The closest your miner came to a block. To win, your miner must produce a hash that starts with at least ${needed} zeros`;
  if (reached >= needed) {
    const target = truncateMiddle(hashOf(targetOf(networkDifficulty)));
    return `${opening}, and is a smaller number than ${target}. Your best guess reached ${reached} zeros, but the digits after them were too big.`;
  }
  return `${opening}. Your best guess started with ${reached}.`;
}

/** The hashrate of a network, in ZH/s from 1000 EH/s. */
export function networkHashrateText(hashesPerSecond: number): string {
  return hashesPerSecond < 999.5e18 ? formatHashrate(hashesPerSecond) : `${(hashesPerSecond / 1e21).toPrecision(3)} ZH/s`;
}
