import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { PriceView, useChartKind } from '@/components/price-page';
import { type ChartPeriod, chartKindKey, type PriceSeries } from '@/lib/price-history';

const hour = 3_600_000;
const start = new Date(2026, 11, 29, 12, 0).getTime();

const series: PriceSeries = {
  bucketMs: 4 * hour,
  open: 15.12,
  candles: [
    { start, end: start + 4 * hour, open: 15.2, high: 15.4, low: 15.1, close: 15.3 },
    { start: start + 4 * hour, end: start + 8 * hour, open: 15.52, high: 15.62, low: 15.39, close: 15.55 },
  ],
  points: [
    { at: start + 4 * hour, start, usd: 15.3 },
    { at: start + 8 * hour, start: start + 4 * hour, usd: 15.55 },
  ],
};

function Harness({ initial, price = 15.62 }: { initial: PriceSeries | null | undefined; price?: number | null }) {
  const [period, setPeriod] = useState<ChartPeriod>('1M');
  const [kind, setKind] = useChartKind();
  return (
    <PriceView
      price={price}
      series={initial}
      error={null}
      period={period}
      onPeriod={setPeriod}
      kind={kind}
      onKind={setKind}
    />
  );
}

beforeEach(() => {
  window.localStorage.clear();
  vi.spyOn(HTMLElement.prototype, 'offsetWidth', 'get').mockReturnValue(300);
  vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockReturnValue(new DOMRect(0, 0, 300, 220));
});

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

const chart = () => screen.getByRole('img').parentElement as HTMLElement;

describe('PriceView', () => {
  it('shows the price, the change and a line in the success color', () => {
    render(<Harness initial={series} />);
    expect(screen.getByText('$15.62')).toBeTruthy();
    const change = screen.getByText('+$0.50 (3.3%) past month');
    expect(change.className).toContain('text-positive');
    expect(screen.getByRole('img', { name: 'Line chart' }).querySelector('path')?.getAttribute('stroke')).toBe(
      'var(--color-positive)',
    );
    expect(screen.getByRole('button', { name: '1M' }).getAttribute('aria-pressed')).toBe('true');
  });

  it('uses the error color for a fall', () => {
    render(<Harness initial={series} price={15.0} />);
    expect(screen.getByText('-$0.12 (0.8%) past month').className).toContain('text-negative');
    expect(screen.getByRole('img').querySelector('path')?.getAttribute('stroke')).toBe('var(--color-negative)');
  });

  it('shows the empty state with the controls', () => {
    render(<Harness initial={null} />);
    expect(screen.getByText('$15.62')).toBeTruthy();
    expect(screen.getByText('No price history yet.')).toBeTruthy();
    expect(screen.queryByRole('img')).toBeNull();
    expect(screen.getByRole('button', { name: 'All' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Line chart' })).toBeTruthy();
  });

  it('shows the held point in place of the price and the change', () => {
    render(<Harness initial={series} />);
    fireEvent.pointerMove(chart(), { clientX: 0 });
    expect(screen.getByText('$15.30')).toBeTruthy();
    expect(screen.getByText('29 Dec 2026, 16:00')).toBeTruthy();
    expect(screen.queryByText('+$0.50 (3.3%) past month')).toBeNull();
    fireEvent.pointerLeave(chart());
    expect(screen.getByText('+$0.50 (3.3%) past month')).toBeTruthy();
  });

  it('switches to candles, keeps the pick and shows the held candle', () => {
    render(<Harness initial={series} />);
    fireEvent.click(screen.getByRole('button', { name: 'Candlestick chart' }));
    expect(window.localStorage.getItem(chartKindKey)).toBe('candles');
    expect(screen.getByRole('img', { name: 'Candlestick chart' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Candlestick chart' }).getAttribute('aria-pressed')).toBe('true');
    const fills = [...screen.getByRole('img').querySelectorAll('g')].map((g) => g.getAttribute('fill'));
    expect(fills).toEqual(['var(--color-positive)', 'var(--color-positive)']);
    fireEvent.pointerMove(chart(), { clientX: 299 });
    expect(screen.getByText('15.52')).toBeTruthy();
    expect(screen.getByText('15.39')).toBeTruthy();
    expect(screen.getByText('$15.55')).toBeTruthy();
    expect(screen.getByText('29 Dec 2026, 16:00 – 20:00')).toBeTruthy();
    cleanup();
    render(<Harness initial={series} />);
    expect(screen.getByRole('img', { name: 'Candlestick chart' })).toBeTruthy();
  });

  it('marks the picked period', () => {
    render(<Harness initial={series} />);
    act(() => fireEvent.click(screen.getByRole('button', { name: '1Y' })));
    expect(screen.getByRole('button', { name: '1Y' }).getAttribute('aria-pressed')).toBe('true');
    expect(screen.getByRole('button', { name: '1M' }).getAttribute('aria-pressed')).toBe('false');
    expect(screen.getByText('+$0.50 (3.3%) past year')).toBeTruthy();
  });
});
