import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { AllChainsCard } from '@/components/all-chains';
import { ChainPickerContext } from '@/lib/chain-picker';
import type { WalletBalance } from '@/lib/wallet/types';

const balances = vi.hoisted(() => new Map<string, WalletBalance>());
const push = vi.hoisted(() => vi.fn());

vi.mock('@/lib/app-router', () => ({ useAppRouter: () => ({ push }) }));
vi.mock('@/lib/queries', () => ({ useWallets: () => ({ data: { wallets: [{ id: 'w' }] } }) }));
vi.mock('@/lib/unit', () => ({ useMoney: () => ({ coin: (sats: bigint) => `${sats} sats` }) }));
vi.mock('@/lib/chain-balances', async () => {
  const { addBalances } = await import('@/lib/balance');
  return { useChainBalances: () => ({ all: balances.size > 0 ? addBalances([...balances.values()]) : null }) };
});

describe('AllChainsCard', () => {
  afterEach(() => {
    cleanup();
    balances.clear();
    push.mockClear();
  });

  it('counts a maturing Thunder deposit and an unconfirmed L1 receive in the total, with a grey line for them', () => {
    balances.set('l1', { confirmedSats: 109_992_506n, pendingSats: 20_000n, maturingSats: 0n });
    balances.set('thunder', { confirmedSats: 0n, pendingSats: 0n, maturingSats: 100_000_000n });
    render(<AllChainsCard />);
    expect(screen.getByText('210012506 sats')).toBeTruthy();
    expect(screen.getByText('20000 sats unconfirmed · 100000000 sats maturing', { normalizer: (t) => t.replace(/\s+/g, ' ') })).toBeTruthy();
  });

  it('aligns the icon, the label, the value and the chevron to the top', () => {
    balances.set('l1', { confirmedSats: 5n, pendingSats: 2n, maturingSats: 0n });
    balances.set('thunder', { confirmedSats: 0n, pendingSats: 0n, maturingSats: 0n });
    render(<AllChainsCard />);
    const card = screen.getByRole('button');
    expect(card.className).toContain('items-start');
    expect(card.className).not.toContain('items-center');
  });

  it('never cuts the label and never lets the value column get narrower than one word of the total', () => {
    balances.set('l1', { confirmedSats: 0n, pendingSats: 4_899_999_838n, maturingSats: 0n });
    render(<AllChainsCard />);
    expect(screen.getByText('All Chains').className).not.toContain('truncate');
    const total = screen.getByText('4899999838 sats');
    expect(total.className).not.toContain('whitespace-nowrap');
    expect(total.parentElement?.className).not.toContain('min-w-0');
    expect(screen.getByText('4899999838 sats unconfirmed').className).toContain('text-[13px]');
  });

  it('shows no grey line when every coin can be spent', () => {
    balances.set('l1', { confirmedSats: 5n, pendingSats: 0n, maturingSats: 0n });
    balances.set('thunder', { confirmedSats: 7n, pendingSats: 0n, maturingSats: 0n });
    render(<AllChainsCard />);
    expect(screen.getByText('12 sats')).toBeTruthy();
    expect(screen.queryByText(/maturing|unconfirmed/)).toBeNull();
  });

  it('opens the chain picker on a phone', () => {
    const open = vi.fn();
    render(
      <ChainPickerContext.Provider value={open}>
        <AllChainsCard />
      </ChainPickerContext.Provider>,
    );
    fireEvent.click(screen.getByRole('button'));
    expect(open).toHaveBeenCalledOnce();
    expect(push).not.toHaveBeenCalled();
  });

  it('opens Drivechain without the phone shell', () => {
    render(<AllChainsCard />);
    fireEvent.click(screen.getByRole('button'));
    expect(push).toHaveBeenCalledWith('/sidechains');
  });
});
