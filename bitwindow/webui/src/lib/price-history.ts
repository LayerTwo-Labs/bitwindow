import { timestampMs } from '@bufbuild/protobuf/wkt';
import { type GetPriceHistoryResponse, PricePeriod } from '@/gen/web/v1/price_pb';
import { formatClock, formatDate, formatDateTime } from '@/lib/format';
import { formatUsd, usdDigits } from '@/lib/price';

export type ChartPeriod = '1D' | '1W' | '1M' | '1Y' | 'All';

export const chartPeriods: readonly ChartPeriod[] = ['1D', '1W', '1M', '1Y', 'All'];

export const defaultPeriod: ChartPeriod = '1M';

export const periodOfChart: Record<ChartPeriod, PricePeriod> = {
  '1D': PricePeriod.DAY,
  '1W': PricePeriod.WEEK,
  '1M': PricePeriod.MONTH,
  '1Y': PricePeriod.YEAR,
  All: PricePeriod.ALL,
};

const periodSuffix: Record<ChartPeriod, string> = {
  '1D': 'today',
  '1W': 'past week',
  '1M': 'past month',
  '1Y': 'past year',
  All: 'all time',
};

export type ChartKind = 'line' | 'candles';

export const chartKindKey = 'bitwindow.priceChart';

export function parseChartKind(text: string | null): ChartKind {
  return text === 'candles' ? 'candles' : 'line';
}

/** The USD prices of one bucket. Times are in ms. */
export interface Candle {
  start: number;
  end: number;
  open: number;
  high: number;
  low: number;
  close: number;
}

/** One point of the line: the close of a bucket at the time of its last sample. */
export interface LinePoint {
  at: number;
  /** The start of the bucket. */
  start: number;
  usd: number;
}

export type Trend = 'up' | 'down';

export interface PriceSeries {
  bucketMs: number;
  candles: Candle[];
  points: LinePoint[];
  /** The price at the start of the period. */
  open: number;
}

const dayMs = 86_400_000;

/** The candles and the line of a response. Null when the server has no candle for the period. */
export function priceSeries(res: GetPriceHistoryResponse): PriceSeries | null {
  if (res.candles.length === 0) {
    return null;
  }
  const bucket = res.bucket;
  const bucketMs = bucket ? Number(bucket.seconds) * 1000 + Math.floor(bucket.nanos / 1e6) : 0;
  const lastAt = res.last?.time ? timestampMs(res.last.time) : Number.POSITIVE_INFINITY;
  const candles = res.candles.map((c) => {
    const start = c.start ? timestampMs(c.start) : 0;
    return { start, end: start + bucketMs, open: c.open, high: c.high, low: c.low, close: c.close };
  });
  const points = candles.map((c) => ({ at: Math.min(c.end, lastAt), start: c.start, usd: c.close }));
  return { bucketMs, candles, points, open: res.first?.usd ?? candles[0].open };
}

const hourMs = 3_600_000;

/** The points of the line in the hour up to the last point. */
export function lastHourPoints(series: PriceSeries | null): LinePoint[] {
  if (!series || series.points.length === 0) {
    return [];
  }
  const from = series.points[series.points.length - 1].at - hourMs;
  return series.points.filter((p) => p.at >= from);
}

/** An SVG path of the prices of points in a width by height box, with pad px free at the top and the bottom. */
export function sparkPath(points: readonly LinePoint[], width: number, height: number, pad: number): string {
  const prices = points.map((p) => p.usd);
  const low = Math.min(...prices);
  const span = Math.max(...prices) - low;
  const first = points[0].at;
  const time = points[points.length - 1].at - first;
  const x = (at: number) => (time > 0 ? ((at - first) / time) * width : width / 2);
  const y = (usd: number) => (span > 0 ? pad + (height - 2 * pad) * (1 - (usd - low) / span) : height / 2);
  return points.map((p, i) => `${i ? 'L' : 'M'}${x(p.at).toFixed(1)} ${y(p.usd).toFixed(1)}`).join(' ');
}

/** "up" from no change, else "down". */
export function trendOf(change: number): Trend {
  return change >= 0 ? 'up' : 'down';
}

/** "+$0.50 (3.3%) past month". */
export function changeText(price: number, open: number, period: ChartPeriod): string {
  const change = price - open;
  const percent = open > 0 ? Math.abs(change / open) * 100 : 0;
  return `${change >= 0 ? '+' : '-'}${formatUsd(Math.abs(change))} (${percent.toFixed(1)}%) ${periodSuffix[period]}`;
}

/** The time of a point of the line: the date and the clock under one day per bucket, else the date. */
export function pointTimeText(point: LinePoint, bucketMs: number): string {
  return bucketMs < dayMs ? formatDateTime(new Date(point.at)) : formatDate(new Date(point.start));
}

/** "29 Dec 2026, 12:00 – 16:00" under one day per bucket, "29 Dec 2026" for a day, else the first and the last day. */
export function candleTimeText(candle: Candle): string {
  const start = new Date(candle.start);
  const span = candle.end - candle.start;
  if (span < dayMs) {
    return `${formatDate(start)}, ${formatClock(start)} – ${formatClock(new Date(candle.end))}`;
  }
  if (span === dayMs) {
    return formatDate(start);
  }
  return `${formatDate(start)} – ${formatDate(new Date(candle.end - 1))}`;
}

export type OhlcLabel = 'O' | 'H' | 'L' | 'C';

/** The open, high, low and close of a candle, such as ["O", "15.52"]. */
export function ohlcValues(candle: Candle): [OhlcLabel, string][] {
  return [
    ['O', usdDigits(candle.open)],
    ['H', usdDigits(candle.high)],
    ['L', usdDigits(candle.low)],
    ['C', usdDigits(candle.close)],
  ];
}

/** The width of one candle and its gap in px, and the share of it that the body takes: bodies of 6 px or more. */
export const candleStepPx = 10;
export const candleBodyShare = 0.6;

/** Merges runs of neighbour candles into at most limit exact candles, oldest first. */
export function mergeCandles(candles: readonly Candle[], limit: number): Candle[] {
  const size = Math.ceil(candles.length / Math.max(1, limit));
  if (size <= 1) {
    return [...candles];
  }
  const merged: Candle[] = [];
  for (let i = 0; i < candles.length; i += size) {
    const run = candles.slice(i, i + size);
    const last = run[run.length - 1];
    merged.push({
      start: run[0].start,
      end: last.end,
      open: run[0].open,
      high: Math.max(...run.map((c) => c.high)),
      low: Math.min(...run.map((c) => c.low)),
      close: last.close,
    });
  }
  return merged;
}

/** The index of the item with the time nearest to at. Items are oldest first. */
export function nearestIndex(times: readonly number[], at: number): number {
  let best = 0;
  for (let i = 1; i < times.length; i++) {
    if (Math.abs(times[i] - at) < Math.abs(times[best] - at)) {
      best = i;
    }
  }
  return best;
}
