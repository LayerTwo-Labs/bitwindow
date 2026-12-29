import { createRouterTransport } from '@connectrpc/connect';
import { useQuery } from '@tanstack/react-query';
import { act, cleanup, render, screen, waitFor } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import { commentsQuery, usePrefetchComments } from '@/lib/overview-queries';
import { RpcProvider, useBitwindowdClient } from '@/lib/rpc';

vi.mock('next/navigation', () => ({ useRouter: () => ({ replace: vi.fn() }), usePathname: () => '/' }));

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
