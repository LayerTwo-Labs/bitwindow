import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SearchListCard } from '@/components/modern/search-card';

afterEach(cleanup);

function Card({ onSort, rows }: { onSort: () => void; rows: string[] }) {
  const [query, setQuery] = useState('');
  const shown = rows.filter((r) => r.includes(query));
  return (
    <SearchListCard
      title="Addresses"
      query={query}
      onQuery={setQuery}
      placeholder="Search address or label"
      filter={[{ label: 'Sort by Label', onSelect: onSort }]}
      pills={[{ label: 'Change', onClear: () => {} }]}
      empty="No addresses match"
    >
      {shown.map((r) => (
        <span key={r}>{r}</span>
      ))}
    </SearchListCard>
  );
}

describe('SearchListCard', () => {
  it('searches the rows and clears the search when it closes', () => {
    render(<Card onSort={() => {}} rows={['alpha', 'beta']} />);
    expect(within(screen.getByRole('list', { name: 'Addresses' })).getAllByRole('listitem')).toHaveLength(2);
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    fireEvent.change(screen.getByPlaceholderText('Search address or label'), { target: { value: 'zzz' } });
    expect(screen.getByText('No addresses match')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    expect(screen.queryByPlaceholderText('Search address or label')).toBeNull();
    expect(within(screen.getByRole('list', { name: 'Addresses' })).getAllByRole('listitem')).toHaveLength(2);
  });

  it('opens the filter menu and shows the pills', () => {
    const onSort = vi.fn();
    render(<Card onSort={onSort} rows={[]} />);
    expect(screen.getByRole('button', { name: 'Clear Change' })).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Sort by Label' }));
    expect(onSort).toHaveBeenCalled();
  });
});
