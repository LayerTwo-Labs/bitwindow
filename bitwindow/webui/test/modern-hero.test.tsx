import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { Hero } from '@/components/modern/hero';

afterEach(cleanup);

describe('Hero', () => {
  it('shows the balance, the other unit with the price, and the notes', () => {
    render(
      <Hero
        balance="1.5000,0000 BTC"
        other="150 000 000 sats"
        price="BTC $90 000"
        notes={['0.1 BTC unconfirmed', '2 deposits']}
        actions={<button type="button">Send</button>}
      />,
    );
    expect(screen.getByText('1.5000,0000 BTC')).toBeTruthy();
    expect(screen.getByText('150 000 000 sats')).toBeTruthy();
    expect(screen.getByText('BTC $90 000')).toBeTruthy();
    expect(screen.getByText('·')).toBeTruthy();
    expect(screen.getByText('0.1 BTC unconfirmed  ·  2 deposits', { normalizer: (t) => t })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Send' })).toBeTruthy();
  });

  it('shows a skeleton while it loads, and the placeholder with the error after', () => {
    const { rerender } = render(<Hero balance={null} loading other="x" actions={null} />);
    expect(screen.getByRole('status', { name: 'Syncing wallet..' })).toBeTruthy();
    expect(screen.queryByText('x')).toBeNull();

    rerender(<Hero balance={null} error="node is down" price="BTC $1" actions={null} />);
    expect(screen.queryByRole('status')).toBeNull();
    expect(screen.getByText('-').closest('[title]')?.getAttribute('title')).toBe('Could not read the balance: node is down');
    expect(screen.getByText('BTC $1')).toBeTruthy();
  });
});
