import { createRouterTransport } from '@connectrpc/connect';
import { useQuery } from '@tanstack/react-query';
import { act, cleanup, render, screen, waitFor } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import {
  commentsQuery,
  useDrivechainActivity,
  usePrefetchComments,
  usePrefetchHomeReads,
} from '@/lib/overview-queries';
import { RpcProvider, useBitwindowdClient } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/' }));

afterEach(cleanup);

function Story({ itemId }: { itemId: string }) {
  const misc = useBitwindowdClient(MiscService);
  const comments = useQuery(commentsQuery(misc, itemId));
  return <p>{comments.data ? `${comments.data.comments.length} comments` : 'none'}</p>;
}

let open: (itemId: string) => void = () => {};

function Home() {
  usePrefetchComments(['a', '', 'b']);
  const [shown, setShown] = useState<string | null>(null);
  open = setShown;
  return shown ? <Story itemId={shown} /> : null;
}

describe('usePrefetchComments', () => {
  it('reads the comments of each story ahead, and an opened story shows them at once and reads them again', async () => {
    const reads: string[] = [];
    let hold = false;
    const bitwindowd = createRouterTransport(({ service }) => {
      service(MiscService, {
        listComments: (req) => {
          reads.push(req.itemId);
          return hold ? new Promise(() => {}) : { comments: [{ itemId: `${req.itemId}1`, body: 'hi' }] };
        },
      });
    });
    render(
      <RpcProvider transport={createRouterTransport(() => {})} bitwindowdTransport={bitwindowd}>
        <Home />
      </RpcProvider>,
    );
    await waitFor(() => expect(reads.sort()).toEqual(['a', 'b']));
    hold = true;
    act(() => open('b'));
    expect(await screen.findByText('1 comments')).toBeTruthy();
    await waitFor(() => expect(reads).toEqual(['a', 'b', 'b']));
  });
});

function Events() {
  const { events, loading } = useDrivechainActivity();
  return <p>{loading ? 'loading' : `${events.length} events`}</p>;
}

function Frame() {
  usePrefetchHomeReads();
  const [shown, setShown] = useState(false);
  open = () => setShown(true);
  return shown ? <Events /> : null;
}

describe('usePrefetchHomeReads', () => {
  it('reads the news, the topics and the drivechain events ahead, and the page shows them with no second read', async () => {
    const reads: string[] = [];
    const bitwindowd = createRouterTransport(({ service }) => {
      service(DrivechainService, {
        listDrivechainActivity: () => {
          reads.push('drivechain');
          return { events: [{ slot: 9 }, { slot: 9 }] };
        },
      });
      service(MiscService, {
        listCoinNews: () => {
          reads.push('news');
          return {};
        },
        listTopics: () => {
          reads.push('topics');
          return {};
        },
        listChainTopics: () => {
          reads.push('chainTopics');
          return {};
        },
      });
    });
    render(
      <RpcProvider transport={createRouterTransport(() => {})} bitwindowdTransport={bitwindowd}>
        <Frame />
      </RpcProvider>,
    );
    await waitFor(() => expect(reads.sort()).toEqual(['chainTopics', 'drivechain', 'news', 'topics']));
    act(() => open(''));
    expect(screen.getByText('2 events')).toBeTruthy();
    expect(reads).toHaveLength(4);
  });
});
