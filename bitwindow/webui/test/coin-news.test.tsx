import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { CoinNewsPage } from '@/components/coin-news';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/' }));

beforeEach(() => {
  vi.setSystemTime(new Date(2026, 11, 28));
});

afterEach(() => {
  cleanup();
  vi.useRealTimers();
  localStorage.clear();
  vi.restoreAllMocks();
});

function setPhone() {
  vi.spyOn(window, 'matchMedia').mockImplementation(
    (query: string) =>
      ({
        matches: query === '(max-width: 639px)',
        media: query,
        addEventListener: () => {},
        removeEventListener: () => {},
      }) as unknown as MediaQueryList,
  );
}

const topics = [{ topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true, retentionDays: 7 }];
const chainTopics = [...topics, { topic: 'b2b2b2b2', name: 'Japan Weekly', confirmed: true, retentionDays: 7 }];

function setup() {
  const broadcasts: { topic: string; headline: string; content: string }[] = [];
  const subscribed: string[] = [];
  const comments: { parentId: string; body: string; feeSats: bigint }[] = [];
  const reactions: { parentId: string; emoji: string; feeSats: bigint }[] = [];
  const bitwindowd = createRouterTransport(({ service }) => {
    service(MiscService, {
      listTopics: () => ({ topics }),
      listChainTopics: () => ({ topics: chainTopics }),
      listCoinNews: () => ({
        coinNews: [
          {
            topic: 'a1a1a1a1',
            headline: 'A story on chain',
            content: 'It has a body. Two sentences.',
            url: 'https://example.com/a',
            reactions: [{ emoji: '🔥', feeSats: 300n }],
            maxCommentChars: 500,
            feeSats: 3000n,
            itemId: 'item',
            txid: 'ab'.repeat(32),
            createTime: timestampFromDate(new Date(2026, 11, 17, 13, 0)),
          },
        ],
      }),
      listComments: () => ({
        comments: [
          {
            itemId: 'c1',
            parentId: 'item',
            author: '12'.repeat(32),
            body: 'x'.repeat(90),
            feeSats: 3000n,
            reactions: [{ emoji: '👍', feeSats: 120n }],
            createTime: timestampFromDate(new Date(2026, 11, 20, 21, 10)),
          },
        ],
      }),
      commentNews(req) {
        comments.push({ parentId: req.parentId, body: req.body, feeSats: req.feeSats });
        return { txid: 'ef'.repeat(32) };
      },
      reactNews(req) {
        reactions.push({ parentId: req.parentId, emoji: req.emoji, feeSats: req.feeSats });
        return { txid: 'aa'.repeat(32) };
      },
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
  return { broadcasts, subscribed, comments, reactions };
}

describe('CoinNewsPage', () => {
  it('lists the stories of the topics with a tab for each topic', async () => {
    setup();
    expect(await screen.findByText(/A story on chain/)).toBeTruthy();
    expect(screen.getByRole('tab', { name: /US Weekly/ })).toBeTruthy();
  });

  it('shows the full title of each story', async () => {
    setup();
    const title = await screen.findByText(/A story on chain/);
    const row = title.closest('button') as HTMLElement;
    expect(title.textContent).toBe('A story on chain\nIt has a body. Two sentences.');
    expect((title.parentElement as HTMLElement).className).not.toMatch(/line-clamp|truncate/);
    expect(row.textContent).toContain('US Weekly · ');
    expect(row.textContent).toMatch(/3\s?000/);
  });

  it('opens the txid of a story in the explorer of the network in a new tab', async () => {
    const open = vi.spyOn(window, 'open').mockReturnValue(null);
    setup();
    fireEvent.click(await screen.findByText(/A story on chain/));
    fireEvent.click(await screen.findByRole('button', { name: 'Dec 17 13:00' }));
    expect(open).toHaveBeenCalledWith(`https://explorer.example/tx/${'ab'.repeat(32)}`, '_blank', 'noopener,noreferrer');
    open.mockRestore();
  });

  it('broadcasts the headline and the body', async () => {
    const { broadcasts } = setup();
    await screen.findByText(/A story on chain/);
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
    await screen.findByText(/A story on chain/);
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
    await screen.findByText(/A story on chain/);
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
    fireEvent.click(await screen.findByText(/A story on chain/));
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

  it('shows the story as a headline, a byline, the text and the comments', async () => {
    setup();
    fireEvent.click(await screen.findByText(/A story on chain/));
    const panel = await screen.findByRole('region', { name: 'Story' });
    expect(within(panel).getByRole('heading', { name: /^A story on chain\s+It has a body\.$/ })).toBeTruthy();
    expect(within(panel).getByText('Two sentences.')).toBeTruthy();
    expect(within(panel).getByText('US Weekly')).toBeTruthy();
    expect(within(panel).queryByText('Fee')).toBeNull();
    expect(await within(panel).findByRole('heading', { name: 'Comments (1)' })).toBeTruthy();
    expect(within(panel).getByText('1212…1212')).toBeTruthy();
    expect(within(panel).getByRole('button', { name: /👍 120/ })).toBeTruthy();
    expect(within(panel).getByRole('button', { name: 'React' })).toBeTruthy();
    expect(within(panel).getByRole('button', { name: 'Reply' })).toBeTruthy();
    expect(within(panel).getByRole('button', { name: /🔥 300/ })).toBeTruthy();
    expect(within(panel).getByRole('button', { name: 'Open Link' })).toBeTruthy();
  });

  it('comments at the fee of the story from the composer', async () => {
    const { comments } = setup();
    fireEvent.click(await screen.findByText(/A story on chain/));
    const panel = await screen.findByRole('region', { name: 'Story' });
    expect(within(panel).getByText(/Fee 3\s?000/)).toBeTruthy();
    const send = within(panel).getByRole('button', { name: 'Comment' }) as HTMLButtonElement;
    expect(send.disabled).toBe(true);
    fireEvent.change(within(panel).getByPlaceholderText('Comment'), { target: { value: ' Nice post ' } });
    fireEvent.click(send);
    await waitFor(() => expect(comments).toEqual([{ parentId: 'item', body: 'Nice post', feeSats: 3000n }]));
  });

  it('reacts at the fee, with the fee as the total', async () => {
    const { reactions } = setup();
    fireEvent.click(await screen.findByText(/A story on chain/));
    const story = await screen.findByRole('region', { name: 'Story' });
    fireEvent.click(within(story).getByRole('button', { name: /🔥 300/ }));
    const panel = await screen.findByRole('region', { name: 'React' });
    await waitFor(() => expect((within(panel).getByRole('textbox') as HTMLInputElement).value).toBe('2 000'));
    expect(within(panel).getByText('Total').nextElementSibling?.textContent).toBe('2 000 szats');
    fireEvent.click(within(panel).getByRole('button', { name: 'Send' }));
    await waitFor(() => expect(reactions).toEqual([{ parentId: 'item', emoji: '👍', feeSats: 2000n }]));
  });

  it('opens React on a phone as a sheet over the story', async () => {
    setPhone();
    setup();
    fireEvent.click(await screen.findByText(/A story on chain/));
    const story = await screen.findByRole('region', { name: 'Story' });
    fireEvent.click(within(story).getByRole('button', { name: /🔥 300/ }));
    const panel = await screen.findByRole('region', { name: 'React' });
    expect(screen.getByRole('region', { name: 'Story' })).toBe(story);
    expect(panel.closest('aside')?.className).toMatch(/bottom-0/);
    expect(panel.closest('aside')?.className).not.toMatch(/top-0/);
    fireEvent.click(within(panel).getByRole('button', { name: 'Back' }));
    await waitFor(() => expect(screen.queryByRole('region', { name: 'React' })).toBeNull());
    expect(screen.getByRole('region', { name: 'Story' })).toBe(story);
    fireEvent.click(within(story).getByRole('button', { name: /🔥 300/ }));
    await screen.findByRole('region', { name: 'React' });
    fireEvent.keyDown(document, { key: 'Escape' });
    await waitFor(() => expect(screen.queryByRole('region', { name: 'React' })).toBeNull());
    expect(screen.getByRole('region', { name: 'Story' })).toBe(story);
  });
});
