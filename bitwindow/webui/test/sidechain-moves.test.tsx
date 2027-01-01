import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render as renderUi, screen, within } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { MoveReceipt, MoveRow, MovesPanel } from '@/components/sidechain-activity';
import type { ActivityItem } from '@/lib/activity';
import { RpcProvider } from '@/lib/rpc';
import { ecash } from '@/lib/ticker';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/sidechains',
  useSearchParams: () => new URLSearchParams(),
}));
vi.mock('@/components/transaction-dialog', () => ({
  TransactionDialog: ({ txid }: { txid: string }) => <div role="dialog">{`Transaction ${txid}`}</div>,
}));

beforeEach(() => {
  vi.setSystemTime(new Date(2026, 11, 28));
});

afterEach(() => {
  cleanup();
  vi.useRealTimers();
  vi.restoreAllMocks();
});

const render = (ui: ReactNode) => renderUi(<RpcProvider transport={createRouterTransport(() => {})}>{ui}</RpcProvider>);

const deposit: ActivityItem = {
  id: 'deposit:a',
  kind: 'deposit',
  txid: 'a'.repeat(64),
  account: 'bitcoin',
  accountName: 'Bitcoin',
  toAccount: 'thunder',
  toAccountName: 'Thunder',
  amountSats: 6_000_000n,
  time: null,
  pending: true,
  status: 'Waits for Thunder',
  statusDetail: '1 confirmation',
  tone: 'warning',
  note: '',
  address: 's9_x',
  feeSats: 500n,
  mainchainFeeSats: 0n,
  withdrawal: null,
  confirmations: 1,
  creditConfirmations: null,
  slot: 9,
};

const withdrawal: ActivityItem = {
  ...deposit,
  id: 'withdrawal:bitnames:b',
  kind: 'withdrawal',
  txid: 'b'.repeat(64),
  account: 'bitnames',
  accountName: 'BitNames',
  toAccount: 'bitcoin',
  toAccountName: 'Bitcoin',
  amountSats: 20_000_000n,
  time: new Date(2026, 11, 20, 10, 0),
  pending: false,
  status: 'Paid out',
  tone: 'success',
  address: 'bc1x',
  mainchainFeeSats: 10_000n,
  withdrawal: {
    outpoint: `${'b'.repeat(64)}:0`,
    mainAddress: 'bc1x',
    valueSats: 20_000_000n,
    mainFeeSats: 10_000n,
    paidIn: 'c'.repeat(64),
    bundleId: 'c'.repeat(64),
    bundleStatus: 'paidOut',
    bundleHeight: 1306,
    votes: null,
    voteThreshold: 5,
  },
  slot: 2,
};

describe('MoveRow', () => {
  const phoneWidth = (phone: boolean) =>
    vi.spyOn(window, 'matchMedia').mockImplementation(
      (query: string) =>
        ({
          matches: phone && query === '(max-width: 639px)',
          media: query,
          addEventListener: () => {},
          removeEventListener: () => {},
        }) as unknown as MediaQueryList,
    );

  it('shows the chain, the state and the amount', () => {
    phoneWidth(false);
    const onClick = vi.fn();
    render(<MoveRow item={deposit} named onClick={onClick} />);
    const row = screen.getByRole('button');
    expect(row.textContent).toBe('Deposit to Thunder0.0600,0000Waits for ThunderECX');
    fireEvent.click(row);
    expect(onClick).toHaveBeenCalled();
  });

  it('puts the chain on the second line on a phone', () => {
    phoneWidth(true);
    render(<MoveRow item={deposit} named onClick={vi.fn()} />);
    expect(screen.getByRole('button').textContent).toBe('Deposit0.0600,0000Thunder · Waits for ThunderECX');
  });

  it('leaves out the chain when one chain is shown', () => {
    phoneWidth(false);
    render(<MoveRow item={deposit} named={false} onClick={vi.fn()} />);
    expect(screen.getByRole('button').textContent).toBe('Deposit0.0600,0000Waits for ThunderECX');
  });
});

describe('MovesPanel', () => {
  const panel = (items: ActivityItem[], onOpen = vi.fn()) =>
    render(<MovesPanel items={items} loaded error={null} onOpen={onOpen} onClose={vi.fn()} />);

  it('lists the moves under their groups and opens one', () => {
    const onOpen = vi.fn();
    panel([withdrawal, deposit], onOpen);
    const region = screen.getByRole('region', { name: 'Your History' });
    expect(within(region).getAllByRole('heading', { level: 3 }).map((h) => h.textContent)).toEqual(['Pending', 'December']);
    fireEvent.click(within(region).getByRole('button', { name: /Withdrawal from BitNames/ }));
    expect(onOpen).toHaveBeenCalledWith(withdrawal);
  });

  it('filters by the search and by type', () => {
    panel([withdrawal, deposit]);
    fireEvent.change(screen.getByPlaceholderText('Search txid, address, note or name'), { target: { value: 'bc1x' } });
    expect(screen.queryByRole('button', { name: /Deposit to Thunder/ })).toBeNull();
    fireEvent.change(screen.getByPlaceholderText('Search txid, address, note or name'), { target: { value: '' } });
    fireEvent.click(screen.getByRole('button', { name: 'More actions' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Deposits' }));
    expect(screen.queryByRole('button', { name: /Withdrawal from BitNames/ })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Clear Deposits' }));
    expect(screen.getByRole('button', { name: /Withdrawal from BitNames/ })).toBeTruthy();
  });

  it('filters by sidechain', () => {
    panel([withdrawal, deposit]);
    fireEvent.click(screen.getByRole('button', { name: 'More actions' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'BitNames' }));
    expect(screen.queryByRole('button', { name: /Deposit to Thunder/ })).toBeNull();
    expect(screen.getByRole('button', { name: 'Clear BitNames' })).toBeTruthy();
  });

  it('says when there is nothing to show', () => {
    panel([]);
    expect(screen.getByText('No deposits or withdrawals yet')).toBeTruthy();
    cleanup();
    panel([deposit]);
    fireEvent.change(screen.getByPlaceholderText('Search txid, address, note or name'), { target: { value: 'zzz' } });
    expect(screen.getByText('No activity matches')).toBeTruthy();
  });

  it('shows skeleton rows while it loads', () => {
    render(<MovesPanel items={[]} loaded={false} error="no node" onOpen={vi.fn()} onClose={vi.fn()} />);
    expect(screen.getByRole('status', { name: 'Loading deposits and withdrawals' })).toBeTruthy();
    expect(screen.getByRole('alert').textContent).toBe('No node');
  });
});

describe('MoveReceipt', () => {
  it('shows a deposit with its history and note, and opens its L1 transaction', () => {
    render(<MoveReceipt item={deposit} ticker={ecash} onClose={vi.fn()} onBundle={vi.fn()} />);
    expect(screen.getByRole('heading', { name: 'Deposit of 0.0600,0000 ECX to' })).toBeTruthy();
    expect(screen.getByText('6 000 000 szats')).toBeTruthy();
    expect(screen.getByText('Deposit Fee')).toBeTruthy();
    expect(screen.getByText('Paid Out on Thunder')).toBeTruthy();
    expect(screen.getByText('You cannot cancel a deposit.')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'View in Explorer' }));
    expect(screen.getByRole('dialog').textContent).toBe(`Transaction ${deposit.txid}`);
  });

  it('opens the bundle of a withdrawal', () => {
    const onBundle = vi.fn();
    render(<MoveReceipt item={withdrawal} ticker={ecash} onClose={vi.fn()} onBack={vi.fn()} onBundle={onBundle} />);
    expect(screen.getByRole('heading', { name: 'Withdrawal of 0.2000,0000 ECX to' })).toBeTruthy();
    expect(screen.getByText('Mainchain Fee')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Back' })).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'View the Bundle' }));
    expect(onBundle).toHaveBeenCalledWith(2, 'c'.repeat(64));
  });
});
