import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { CoinNewsSection } from '@/components/coin-news';
import { HomePanelsProvider } from '@/components/home-panels';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/' }));

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  localStorage.clear();
});

const long =
  'Miners signal for a new sidechain in the next voting period, and the enforcer counts the votes of each block until the period ends';
const headlines = [long, 'Short story', 'Another story'];

function renderSection(phone: boolean) {
  vi.spyOn(window, 'matchMedia').mockImplementation(
    (query: string) =>
      ({ matches: phone && query === '(max-width: 639px)', media: query, addEventListener: () => {}, removeEventListener: () => {} }) as unknown as MediaQueryList,
  );
  const bitwindowd = createRouterTransport(({ service }) => {
    service(MiscService, {
      listTopics: () => ({ topics: [{ topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true, retentionDays: 7 }] }),
      listChainTopics: () => ({ topics: [] }),
      listCoinNews: () => ({
        coinNews: headlines.map((headline, i) => ({
          topic: 'a1a1a1a1',
          headline,
          itemId: `item${i}`,
          txid: `${i}`.repeat(64),
          createTime: timestampFromDate(new Date()),
        })),
      }),
    });
  });
  const drivechaind = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
  });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <HomePanelsProvider value={{ show: () => {}, manageTopics: () => {} }}>
        <CoinNewsSection onSeeAll={() => {}} />
      </HomePanelsProvider>
    </RpcProvider>,
  );
}

const cardOf = (headline: string) => screen.getByText(headline).closest('button') as HTMLElement;

describe('CoinNewsSection', () => {
  for (const phone of [true, false]) {
    it(`shows the full title and stretches each card to the row height on ${phone ? 'a phone' : 'a desktop'}`, async () => {
      renderSection(phone);
      const title = await screen.findByText(long);
      expect(title.className).not.toMatch(/line-clamp|truncate/);
      for (const headline of headlines) {
        expect(cardOf(headline).className.split(' ')).toContain('h-full');
        expect((cardOf(headline).parentElement as HTMLElement).className.split(' ')).toContain('flex');
      }
      const row = cardOf(long).parentElement?.parentElement as HTMLElement;
      expect(row.className.split(' ')).toEqual(expect.arrayContaining(phone ? ['flex', 'snap-x', 'overflow-x-auto'] : ['grid']));
      if (phone) {
        expect((cardOf(long).parentElement as HTMLElement).className.split(' ')).toEqual(
          expect.arrayContaining(['w-[280px]', 'shrink-0', 'snap-start']),
        );
      }
    });
  }
});
