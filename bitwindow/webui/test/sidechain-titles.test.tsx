import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { renderHook, waitFor } from '@testing-library/react';
import type { ReactNode } from 'react';
import { describe, expect, it, vi } from 'vitest';
import { useSidechains } from '@/lib/queries';

const getSidechains = vi.fn();

vi.mock('@/lib/mode', async (original) => ({ ...(await original<typeof import('@/lib/mode')>()), publicMode: true }));
vi.mock('@/lib/rpc', () => ({
  useClient: () => ({ getSidechains }),
  useBitwindowdClient: () => ({
    listSidechains: async () => ({ sidechains: [{ slot: 9, title: 'Thunder' }, { slot: 2, title: '' }] }),
  }),
}));

function wrapper({ children }: { children: ReactNode }) {
  return <QueryClientProvider client={new QueryClient()}>{children}</QueryClientProvider>;
}

describe('useSidechains', () => {
  it('reads the titles from the public sidechain list in public mode', async () => {
    const { result } = renderHook(() => useSidechains(), { wrapper });
    await waitFor(() => expect(result.current.data?.size).toBe(2));
    expect(result.current.chainName(9)).toBe('Thunder');
    expect(result.current.chainName(2)).toBe('Sidechain 2');
    expect(getSidechains).not.toHaveBeenCalled();
  });
});
