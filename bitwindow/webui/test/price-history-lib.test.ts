import { create } from '@bufbuild/protobuf';
import { durationFromMs, timestampFromMs } from '@bufbuild/protobuf/wkt';
import { describe, expect, it } from 'vitest';
import { GetPriceHistoryResponseSchema, PricePeriod } from '@/gen/web/v1/price_pb';
import {
  candleTimeText,
  changeText,
  mergeCandles,
  nearestIndex,
  ohlcValues,
  parseChartKind,
  periodOfChart,
  pointTimeText,
  priceSeries,
  trendOf,
} from '@/lib/price-history';

const hour = 3_600_000;
const start = new Date(2026, 11, 29, 12, 0).getTime();

function response(candles: [number, number, number, number][], bucketMs = 4 * hour) {
  return create(GetPriceHistoryResponseSchema, {
    symbol: 'ECX',
    bucket: durationFromMs(bucketMs),
    candles: candles.map(([open, high, low, close], i) => ({
      start: timestampFromMs(start + i * bucketMs),
      open,
      high,
      low,
      close,
    })),
    first: candles.length ? { time: timestampFromMs(start - 1000), usd: 15.12 } : undefined,
    last: candles.length ? { time: timestampFromMs(start + bucketMs + hour), usd: candles[candles.length - 1][3] } : undefined,
  });
}

describe('periods', () => {
  it('maps each chip to the proto period', () => {
    expect(periodOfChart).toEqual({
      '1D': PricePeriod.DAY,
      '1W': PricePeriod.WEEK,
      '1M': PricePeriod.MONTH,
      '1Y': PricePeriod.YEAR,
      All: PricePeriod.ALL,
    });
  });
});

describe('priceSeries', () => {
  it('is null with no candle', () => {
    expect(priceSeries(response([]))).toBeNull();
  });

  it('takes the period open from first and ends the last point at the newest sample', () => {
    const s = priceSeries(response([[15.2, 15.4, 15.1, 15.3], [15.3, 15.7, 15.2, 15.62]]));
    expect(s?.open).toBe(15.12);
    expect(s?.bucketMs).toBe(4 * hour);
    expect(s?.candles[1]).toEqual({ start: start + 4 * hour, end: start + 8 * hour, open: 15.3, high: 15.7, low: 15.2, close: 15.62 });
    expect(s?.points).toEqual([
      { at: start + 4 * hour, start, usd: 15.3 },
      { at: start + 5 * hour, start: start + 4 * hour, usd: 15.62 },
    ]);
  });
});

describe('change', () => {
  it('writes a rise with the period suffix', () => {
    expect(changeText(15.62, 15.12, '1M')).toBe('+$0.50 (3.3%) past month');
    expect(changeText(15.62, 15.12, '1D')).toBe('+$0.50 (3.3%) today');
    expect(changeText(15.62, 15.12, '1W')).toBe('+$0.50 (3.3%) past week');
    expect(changeText(15.62, 15.12, '1Y')).toBe('+$0.50 (3.3%) past year');
    expect(changeText(15.62, 15.12, 'All')).toBe('+$0.50 (3.3%) all time');
  });

  it('writes a fall with a minus', () => {
    expect(changeText(15.12, 15.62, '1M')).toBe('-$0.50 (3.2%) past month');
  });

  it('colors no change as a rise', () => {
    expect(trendOf(0)).toBe('up');
    expect(trendOf(0.01)).toBe('up');
    expect(trendOf(-0.01)).toBe('down');
  });
});

describe('hold text', () => {
  const candle = { start, end: start + 4 * hour, open: 15.52, high: 15.62, low: 15.39, close: 15.55 };

  it('lists open, high, low and close', () => {
    expect(ohlcValues(candle)).toEqual([
      ['O', '15.52'],
      ['H', '15.62'],
      ['L', '15.39'],
      ['C', '15.55'],
    ]);
  });

  it('writes the time range of a candle', () => {
    expect(candleTimeText(candle)).toBe('29 Dec 2026, 12:00 – 16:00');
    expect(candleTimeText({ ...candle, end: start + 24 * hour })).toBe('29 Dec 2026');
    expect(candleTimeText({ ...candle, end: start + 7 * 24 * hour })).toBe('29 Dec 2026 – 5 Jan 2027');
    expect(candleTimeText({ ...candle, end: start + 28 * hour })).toBe('29 Dec 2026 – 30 Dec 2026');
  });

  it('writes the time of a point', () => {
    expect(pointTimeText({ at: start + 2 * hour, start, usd: 15 }, 4 * hour)).toBe('29 Dec 2026, 14:00');
    expect(pointTimeText({ at: start + 24 * hour, start, usd: 15 }, 24 * hour)).toBe('29 Dec 2026');
  });

  it('finds the nearest time', () => {
    expect(nearestIndex([0, 10, 20], 14)).toBe(1);
    expect(nearestIndex([0, 10, 20], 16)).toBe(2);
    expect(nearestIndex([0, 10, 20], -5)).toBe(0);
  });
});

describe('parseChartKind', () => {
  it('keeps candles and falls back to the line', () => {
    expect(parseChartKind('candles')).toBe('candles');
    expect(parseChartKind('line')).toBe('line');
    expect(parseChartKind(null)).toBe('line');
    expect(parseChartKind('bars')).toBe('line');
  });
});

describe('mergeCandles', () => {
  const candle = (i: number, open: number, high: number, low: number, close: number) => ({
    start: start + i * hour,
    end: start + (i + 1) * hour,
    open,
    high,
    low,
    close,
  });
  const candles = [
    candle(0, 10, 12, 9, 11),
    candle(1, 11, 15, 10, 14),
    candle(2, 14, 14.5, 8, 9),
    candle(3, 9, 10, 7, 9.5),
    candle(4, 9.5, 11, 9, 10.5),
  ];

  it('keeps the candles when they fit', () => {
    expect(mergeCandles(candles, 5)).toEqual(candles);
    expect(mergeCandles(candles, 10)).toEqual(candles);
  });

  it('merges runs into exact candles', () => {
    expect(mergeCandles(candles, 2)).toEqual([
      { start, end: start + 3 * hour, open: 10, high: 15, low: 8, close: 9 },
      { start: start + 3 * hour, end: start + 5 * hour, open: 9, high: 11, low: 7, close: 10.5 },
    ]);
    expect(mergeCandles(candles, 1)).toEqual([{ start, end: start + 5 * hour, open: 10, high: 15, low: 7, close: 10.5 }]);
  });

  it('returns no more candles than the limit', () => {
    const many = Array.from({ length: 365 }, (_, i) => candle(i, 1, 2, 0.5, 1.5));
    for (const limit of [1, 7, 30, 35, 36, 100, 364]) {
      const merged = mergeCandles(many, limit);
      expect(merged.length).toBeLessThanOrEqual(limit);
      expect(merged[0].start).toBe(many[0].start);
      expect(merged[merged.length - 1].end).toBe(many[364].end);
    }
  });

  it('returns an empty list for no candle', () => {
    expect(mergeCandles([], 30)).toEqual([]);
  });
});
