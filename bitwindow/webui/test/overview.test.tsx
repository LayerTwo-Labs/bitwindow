import { create } from '@bufbuild/protobuf';
import { timestampFromDate, timestampFromMs } from '@bufbuild/protobuf/wkt';
import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { DrivechainActivitySection, DrivechainEventReceipt } from '@/components/drivechain-events';
import { ChainActivityCard, FireplaceStrip } from '@/components/overview';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { DrivechainEventKind, DrivechainEventSchema, DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import type { ActivityItem } from '@/lib/activity';
import { drivechainReceiptSteps } from '@/lib/drivechain-events';
import { RpcProvider } from '@/lib/rpc';
import { bitcoin } from '@/lib/ticker';

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({ useRouter: () => ({ push, replace: vi.fn() }), usePathname: () => '/' }));
const moves = vi.hoisted(() => ({ items: [] as ActivityItem[] }));
vi.mock('@/components/sidechain-activity', async (original) => ({
  ...(await original<typeof import('@/components/sidechain-activity')>()),
  useActivity: () => ({ items: moves.items, loaded: true, error: null }),
}));
vi.mock('@/components/transaction-dialog', () => ({
  TransactionDialog: ({ txid, blockHash }: { txid: string; blockHash: string }) => <div role="dialog">{`tx ${txid} in ${blockHash}`}</div>,
}));

afterEach(() => {
  cleanup();
  push.mockReset();
  moves.items = [];
});

const hex = (c: string) => c.repeat(64);

const thunderDeposit = create(DrivechainEventSchema, {
  kind: DrivechainEventKind.DEPOSIT,
  slot: 9,
  sidechainName: 'Thunder',
  blockHeight: 120,
  blockHash: hex('b'),
  blockTime: 1_800_000_000n,
  amountSatoshi: 50_000n,
  address: 'addr',
  txid: hex('d'),
});

function view(child: ReactNode, price = { usd: 18.21, symbol: 'ECX', updatedAt: timestampFromMs(Date.now() - 5_000), error: '' }) {
  const bitwindowd = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      getPrice: () => price,
      async *watchFireplaceStats() {
        yield { stats: { transactionCount24h: 7n, coinnewsCount7d: 2n, blockCount24h: 3n } };
        await new Promise(() => {});
      },
      listBlocks: () => ({
        recentBlocks: [{ hash: hex('a'), height: 101, txCount: 2, blockTime: timestampFromDate(new Date(2026, 11, 18, 12, 0)) }],
      }),
      async *watchRecentTransactions() {
        yield {
          transactions: [{ txid: hex('c'), feeSats: 200n, virtualSize: 100, blockHash: hex('a'), confirmedInBlock: 101, time: timestampFromDate(new Date(2026, 11, 18, 12, 1)) }],
        };
        await new Promise(() => {});
      },
    });
    service(DrivechainService, { listDrivechainActivity: () => ({ events: [thunderDeposit] }) });
  });
  const drivechaind = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
  });
  return render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      {child}
    </RpcProvider>,
  );
}

describe('FireplaceStrip', () => {
  it('shows the price of the coin first, then the counts', async () => {
    view(<FireplaceStrip />);
    expect(await screen.findByText('$18.21')).toBeTruthy();
    expect(screen.getByText('ECX Price')).toBeTruthy();
    expect(screen.getByText(/^Last updated \d+s ago$/)).toBeTruthy();
    expect(await screen.findByText('7')).toBeTruthy();
    const titles = ['ECX Price', 'New transactions', 'New coinnews', 'Number of blocks'];
    const shown = titles.map((t) => screen.getByText(t));
    for (let i = 1; i < shown.length; i++) {
      expect(shown[i - 1].compareDocumentPosition(shown[i]) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    }
  });

  it('shows a dash when the price host fails before the first read', async () => {
    view(<FireplaceStrip />, { usd: 0, symbol: 'ECX', updatedAt: undefined as never, error: 'offline' });
    expect(await screen.findByText('Could not read the price')).toBeTruthy();
    expect(screen.getByText('-')).toBeTruthy();
  });
});

describe('ChainActivityCard', () => {
  it('shows a block icon and a transaction icon, and opens the transaction', async () => {
    view(<ChainActivityCard />);
    const table = screen.getByRole('table', { name: 'Latest Chain Activity' });
    const blockRow = (await within(table).findByText('Block 101')).closest('[role=row]') as HTMLElement;
    const txRow = (await within(table).findByText('Transaction')).closest('[role=row]') as HTMLElement;
    expect(blockRow.querySelector('svg')).toBeTruthy();
    expect(txRow.querySelector('svg')).toBeTruthy();
    expect(blockRow.querySelector('svg path')?.getAttribute('d')).not.toBe(txRow.querySelector('svg path')?.getAttribute('d'));

    fireEvent.click(txRow);
    expect(screen.getByRole('dialog').textContent).toBe(`tx ${hex('c')} in ${hex('a')}`);
    fireEvent.click(blockRow);
    expect(push).toHaveBeenCalledWith(expect.stringContaining(hex('a')));
  });
});

describe('DrivechainActivitySection', () => {
  it('opens the event', async () => {
    const open = vi.fn();
    view(<DrivechainActivitySection slot={null} onOpen={open} onMove={vi.fn()} onSeeAll={null} />);
    fireEvent.click(await screen.findByText('Deposit'));
    expect(open).toHaveBeenCalledWith(thunderDeposit);
    expect(screen.queryByText('See All ›')).toBeNull();
  });

  it('shows a waiting deposit at the top, and the event of a credited deposit', async () => {
    const deposit = (txid: string): ActivityItem => ({
      id: `deposit:${txid}`,
      kind: 'deposit',
      txid,
      account: 'bitcoin',
      accountName: 'Bitcoin',
      toAccount: 'thunder',
      toAccountName: 'Thunder',
      amountSats: 100_000_000n,
      time: null,
      pending: true,
      status: 'Unconfirmed',
      statusDetail: '0 confirmations',
      tone: 'warning',
      note: '',
      address: null,
      feeSats: 500n,
      mainchainFeeSats: 0n,
      withdrawal: null,
      confirmations: 0,
      creditConfirmations: null,
      slot: 9,
    });
    const waiting = deposit(hex('e'));
    moves.items = [waiting, { ...deposit(hex('d')), pending: false, confirmations: 2, creditConfirmations: 1 }];
    const move = vi.fn();
    view(<DrivechainActivitySection slot={null} onOpen={vi.fn()} onMove={move} onSeeAll={null} />);
    const pending = await screen.findByText('Thunder · Pending');
    await waitFor(() => expect(screen.getAllByRole('listitem')).toHaveLength(2));
    const rows = screen.getAllByRole('listitem');
    expect(rows[0].textContent).toContain('0 confirmations');
    expect(await within(rows[1]).findByText(/^Thunder · /)).toBeTruthy();
    fireEvent.click(pending);
    expect(move).toHaveBeenCalledWith(waiting);
  });
});

describe('DrivechainEventReceipt', () => {
  it('opens the block in the block explorer', async () => {
    view(<DrivechainEventReceipt event={thunderDeposit} ticker={bitcoin} onClose={() => {}} />);
    expect(await screen.findByText('Thunder · Slot 9')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'View in Explorer' }));
    expect(push).toHaveBeenCalledWith(expect.stringContaining(hex('b')));
  });

  it('shows the votes of a bundle and the payout that comes next', () => {
    const vote = create(DrivechainEventSchema, { kind: DrivechainEventKind.WITHDRAWAL_VOTE, acks: 3, ackThreshold: 10, blocksLeft: 2 });
    const steps = drivechainReceiptSteps(vote, 'Bitcoin', new Date());
    expect(steps.map((s) => s.state)).toEqual(['done', 'current', 'next']);
    expect(steps[2]).toMatchObject({ title: 'Paid Out on Bitcoin', detail: 'Too few blocks left for the votes' });
  });
});
