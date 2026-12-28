import { cleanup, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { barGroups, Bars } from '@/components/modern/bars';

afterEach(cleanup);

describe('Bars', () => {
  it('splits items in groups of about the same size', () => {
    expect(barGroups([1, 2, 3, 4, 5], 2)).toEqual([[1, 2], [3, 4, 5]]);
    expect(barGroups([1, 2], 16)).toEqual([[1], [2]]);
    expect(barGroups([], 16)).toEqual([]);
  });

  it('scales the bars to the largest, with the tips and labels', () => {
    render(<Bars height={100} bars={[{ value: 1, tip: 'one' }, { value: 4, tip: 'four' }]} labels={['Old', 'New']} />);
    const bars = within(screen.getByRole('list', { name: 'Bars' })).getAllByRole('listitem');
    expect(bars.map((b) => b.style.height)).toEqual(['25px', '100px']);
    expect(bars[1].title).toBe('four');
    expect(bars[1].className).toContain('bg-accent');
    expect(screen.getByText('New')).toBeTruthy();
  });
});
