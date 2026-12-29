import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { cleanup, fireEvent, render, renderHook, screen, waitFor, within } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { BidPanel, BidRow, useBids } from '@/components/bmm-bid';
import { type Bid, BidSchema, BidStatus } from '@/gen/web/v1/bmm_pb';
import { isShownBid, type ShownBid, txidHex } from '@/lib/bmm';

const bmm = vi.hoisted(() => ({ listBids: vi.fn(), getBids: vi.fn() }));

vi.mock('@/lib/mode', async (original) => ({ ...(await original<typeof import('@/lib/mode')>()), publicMode: true }));
vi.mock('@/lib/rpc', () => ({ usePublicSession: () => ({ bmm }) }));
vi.mock('@/lib/queries', () => ({ useSidechains: () => ({ chainName: (slot: number) => (slot === 9 ? 'Thunder' : `Sidechain ${slot}`) }) }));
vi.mock('@/lib/unit', () => ({ useMoney: () => ({ coin: (sats: bigint) => `${sats} sats` }) }));
vi.mock('@/lib/core-network', () => ({ useExplorer: () => undefined }));

function bid(first: number, status: BidStatus, feeSats: bigint): ShownBid {
  const txid = new Uint8Array(32);
  txid[0] = first;
  const b: Bid = create(BidSchema, {
    txid,
    slot: 9,
    status,
    feeSats,
    vsize: 100,
    targetHeight: 1201,
    sidechainBlockHash: new Uint8Array(32).fill(0xcd),
    firstSeen: timestampFromDate(new Date(Date.now() - 3 * 60_000)),
  });
  if (!isShownBid(b)) {
    throw new Error('not a shown bid');
  }
  return b;
}

function withQueries(children: ReactNode) {
  return <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>{children}</QueryClientProvider>;
}

afterEach(() => {
  cleanup();
  vi.clearAllMocks();
});

describe('BidRow', () => {
  it('shows the sidechain, the fee rate and next block', () => {
    render(<BidRow bid={bid(1, BidStatus.WAITING, 500n)} time={new Date()} now={new Date()} blockText="Waits" onClick={vi.fn()} />);
    expect(screen.getByText('Block bid · Thunder')).toBeTruthy();
    expect(screen.getByText('5.0 sat/vB')).toBeTruthy();
    expect(screen.getByText('For next block')).toBeTruthy();
  });

  it('fades a lost bid', () => {
    const { container } = render(
      <BidRow bid={bid(1, BidStatus.LOST, 500n)} time={new Date()} now={new Date()} blockText="Waits" onClick={vi.fn()} />,
    );
    expect(screen.getByText('Lost block 1 201')).toBeTruthy();
    expect(container.firstElementChild?.className).toContain('opacity-55');
  });

  it('shows the block of a won bid', () => {
    render(<BidRow bid={bid(1, BidStatus.WON, 500n)} time={new Date()} now={new Date()} blockText="Block 1 201" onClick={vi.fn()} />);
    expect(screen.getByText('Block 1 201')).toBeTruthy();
  });
});

describe('useBids', () => {
  it('reads the bids of the txids', async () => {
    const waiting = bid(1, BidStatus.WAITING, 500n);
    bmm.getBids.mockResolvedValue({ bids: [waiting] });
    const hex = txidHex(waiting.txid);
    const { result } = renderHook(() => useBids([hex, 'ff'.repeat(32)]), { wrapper: ({ children }) => withQueries(children) });
    await waitFor(() => expect(result.current.bids.size).toBe(1));
    expect(result.current.bids.get(hex)?.feeSats).toBe(500n);
    expect(bmm.getBids.mock.calls[0][0].txids[0]).toEqual(waiting.txid);
  });

  it('shows why it could not read', async () => {
    bmm.getBids.mockRejectedValue(new Error('down'));
    const { result } = renderHook(() => useBids(['aa'.repeat(32)]), { wrapper: ({ children }) => withQueries(children) });
    await waitFor(() => expect(result.current.error).toBe('down'));
  });
});

describe('BidPanel', () => {
  it('shows a lost bid with the winner, the bids of the block and the details', async () => {
    const lost = bid(1, BidStatus.LOST, 300n);
    const won = bid(2, BidStatus.WON, 500n);
    const other = bid(3, BidStatus.LOST, 200n);
    bmm.listBids.mockResolvedValue({ bids: [won, lost, other] });
    const onOpen = vi.fn();
    render(withQueries(<BidPanel bid={lost} onBack={vi.fn()} onClose={vi.fn()} onOpen={onOpen} />));

    expect(screen.getByText('Block bid')).toBeTruthy();
    expect(screen.getByText('Thunder · Lost')).toBeTruthy();
    expect(screen.getByText('Bid for block 1 201')).toBeTruthy();
    expect(screen.getByText('Thunder bids for block 1 201')).toBeTruthy();
    await screen.findByText('How sidechain bids work');
    expect(screen.getByText(/This bid offered 300 sats for block 1 201, but another won with 500 sats\./)).toBeTruthy();
    expect(bmm.listBids).toHaveBeenCalledWith({ slot: 9, targetHeight: 1201 });

    const labels = screen.getAllByText(/^(Winning bid|This bid|Other bid)$/).map((e) => e.textContent);
    expect(labels).toEqual(['Winning bid', 'This bid', 'Other bid']);
    expect(screen.getByText('In block')).toBeTruthy();
    expect(screen.getAllByText('Did not win')).toHaveLength(2);
    fireEvent.click(screen.getByText('Other bid'));
    expect(onOpen).toHaveBeenCalledWith(other);

    expect(screen.getByText('Thunder · slot 9')).toBeTruthy();
    expect(screen.getByText('Sidechain block').nextElementSibling?.textContent).toBe('cdcd…cdcd');
    expect(screen.getByText('Fee rate').nextElementSibling?.textContent).toBe('3.0 sat/vB');
    expect(screen.getByText('First seen').nextElementSibling?.textContent).toBe('3 minutes ago');
    expect(screen.getByText('Transaction ID')).toBeTruthy();
  });

  it('explains a waiting bid before the block list arrives', () => {
    bmm.listBids.mockReturnValue(new Promise(() => {}));
    render(withQueries(<BidPanel bid={bid(1, BidStatus.WAITING, 300n)} onBack={vi.fn()} onClose={vi.fn()} onOpen={vi.fn()} />));
    expect(screen.getByText('Thunder · Waiting')).toBeTruthy();
    expect(screen.getByText(/^This bid pays main-chain miners/)).toBeTruthy();
    const thisRow = screen.getByText('This bid').closest('div.shrink-0');
    expect(thisRow && within(thisRow as HTMLElement).getByText('Waiting')).toBeTruthy();
  });
});
