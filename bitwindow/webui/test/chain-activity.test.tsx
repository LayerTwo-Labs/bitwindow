import { createRouterTransport } from '@connectrpc/connect';
import { act, cleanup, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import { newsRefreshMs, useChainActivity, useNews } from '@/lib/overview-queries';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ push: vi.fn(), replace: vi.fn() }) }));

function Card() {
  return <p>{useChainActivity().txs.map((tx) => tx.txid).join(' ')}</p>;
}

function News() {
  useNews();
  return null;
}

const flush = (ms = 50) => act(() => vi.advanceTimersByTimeAsync(ms));

describe('useChainActivity', () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => {
    cleanup();
    vi.useRealTimers();
  });

  it('opens one stream for all cards, and limits the reads of the news', async () => {
    let opens = 0;
    let reads = 0;
    let send: (txid: string) => void = () => {};
    const transport = createRouterTransport(({ service }) => {
      service(MiscService, {
        listCoinNews: () => {
          reads++;
          return {};
        },
        listTopics: () => ({}),
        listChainTopics: () => ({}),
      });
      service(BitwindowdService, {
        listBlocks: () => ({}),
        async *watchRecentTransactions() {
          opens++;
          while (true) {
            const txid = await new Promise<string>((resolve) => {
              send = resolve;
            });
            yield { transactions: [{ txid }] };
          }
        },
      });
    });
    const page = (cards: number) => (
      <RpcProvider transport={transport} bitwindowdTransport={transport}>
        <News />
        {Array.from({ length: cards }, (_, i) => (
          // biome-ignore lint/suspicious/noArrayIndexKey: the cards keep their order.
          <Card key={i} />
        ))}
      </RpcProvider>
    );
    const { rerender } = render(page(3));
    await flush();
    expect(opens).toBe(1);
    const first = reads;
    for (const txid of ['a', 'b', 'c', 'd']) {
      send(txid);
      await flush();
    }
    expect(screen.getAllByText('d')).toHaveLength(3);
    expect(reads).toBe(first + 1);
    rerender(page(4));
    await flush();
    expect(screen.getAllByText('d')).toHaveLength(4);
    expect(opens).toBe(1);
    await flush(newsRefreshMs);
    expect(reads).toBe(first + 2);
    await flush(3 * newsRefreshMs);
    expect(reads).toBe(first + 2);
  });
});
