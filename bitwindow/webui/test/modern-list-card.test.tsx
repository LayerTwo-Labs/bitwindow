import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SearchListCard } from '@/components/modern/list-card';

afterEach(cleanup);

function Harness({ onPick, onClear }: { onPick: () => void; onClear: () => void }) {
  const [query, setQuery] = useState('');
  const rows = ['Coffee', 'Rent'].filter((r) => r.toLowerCase().includes(query.toLowerCase()));
  return (
    <SearchListCard
      title="Activity"
      query={query}
      onQuery={setQuery}
      searchHint="Search rows"
      filter={[{ label: 'Sent', onSelect: onPick }]}
      pills={[{ label: 'Received', onClear }]}
      empty="No rows match"
    >
      {rows.map((r) => (
        <span key={r}>{r}</span>
      ))}
    </SearchListCard>
  );
}

describe('SearchListCard', () => {
  it('searches, filters and clears a pill', () => {
    const onPick = vi.fn();
    const onClear = vi.fn();
    render(<Harness onPick={onPick} onClear={onClear} />);
    const list = () => screen.getByRole('list', { name: 'Activity' });
    expect(within(list()).getAllByRole('listitem').map((li) => li.textContent)).toEqual(['Coffee', 'Rent']);

    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    fireEvent.change(screen.getByPlaceholderText('Search rows'), { target: { value: 'rent' } });
    expect(within(list()).getAllByRole('listitem').map((li) => li.textContent)).toEqual(['Rent']);
    fireEvent.change(screen.getByPlaceholderText('Search rows'), { target: { value: 'zzz' } });
    expect(screen.getByText('No rows match')).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    expect(screen.queryByPlaceholderText('Search rows')).toBeNull();
    expect(within(list()).getAllByRole('listitem')).toHaveLength(2);

    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Sent' }));
    expect(onPick).toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: /Received/ }));
    expect(onClear).toHaveBeenCalled();
  });

  it('shows skeleton rows while it loads and the error', () => {
    render(
      <SearchListCard title="Activity" query="" onQuery={() => {}} searchHint="" filter={[]} loading="Waiting" error="down" empty="">
        {[]}
      </SearchListCard>,
    );
    expect(screen.getByRole('alert').textContent).toBe('Down');
    expect(screen.queryByRole('list', { name: 'Activity' })).toBeNull();
  });

  it('opens the filter menu from a card with no rows', () => {
    const onSort = vi.fn();
    render(
      <SearchListCard
        title="Addresses"
        query=""
        onQuery={() => {}}
        searchHint="Search address or label"
        filter={[{ label: 'Sort by Label', onSelect: onSort }]}
        pills={[{ label: 'Change', onClear: () => {} }]}
        empty="No addresses match"
      >
        {[]}
      </SearchListCard>,
    );
    expect(screen.getByText('No addresses match')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Clear Change' })).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Sort by Label' }));
    expect(onSort).toHaveBeenCalled();
  });

  it('gives the title the heading level of its place', () => {
    const { rerender } = render(
      <SearchListCard title="Activity" query="" onQuery={() => {}} searchHint="" filter={[]} empty="">
        {[]}
      </SearchListCard>,
    );
    expect(screen.getByRole('heading', { name: 'Activity', level: 2 })).toBeTruthy();
    rerender(
      <SearchListCard title="Activity" level={1} query="" onQuery={() => {}} searchHint="" filter={[]} empty="">
        {[]}
      </SearchListCard>,
    );
    expect(screen.getByRole('heading', { name: 'Activity', level: 1 })).toBeTruthy();
  });
});
