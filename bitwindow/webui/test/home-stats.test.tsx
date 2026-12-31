import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { HomeStatCards } from '@/components/home-stats';

const mode = vi.hoisted(() => ({ deniability: true }));

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ push: vi.fn() }) }));
vi.mock('@/lib/mode', async (original) => ({
  ...(await original<typeof import('@/lib/mode')>()),
  pageInMode: (path: string) => path !== '/deniability' || mode.deniability,
}));
vi.mock('@/lib/overview-queries', () => ({ useChainActivity: () => ({ blocks: [], blocksError: null }) }));
vi.mock('@/components/mempool-card', () => ({ useMempool: () => ({ stats: undefined, statsError: null }) }));
vi.mock('@/lib/deniability-queries', () => ({ useDenials: () => ({ data: new Map() }) }));
vi.mock('@/components/settings-soft-forks', () => ({
  useSoftForkStatuses: () => ({ nodeMode: { data: undefined }, status: () => ({ label: 'Enforcing' }) }),
}));

describe('HomeStatCards', () => {
  beforeEach(() => {
    mode.deniability = true;
  });
  afterEach(cleanup);

  it('shows the Deniability stat when the mode has the page', () => {
    render(<HomeStatCards onBlocks={vi.fn()} onMempool={vi.fn()} />);
    expect(screen.getByText('Deniability')).toBeTruthy();
  });

  it('hides the Deniability stat when the mode has no such page', () => {
    mode.deniability = false;
    render(<HomeStatCards onBlocks={vi.fn()} onMempool={vi.fn()} />);
    expect(screen.queryByText('Deniability')).toBeNull();
    expect(screen.getByText('Soft Forks')).toBeTruthy();
  });
});
