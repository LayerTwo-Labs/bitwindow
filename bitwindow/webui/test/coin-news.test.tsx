import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { CoinNewsCard } from '@/components/coin-news';
import { walletPasswordHeader } from '@/components/wallet-password';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/overview' }));

afterEach(() => {
  cleanup();
  localStorage.clear();
});

const topics = [{ topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true, retentionDays: 7 }];

function setup() {
  const broadcasts: { topic: string; headline: string; content: string; header: string | null }[] = [];
  const bitwindowd = createRouterTransport(({ service }) => {
    service(MiscService, {
      listTopics: () => ({ topics }),
      listChainTopics: () => ({ topics }),
      listCoinNews: () => ({
        coinNews: [
          {
            topic: 'a1a1a1a1',
            headline: 'A story on chain',
            feeSats: 3000n,
            itemId: 'item',
            txid: 'ab'.repeat(32),
            createTime: timestampFromDate(new Date(2026, 11, 17, 13, 0)),
          },
        ],
      }),
      estimateNewsFee: () => ({ feeSats: 2000n, vsize: 100n, feeSatPerVbyte: 20 }),
      broadcastNews(req, ctx) {
        broadcasts.push({
          topic: req.topic,
          headline: req.headline,
          content: req.content,
          header: ctx.requestHeader.get(walletPasswordHeader),
        });
        return { txid: 'cd'.repeat(32) };
      },
    });
  });
  const drivechaind = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    service(BitcoinConfService, {
      listNetworks: () => ({ networks: [{ id: 'regtest', network: 'regtest', isCurrent: true, explorerHost: 'explorer.example' }] }),
    });
  });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <CoinNewsCard />
    </RpcProvider>,
  );
  return { broadcasts };
}

describe('CoinNewsCard', () => {
  it('lists the stories of the topics', async () => {
    setup();
    expect(await screen.findByText('A story on chain')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Your Topics' }).textContent).toContain('1 topic');
  });

  it('links the txid of a story to the explorer of the network in a new tab', async () => {
    setup();
    fireEvent.click(await screen.findByText('A story on chain'));
    const dialog = await screen.findByRole('dialog', { name: 'Coin News' });
    const link = await within(dialog).findByRole('link', { name: 'abab…abab' });
    expect(link.getAttribute('href')).toBe(`https://explorer.example/tx/${'ab'.repeat(32)}`);
    expect(link.getAttribute('target')).toBe('_blank');
    expect(link.getAttribute('rel')).toBe('noopener noreferrer');
  });

  it('broadcasts the headline and the body with the wallet password', async () => {
    const { broadcasts } = setup();
    await screen.findByText('A story on chain');
    fireEvent.click(screen.getByRole('button', { name: 'Broadcast News' }));
    const dialog = screen.getByRole('dialog', { name: 'Broadcast News' });
    await waitFor(() => expect((within(dialog).getByLabelText('Topic') as HTMLSelectElement).value).toBe('a1a1a1a1'));
    fireEvent.change(within(dialog).getByLabelText('Message (highlighted = headline)'), {
      target: { value: 'Headline\nThe body' },
    });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pw' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Broadcast' }));
    await waitFor(() => expect(broadcasts).toHaveLength(1));
    expect(broadcasts[0]).toEqual({ topic: 'a1a1a1a1', headline: 'Headline', content: 'The body', header: btoa('pw') });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(localStorage.getItem('bitwindow.coinNews.lastBroadcastTopic')).toBe('a1a1a1a1');
  });
});
