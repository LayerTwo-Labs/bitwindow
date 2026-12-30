import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { PricePillView } from '@/components/modern-shell';
import { type LinePoint, lastHourPoints, type PriceSeries } from '@/lib/price-history';

vi.mock('next/navigation', () => ({ useRouter: () => ({ push: vi.fn() }), usePathname: () => '/' }));

afterEach(cleanup);

const minute = 60_000;
const start = new Date(2026, 11, 30, 12, 0).getTime();

function points(...usd: number[]): LinePoint[] {
  return usd.map((v, i) => ({ at: start + i * 15 * minute, start: start + (i - 1) * 15 * minute, usd: v }));
}

const stroke = () => screen.getByTestId('price-spark').querySelector('path')?.getAttribute('stroke');

describe('PricePillView', () => {
  it('draws a rise in the success color', () => {
    render(<PricePillView text="ECX $15.62" points={points(15.5, 15.4, 15.62)} />);
    expect(stroke()).toBe('var(--color-positive)');
  });

  it('draws no change in the success color', () => {
    render(<PricePillView text="ECX $15.62" points={points(15.62, 15.7, 15.62)} />);
    expect(stroke()).toBe('var(--color-positive)');
  });

  it('draws a fall in the error color', () => {
    render(<PricePillView text="ECX $15.62" points={points(15.7, 15.8, 15.62)} />);
    expect(stroke()).toBe('var(--color-negative)');
  });

  it('draws no line under 2 points', () => {
    render(<PricePillView text="ECX $15.62" points={points(15.62)} />);
    expect(screen.queryByTestId('price-spark')).toBeNull();
    expect(screen.getByText('ECX $15.62')).toBeTruthy();
  });

  it('opens the price chart on a tap', () => {
    const open = vi.fn();
    render(<PricePillView text="ECX $15.62" points={points(15.5, 15.62)} onClick={open} />);
    fireEvent.click(screen.getByRole('button', { name: 'ECX $15.62' }));
    expect(open).toHaveBeenCalledOnce();
  });
});

describe('lastHourPoints', () => {
  it('keeps the points of the hour up to the last point', () => {
    const all = points(1, 2, 3, 4, 5, 6);
    const series: PriceSeries = { bucketMs: 15 * minute, candles: [], points: all, open: 1 };
    expect(lastHourPoints(series).map((p) => p.usd)).toEqual([2, 3, 4, 5, 6]);
  });

  it('is empty with no history', () => {
    expect(lastHourPoints(null)).toEqual([]);
  });
});
