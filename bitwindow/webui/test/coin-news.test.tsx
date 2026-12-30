import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { CoinNewsPage } from '@/components/coin-news';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/' }));

afterEach(() => {
  cleanup();
  localStorage.clear();
});

const topics = [{ topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true, retentionDays: 7 }];
const chainTopics = [...topics, { topic: 'b2b2b2b2', name: 'Japan Weekly', confirmed: true, retentionDays: 7 }];

function setup() {
  const broadcasts: { topic: string; headline: string; content: string }[] = [];
  const subscribed: string[] = [];
  const bitwindowd = createRouterTransport(({ service }) => {
    service(MiscService, {
      listTopics: () => ({ topics }),
      listChainTopics: () => ({ topics: chainTopics }),
      listCoinNews: () => ({
        coinNews: [
          {
            topic: 'a1a1a1a1',
            headline: 'A story on chain',
            url: 'https://example.com/a',
            feeSats: 3000n,
            itemId: 'item',
            txid: 'ab'.repeat(32),
            createTime: timestampFromDate(new Date(2026, 11, 17, 13, 0)),
          },
        ],
      }),
      setTopicSubscribed(req) {
        subscribed.push(req.topic);
        return {};
      },
      estimateNewsFee: () => ({ feeSats: 2000n, vsize: 100n, feeSatPerVbyte: 20 }),
      broadcastNews(req) {
        broadcasts.push({ topic: req.topic, headline: req.headline, content: req.content });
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
      <CoinNewsPage />
    </RpcProvider>,
  );
  return { broadcasts, subscribed };
}

describe('CoinNewsPage', () => {
  it('lists the stories of the topics with a tab for each topic', async () => {
    setup();
    expect(await screen.findByText('A story on chain')).toBeTruthy();
    expect(screen.getByRole('tab', { name: /US Weekly/ })).toBeTruthy();
  });

  it('shows the full title of each story', async () => {
    setup();
    expect((await screen.findByText('A story on chain')).className).not.toMatch(/line-clamp|truncate/);
  });

  it('opens the txid of a story in the explorer of the network in a new tab', async () => {
    const open = vi.spyOn(window, 'open').mockReturnValue(null);
    setup();
    fireEvent.click(await screen.findByText('A story on chain'));
    const transaction = (await screen.findByText('Transaction')).closest('button') as HTMLButtonElement;
    await waitFor(() => expect(transaction.disabled).toBe(false));
    fireEvent.click(transaction);
    expect(open).toHaveBeenCalledWith(`https://explorer.example/tx/${'ab'.repeat(32)}`, '_blank', 'noopener,noreferrer');
    open.mockRestore();
  });

  it('broadcasts the headline and the body', async () => {
    const { broadcasts } = setup();
    await screen.findByText('A story on chain');
    fireEvent.click(screen.getByRole('button', { name: 'Broadcast News' }));
    const panel = await screen.findByRole('region', { name: 'Broadcast News' });
    await waitFor(() => expect(within(panel).getByText('US Weekly')).toBeTruthy());
    fireEvent.change(within(panel).getByLabelText('Message'), { target: { value: 'Headline\nThe body' } });
    fireEvent.click(within(panel).getByRole('button', { name: 'Broadcast' }));
    await waitFor(() => expect(broadcasts).toHaveLength(1));
    expect(broadcasts[0]).toEqual({ topic: 'a1a1a1a1', headline: 'Headline', content: 'The body' });
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Broadcast News' })).toBeNull());
    expect(localStorage.getItem('bitwindow.coinNews.lastBroadcastTopic')).toBe('a1a1a1a1');
  });

  it('opens the topics panel from the filter, and subscribes to a topic on the chain', async () => {
    const { subscribed } = setup();
    await screen.findByText('A story on chain');
    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Manage Topics' }));
    const panel = await screen.findByRole('region', { name: 'Topics' });
    expect(within(panel).getByText('a1a1a1a1 · 7 days')).toBeTruthy();
    expect(within(panel).getByText('Other Topics on the Chain')).toBeTruthy();
    fireEvent.click(within(panel).getByRole('button', { name: 'Subscribe' }));
    await waitFor(() => expect(subscribed).toEqual(['b2b2b2b2']));
  });

  it('opens a topic and goes back to the list', async () => {
    setup();
    await screen.findByText('A story on chain');
    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Manage Topics' }));
    const panel = await screen.findByRole('region', { name: 'Topics' });
    fireEvent.click(within(panel).getByRole('button', { name: /US Weekly/ }));
    const topic = await screen.findByRole('region', { name: 'US Weekly' });
    expect(within(topic).getByText('Confirmed')).toBeTruthy();
    fireEvent.click(within(topic).getByRole('button', { name: 'Back' }));
    expect(await screen.findByRole('region', { name: 'Topics' })).toBeTruthy();
  });

  it('asks in a panel before a story link opens, and can stop asking', async () => {
    const open = vi.spyOn(window, 'open').mockReturnValue(null);
    setup();
    fireEvent.click(await screen.findByText('A story on chain'));
    fireEvent.click(await screen.findByRole('button', { name: 'Open Link' }));
    const warning = await screen.findByRole('region', { name: 'Open Link?' });
    expect(within(warning).getByText('https://example.com/a')).toBeTruthy();
    fireEvent.click(within(warning).getByText('Do Not Warn Me Again'));
    fireEvent.click(within(warning).getByRole('button', { name: 'Open Link' }));
    expect(open).toHaveBeenCalledWith('https://example.com/a', '_blank', 'noopener,noreferrer');
    expect(localStorage.getItem('bitwindow.coinNews.linkWarningOff')).toBe('true');
    expect(await screen.findByRole('region', { name: 'Story' })).toBeTruthy();
    open.mockRestore();
  });
});
