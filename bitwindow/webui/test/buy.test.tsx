import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { HomeHero } from '@/components/homepage';
import { buyUrl } from '@/lib/buy';
import { tickerForNetwork } from '@/lib/ticker';

const address = 'bc1qal2tvcpmtpjexysx42md3x73lkz7nxy9zr3p2d';
const push = vi.fn();
const state = vi.hoisted(() => ({
  network: 'ecash',
  receive: { data: undefined as string | undefined, isLoading: false },
}));

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ push, replace: vi.fn() }), usePathname: () => '/' }));
vi.mock('@/lib/queries', async (original) => ({
  ...(await original<typeof import('@/lib/queries')>()),
  useNetwork: () => ({ id: state.network, ticker: tickerForNetwork(state.network) }),
  useWallets: () => ({ data: undefined }),
}));
vi.mock('@/lib/wallet-hooks', async (original) => ({
  ...(await original<typeof import('@/lib/wallet-hooks')>()),
  useReceiveAddress: () => state.receive,
  useWalletBalance: () => ({ data: undefined, error: null }),
}));
vi.mock('@/lib/overview-queries', async (original) => ({
  ...(await original<typeof import('@/lib/overview-queries')>()),
  usePrice: () => ({ price: null }),
}));
vi.mock('@/components/sidechain-activity', () => ({ MoveReceipt: () => null, useActivity: () => ({ items: [] }) }));
vi.mock('@/components/faucet', () => ({ useGetCoins: () => ({ shown: false }) }));
vi.mock('@/components/mining-store', () => ({ useMiningStore: () => ({ regtest: false }) }));
vi.mock('@/components/all-chains', () => ({ AllChainsCard: () => null }));
vi.mock('@/components/home-panels', () => ({ useHomePanels: () => ({ show: vi.fn() }) }));

const open = vi.fn();

beforeEach(() => {
  state.network = 'ecash';
  state.receive = { data: address, isLoading: false };
  vi.stubGlobal('open', open);
});

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  vi.clearAllMocks();
});

const buy = () => screen.getByRole('button', { name: /Buy$/ }) as HTMLButtonElement;

describe('buyUrl', () => {
  it('puts the address in the SideShift link', () => {
    expect(buyUrl(address)).toBe(`https://sideshift.ai/btc/ecx?settleAddress=${address}`);
  });
});

describe('Buy on Home', () => {
  it('opens SideShift with the address of the wallet', () => {
    render(<HomeHero />);
    fireEvent.click(buy());
    expect(open).toHaveBeenCalledWith(buyUrl(address), '_blank', 'noopener,noreferrer');
    expect(push).not.toHaveBeenCalled();
  });

  it('waits for the address', () => {
    state.receive = { data: undefined, isLoading: true };
    render(<HomeHero />);
    expect(buy().disabled).toBe(true);
  });

  it('opens Receive when the wallet gives no address', () => {
    state.receive = { data: undefined, isLoading: false };
    render(<HomeHero />);
    fireEvent.click(buy());
    expect(push).toHaveBeenCalledWith('/receive');
    expect(open).not.toHaveBeenCalled();
  });

  it.each(['mainnet', 'signet', 'regtest', ''])('hides on network "%s"', (network) => {
    state.network = network;
    render(<HomeHero />);
    expect(screen.getByRole('button', { name: 'Receive' })).toBeTruthy();
    expect(screen.queryByRole('button', { name: /Buy$/ })).toBeNull();
  });
});
