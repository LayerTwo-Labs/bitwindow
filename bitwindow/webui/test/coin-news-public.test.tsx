import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { CoinNewsSection } from '@/components/coin-news';
import { HomePanelsProvider } from '@/components/home-panels';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/' }));
vi.mock('@/lib/mode', async (original) => {
  const mode = await original<typeof import('@/lib/mode')>();
  return { ...mode, paymentInMode: (payment: Parameters<typeof mode.paymentInMode>[0]) => mode.paymentInMode(payment, 'public') };
});

afterEach(cleanup);

describe('Coin News in public mode', () => {
  it('offers Broadcast News', async () => {
    const show = vi.fn();
    const bitwindowd = createRouterTransport(({ service }) => {
      service(MiscService, {
        listTopics: () => ({ topics: [{ topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true, retentionDays: 7 }] }),
        listChainTopics: () => ({ topics: [] }),
        listCoinNews: () => ({ coinNews: [] }),
      });
    });
    const drivechaind = createRouterTransport(({ service }) => {
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'signet' }) });
    });
    render(
      <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
        <HomePanelsProvider value={{ show, manageTopics: () => {} }}>
          <CoinNewsSection onSeeAll={() => {}} />
        </HomePanelsProvider>
      </RpcProvider>,
    );
    const link = (await screen.findByRole('button', { name: 'Broadcast News' })) as HTMLButtonElement;
    await vi.waitFor(() => expect(link.disabled).toBe(false));
    link.click();
    expect(show).toHaveBeenCalledOnce();
  });
});
