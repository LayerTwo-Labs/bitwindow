import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { AllChainsCard } from '@/components/all-chains';
import type { WalletBalance } from '@/lib/wallet/types';

const balances = vi.hoisted(() => new Map<string, WalletBalance>());

vi.mock('next/navigation', () => ({ useRouter: () => ({ push: vi.fn() }) }));
vi.mock('@/lib/queries', () => ({ useWallets: () => ({ data: { wallets: [{ id: 'w' }] } }) }));
vi.mock('@/lib/unit', () => ({ useMoney: () => ({ coin: (sats: bigint) => `${sats} sats` }) }));
vi.mock('@/lib/wallet-hooks', () => ({
  useWalletBalance: (chain: string) => ({ data: balances.get(chain), error: null }),
}));

describe('AllChainsCard', () => {
  afterEach(cleanup);

  it('counts a maturing Thunder deposit and an unconfirmed L1 receive in the total, with a grey line for them', () => {
    balances.set('l1', { confirmedSats: 109_992_506n, pendingSats: 20_000n, maturingSats: 0n });
    balances.set('thunder', { confirmedSats: 0n, pendingSats: 0n, maturingSats: 100_000_000n });
    render(<AllChainsCard />);
    expect(screen.getByText('210012506 sats')).toBeTruthy();
    expect(screen.getByText('20000 sats unconfirmed · 100000000 sats maturing', { normalizer: (t) => t.replace(/\s+/g, ' ') })).toBeTruthy();
  });

  it('shows no grey line when every coin can be spent', () => {
    balances.set('l1', { confirmedSats: 5n, pendingSats: 0n, maturingSats: 0n });
    balances.set('thunder', { confirmedSats: 7n, pendingSats: 0n, maturingSats: 0n });
    render(<AllChainsCard />);
    expect(screen.getByText('12 sats')).toBeTruthy();
    expect(screen.queryByText(/maturing|unconfirmed/)).toBeNull();
  });
});
