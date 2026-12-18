import { create } from '@bufbuild/protobuf';
import { timestampFromDate, timestampFromMs } from '@bufbuild/protobuf/wkt';
import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ChainActivityCard, DrivechainActivityCard, DrivechainEventPanel, FireplaceStrip } from '@/components/overview';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { DrivechainEventKind, DrivechainEventSchema, DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('next/navigation', () => ({ useRouter: () => ({ push, replace: vi.fn() }), usePathname: () => '/overview' }));
vi.mock('@/components/transaction-dialog', () => ({
  TransactionDialog: ({ txid, blockHash }: { txid: string; blockHash: string }) => <div role="dialog">{`tx ${txid} in ${blockHash}`}</div>,
}));

afterEach(() => {
  cleanup();
  push.mockReset();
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

describe('DrivechainActivityCard', () => {
  it('shows the icon of the chain of each event', async () => {
    const { container } = view(<DrivechainActivityCard selected={null} onSelect={() => {}} />);
    await screen.findByText('Deposit');
    const badge = container.querySelector('[data-chain]');
    expect(badge?.getAttribute('data-chain')).toBe('thunder');
    expect(badge?.className).toContain('text-[#5c25ab]');
  });
});

describe('DrivechainEventPanel', () => {
  it('links the block to the block explorer', async () => {
    view(<DrivechainEventPanel event={thunderDeposit} onClose={() => {}} />);
    const link = await screen.findByRole('link', { name: '120' });
    expect(link.getAttribute('href')).toContain(hex('b'));
  });
});
