import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ChainOverview } from '@/components/chain';
import { ChainActivityPage } from '@/components/chain-history';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { DrivechainEventKind, DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { ExplorerService } from '@/gen/explorer/v1/explorer_pb';
import { BinaryStatusMsgSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import { loadWalletCoreBeforeAll } from './wallet-core-wasm';

loadWalletCoreBeforeAll();

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=thunder'),
}));
vi.mock('@/components/sidechain-move', () => ({
  MovePanel: ({ slot, withdraw }: { slot: number; withdraw: boolean }) => (
    <section aria-label="Move">{`slot ${slot} ${withdraw ? 'withdraw' : 'deposit'}`}</section>
  ),
}));

afterEach(cleanup);

const now = Math.floor(Date.now() / 1000);

function Binaries({ children }: { children: ReactNode }) {
  const queryClient = useQueryClient();
  useState(() =>
    queryClient.setQueryData(keys.binaries, [
      create(BinaryStatusMsgSchema, { name: 'thunder', displayName: 'Thunder', slot: 9, connected: true }),
    ]),
  );
  return children;
}

const coinsJson = JSON.stringify([
  { outpoint: { Deposit: `${'d'.repeat(64)}:0` }, output: { address: 'thunderaddr0', content: { Value: 75_000_000 } } },
  { outpoint: { Regular: { txid: 'b'.repeat(64), vout: 1 } }, output: { address: 'thunderaddr1', content: { Value: 1_000_000 } } },
]);

/** The card of the wallet activity on the Home page of Thunder. */
async function activityCard(): Promise<HTMLElement> {
  const heading = await screen.findByRole('heading', { name: 'Your Thunder Activity' });
  const card = heading.closest('section');
  if (!card) {
    throw new Error('the activity heading has no card');
  }
  return card;
}

function renderHome({
  sendFails = false,
  lookup = 'found',
  utxosJson = coinsJson,
  page = <ChainOverview name="thunder" />,
  deposits = [],
}: {
  sendFails?: boolean;
  lookup?: 'found' | 'missing' | 'fails';
  utxosJson?: string;
  page?: ReactNode;
  deposits?: { txid: string; slot: number; amountSats: bigint; confirmations: number }[];
} = {}) {
  const transfers: { address: string; amountSats: bigint }[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, activeWalletId: 'w1' }),
      listWallets: () => ({ activeWalletId: 'w1', wallets: [] }),
      listSidechainDeposits: () => ({ deposits }),
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    service(BitwindowdService, { getPrice: () => ({ usd: 15.62 }) });
    service(ThunderService, {
      getBalance: () => ({ availableSats: 50_000_000n, totalSats: 51_000_000n }),
      listWalletTransactions: () => ({
        tipHeight: 20,
        transactions: [
          { txid: 'a'.repeat(64), valueSats: 3_000_000n, blockHeight: 20, blockTime: BigInt(now - 600), confirmed: true },
          { txid: 'b'.repeat(64), valueSats: -2_001_000n, feeSats: 1000n },
        ],
      }),
      getPendingWithdrawalBundle: () => ({ bundleJson: '' }),
      getWalletUtxos: () => ({ utxosJson }),
      getNewAddress: () => ({ address: 'thunderaddr1' }),
      transfer: (req) => {
        if (sendFails) {
          throw new Error('no coins');
        }
        transfers.push({ address: req.address, amountSats: req.amountSats });
        return { txid: 'c'.repeat(64) };
      },
    });
    service(ExplorerService, {
      getOverview: () => ({ blocks: [] }),
      getTransaction: () => {
        if (lookup === 'missing') {
          throw new ConnectError('Thunder holds no transaction', Code.NotFound);
        }
        if (lookup === 'fails') {
          throw new ConnectError('explorer is down', Code.Unavailable);
        }
        return {};
      },
    });
    service(DrivechainService, {
      listDrivechainActivity: () => ({
        events: [
          { kind: DrivechainEventKind.DEPOSIT, slot: 9, sidechainName: 'Thunder', amountSatoshi: 75_000_000n, blockHeight: 300, blockHash: 'h1', blockTime: BigInt(now - 120) },
          { kind: DrivechainEventKind.DEPOSIT, slot: 2, sidechainName: 'BitNames', amountSatoshi: 1n, blockHeight: 301 },
        ],
      }),
    });
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <Binaries>{page}</Binaries>
    </RpcProvider>,
  );
  return transfers;
}

describe('ChainOverview', () => {
  it('shows the coins of the wallet, the largest first, and opens one', async () => {
    renderHome();
    const card = (await screen.findByRole('heading', { name: 'Your UTXOs' })).closest('section') as HTMLElement;
    await waitFor(() => expect(within(card).getAllByRole('button').length).toBe(3));
    const rows = within(card).getAllByRole('button').slice(1);
    expect(rows[0].textContent).toContain('Deposit from eCash');
    expect(rows[0].textContent).toContain('dddd…dddd:0');
    expect(rows[1].textContent).toContain('Change');
    fireEvent.click(rows[1]);
    const panel = screen.getByRole('complementary', { name: 'Panel' });
    expect(within(panel).getByRole('heading', { name: 'Change' })).toBeTruthy();
    expect(within(panel).getByText('0.0100,0000 ECX')).toBeTruthy();
    expect(within(panel).getByText('Confirmed')).toBeTruthy();
  });

  it('shows the coins card with no coins', async () => {
    renderHome({ utxosJson: '[]' });
    const card = (await screen.findByRole('heading', { name: 'Your UTXOs' })).closest('section') as HTMLElement;
    expect(await within(card).findByText('No UTXOs yet')).toBeTruthy();
    expect(within(card).queryByRole('button', { name: 'See All ›' })).toBeNull();
  });

  it('shows a transaction that the node does not index with no error', async () => {
    renderHome({ lookup: 'missing' });
    const side = await activityCard();
    await waitFor(() => expect(within(side).getByText('Received')).toBeTruthy());
    // A failed read shows its error after the one retry, 1 s later.
    await new Promise((done) => setTimeout(done, 1500));
    expect(within(side).queryByRole('alert')).toBeNull();
  });

  it('shows the error of a failed transaction lookup', async () => {
    renderHome({ lookup: 'fails' });
    const side = await activityCard();
    await waitFor(() => expect(within(side).getByRole('alert').textContent).toContain('Explorer is down'), { timeout: 4000 });
  });

  it('shows the balance and the activity of the wallet', async () => {
    renderHome();
    await waitFor(() => expect(screen.getByText('0.5000,0000 ECX')).toBeTruthy());
    expect(await screen.findByText('$7.81')).toBeTruthy();
    expect(screen.queryByText('ECX $15.62')).toBeNull();
    expect(screen.getByText('0.0100,0000 ECX pending')).toBeTruthy();
    const side = await activityCard();
    await waitFor(() => expect(within(side).getByText('Received')).toBeTruthy());
    expect(within(within(side).getByRole('region', { name: 'Pending' })).getByText('Sent')).toBeTruthy();
    expect(screen.queryByText('BitNames')).toBeNull();
  });

  it('shows a deposit that Thunder did not credit yet as on the way in and pending', async () => {
    renderHome({ deposits: [{ txid: 'e'.repeat(64), slot: 9, amountSats: 100_000_000n, confirmations: 2 }] });
    await waitFor(() => expect(screen.getByText(/1.0000,0000 ECX on the way in/)).toBeTruthy());
    const side = await activityCard();
    const pending = await within(side).findByRole('region', { name: 'Pending' });
    expect(within(pending).getByText('Deposited to Thunder')).toBeTruthy();
    expect(within(pending).getByText('Waits for Thunder')).toBeTruthy();
  });

  it('opens the receipt of a row', async () => {
    renderHome();
    const side = await activityCard();
    fireEvent.click(await within(side).findByText('Sent'));
    const panel = screen.getByRole('complementary', { name: 'Panel' });
    expect(within(panel).getByRole('heading', { name: 'Sent 0.0200,0000 ECX' })).toBeTruthy();
    expect(within(panel).getByText('Waits for the next block')).toBeTruthy();
  });

  it('shows the activity of the wallet in place of the drivechain events', async () => {
    renderHome();
    const card = await activityCard();
    expect(within(card).getByRole('heading', { level: 2, name: 'Your Thunder Activity' })).toBeTruthy();
    expect(screen.queryByRole('heading', { name: 'Drivechain Activity' })).toBeNull();
    expect(screen.queryByRole('complementary', { name: 'Side' })).toBeNull();
    expect(screen.queryByRole('img', { name: 'Yours' })).toBeNull();
  });

  it('sends Thunder coins through the wallet', async () => {
    const transfers = renderHome();
    await waitFor(() => expect(screen.getByText('0.5000,0000 ECX')).toBeTruthy());
    fireEvent.click(screen.getByRole('button', { name: 'Send' }));
    const panel = screen.getByRole('region', { name: 'Send' });
    fireEvent.change(within(panel).getByLabelText('Amount'), { target: { value: '0.1' } });
    fireEvent.change(within(panel).getByLabelText('To'), { target: { value: 'tx1to' } });
    fireEvent.click(within(panel).getByRole('button', { name: 'Send' }));
    await waitFor(() => expect(screen.getByText('Sent 0.1000,0000 ECX to')).toBeTruthy());
    expect(transfers).toEqual([{ address: 'tx1to', amountSats: 10_000_000n }]);
  });

  it('shows a new Thunder address in Receive', async () => {
    renderHome();
    fireEvent.click(screen.getByRole('button', { name: 'Receive' }));
    const panel = screen.getByRole('region', { name: 'Receive' });
    await waitFor(() => expect(within(panel).getByRole('img', { name: 'QR code' })).toBeTruthy());
    expect(within(panel).getByText('Send only Thunder coins to this address.')).toBeTruthy();
  });

  it('opens Move for the slot', async () => {
    renderHome();
    await waitFor(() => expect((screen.getByRole('button', { name: 'Peg' }) as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(screen.getByRole('button', { name: 'Peg' }));
    expect(screen.getByRole('region', { name: 'Move' }).textContent).toBe('slot 9 withdraw');
  });
});

describe('ChainActivityPage', () => {
  it('lists every row of the wallet under day headings, and filters them', async () => {
    renderHome({ page: <ChainActivityPage name="thunder" /> });
    const card = screen.getByRole('region', { name: 'Activity' });
    expect(within(card).getByRole('heading', { level: 1, name: 'Activity' })).toBeTruthy();
    await waitFor(() => expect(within(card).getByText('Received')).toBeTruthy());
    expect(within(card).getByText('Pending')).toBeTruthy();
    expect(within(card).getByText('Sent')).toBeTruthy();
    fireEvent.click(within(card).getByRole('button', { name: 'Search' }));
    fireEvent.change(within(card).getByRole('textbox'), { target: { value: 'bbbb' } });
    await waitFor(() => expect(within(card).queryByText('Received')).toBeNull());
    expect(within(card).getByText('Sent')).toBeTruthy();
  });

  it('opens the receipt of a row beside the list', async () => {
    renderHome({ page: <ChainActivityPage name="thunder" /> });
    fireEvent.click(await screen.findByText('Sent'));
    const panel = screen.getByRole('complementary', { name: 'Panel' });
    expect(within(panel).getByRole('heading', { name: 'Sent 0.0200,0000 ECX' })).toBeTruthy();
  });

  it('opens from See All of the Home page', async () => {
    renderHome();
    const side = await activityCard();
    await within(side).findByText('Received');
    fireEvent.click(within(side).getByRole('button', { name: 'See All ›' }));
    expect(push).toHaveBeenCalledWith('/chain?name=thunder&tab=activity');
  });
});
