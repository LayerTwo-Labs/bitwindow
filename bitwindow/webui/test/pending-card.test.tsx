import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { PendingCard } from '@/components/activity-card';
import type { ActivityEntry } from '@/lib/wallet-activity';

vi.mock('@/lib/unit', () => ({
  useMoney: () => ({ coin: (s: bigint) => `${s}`, bare: (s: bigint) => `${s}`, ticker: { symbol: 'BTC', subunit: 'sats' } }),
}));
vi.mock('@/components/modern/unit', () => ({ CoinAmount: ({ sats }: { sats: bigint }) => <span>{`${sats}`}</span> }));

afterEach(cleanup);

function entry(id: string, title: string, pending: boolean): ActivityEntry {
  return {
    id,
    type: 'deposit',
    title,
    state: pending ? 'Unconfirmed' : null,
    sats: -6_000_000n,
    time: new Date(2026, 11, 29),
    pending,
    muted: false,
    crossChain: true,
    slot: null,
    timestamp: false,
    tx: null,
    move: null,
    bitnames: null,
  };
}

describe('PendingCard', () => {
  it('shows only the pending rows, and opens a row', () => {
    const onOpen = vi.fn();
    render(
      <PendingCard
        entries={[entry('a', 'Deposited to Truthcoin', true), entry('b', 'Received', false)]}
        onOpen={onOpen}
      />,
    );
    const card = screen.getByRole('region', { name: 'Pending' });
    expect(within(card).getByText('Deposited to Truthcoin')).toBeTruthy();
    expect(within(card).queryByText('Received')).toBeNull();
    fireEvent.click(within(card).getByText('Deposited to Truthcoin'));
    expect(onOpen).toHaveBeenCalledWith(expect.objectContaining({ id: 'a' }));
  });

  it('shows nothing when no row is pending', () => {
    render(<PendingCard entries={[entry('b', 'Received', false)]} onOpen={vi.fn()} />);
    expect(screen.queryByRole('region', { name: 'Pending' })).toBeNull();
  });
});
