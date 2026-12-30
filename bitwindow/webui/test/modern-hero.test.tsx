import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { Hero } from '@/components/modern/hero';

afterEach(cleanup);

const isBig = (text: string) => screen.getByText(text).className.includes('font-medium');

describe('Hero', () => {
  it('shows the balance, its USD value and the notes', () => {
    render(
      <Hero
        balance="1.5000,0000 BTC"
        usd="$135 000"
        notes={['0.1 BTC unconfirmed', '2 deposits']}
        actions={<button type="button">Send</button>}
      />,
    );
    expect(isBig('1.5000,0000 BTC')).toBe(true);
    expect(isBig('$135 000')).toBe(false);
    expect(screen.getByText('0.1 BTC unconfirmed  ·  2 deposits', { normalizer: (t) => t })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Send' })).toBeTruthy();
  });

  it('flips the balance and the USD value on a tap, and back on the next tap', () => {
    render(<Hero balance="1.5000,0000 ECX" usd="$23.43" actions={null} />);
    const flip = screen.getByRole('button', { pressed: false });
    fireEvent.click(flip);
    expect(isBig('$23.43')).toBe(true);
    expect(isBig('1.5000,0000 ECX')).toBe(false);
    expect(flip.getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(flip);
    expect(isBig('1.5000,0000 ECX')).toBe(true);
    expect(isBig('$23.43')).toBe(false);
  });

  it('shows only the balance, with no flip, while no price is known', () => {
    render(<Hero balance="150 000 000 szats" usd={null} actions={null} />);
    expect(isBig('150 000 000 szats')).toBe(true);
    expect(screen.queryByRole('button')).toBeNull();
  });

  it('shows a skeleton while it loads, and the placeholder with the error after', () => {
    const { rerender } = render(<Hero balance={null} loading usd="$1" actions={null} />);
    expect(screen.getByRole('status', { name: 'Syncing wallet..' })).toBeTruthy();
    expect(screen.queryByText('$1')).toBeNull();

    rerender(<Hero balance={null} error="node is down" usd="$1" actions={null} />);
    expect(screen.queryByRole('status')).toBeNull();
    expect(screen.queryByRole('button')).toBeNull();
    expect(screen.getByText('-').closest('[title]')?.getAttribute('title')).toBe('Could not read the balance: node is down');
  });
});
