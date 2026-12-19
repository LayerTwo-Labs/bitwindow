import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SendPage } from '@/components/send';
import { AddressBookEntrySchema, BitwindowdService, Direction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { walletPasswordHeader } from '@/components/wallet-password';
import { CoinSelectionStrategy, WalletService } from '@/gen/wallet/v1/wallet_pb';
import { CoinOrder, UnspentOutputSchema, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

const replace = vi.fn();
const txid = 'd'.repeat(64);
vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace }),
  usePathname: () => '/send',
  useSearchParams: () => new URLSearchParams(`coins=${'D'.repeat(64)}:3`),
}));

afterEach(cleanup);

type Calls = { orders: CoinOrder[]; sends: string[][]; strategies: { strategy: CoinSelectionStrategy; header: string | null }[] };

function renderSend(
  utxos: () => { utxos: ReturnType<typeof coin>[] },
  previews: string[][],
  calls: Calls = { orders: [], sends: [], strategies: [] },
) {
  let stored = CoinSelectionStrategy.UNSPECIFIED;
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      listUnspent: utxos,
      listFrozenCoins: () => ({ frozen: [], drafts: [] }),
      estimateFee: () => ({ satPerVbyte: 2 }),
      previewSend: (req) => {
        previews.push(req.requiredInputs.map((u) => `${u.txid}:${u.vout}`));
        calls.orders.push(req.coinOrder);
        const order = req.coinOrder === CoinOrder.SMALLEST_FIRST ? [5, 3] : [3, 5];
        return { feeSats: 300n, inputs: req.requiredInputs.length > 0 ? req.requiredInputs : [coin(order[0])] };
      },
      sendTransaction: (req) => {
        calls.sends.push(req.requiredInputs.map((u) => `${u.txid}:${u.vout}`));
        return { txid: 'f'.repeat(64) };
      },
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    service(BitcoinConfService, {
      listNetworks: () => ({ networks: [{ id: 'regtest', network: 'regtest', isCurrent: true }] }),
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      listAddressBook: () => ({
        entries: [
          create(AddressBookEntrySchema, { id: 1n, label: 'Bob', address: 'bcrt1qbob', direction: Direction.SEND }),
          create(AddressBookEntrySchema, { id: 2n, label: 'Mine', address: 'bcrt1qmine', direction: Direction.RECEIVE }),
        ],
      }),
      async *watchAddressBook(_req, ctx) {
        await new Promise((resolve) => ctx.signal.addEventListener('abort', resolve));
      },
    });
    service(WalletService, {
      getCoinSelectionStrategy: () => ({ strategy: stored }),
      setCoinSelectionStrategy: (req, ctx) => {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        calls.strategies.push({ strategy: req.strategy, header });
        if (header !== btoa('pass')) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        stored = req.strategy;
        return {};
      },
    });
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={bitwindowd}>
      <SendPage />
    </RpcProvider>,
  );
}

function coin(vout: number, sats = 70_000_000n) {
  return create(UnspentOutputSchema, { txid, vout, amountSats: sats, confirmations: 2 });
}

describe('SendPage with coins from the UTXOs tab', () => {
  it('pays from the picked coin until the form clears', async () => {
    const previews: string[][] = [];
    renderSend(() => ({ utxos: [coin(3)] }), previews);
    expect(await screen.findByText('1 UTXO · 0.7000,0000 ECX')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Address 1'), { target: { value: 'bcrt1qpay' } });
    fireEvent.change(screen.getByLabelText('Amount 1'), { target: { value: '0.1' } });
    await waitFor(() => expect(previews.at(-1)).toEqual([`${txid}:3`]));

    fireEvent.click(screen.getByRole('button', { name: 'Summary menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Clear the form' }));
    expect(await screen.findByText('Largest First')).toBeTruthy();
    expect(replace).toHaveBeenCalledWith('/send');
  });

  it('stops the send when the picked coin is gone', async () => {
    const previews: string[][] = [];
    renderSend(() => ({ utxos: [coin(4)] }), previews);
    expect(await screen.findByText('A selected UTXO is not in the wallet.')).toBeTruthy();
    expect(screen.queryByText('Largest First')).toBeNull();
    fireEvent.change(screen.getByLabelText('Address 1'), { target: { value: 'bcrt1qpay' } });
    fireEvent.change(screen.getByLabelText('Amount 1'), { target: { value: '0.1' } });
    await new Promise((r) => setTimeout(r, 50));
    expect(previews).toEqual([]);
    expect((screen.getByRole('button', { name: 'Create Transaction' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('stops the send when the UTXOs cannot be read', async () => {
    const previews: string[][] = [];
    renderSend(() => {
      throw new ConnectError('the wallet is busy', Code.Unavailable);
    }, previews);
    expect(await screen.findByText(/^Could not read the UTXOs: .*the wallet is busy/, undefined, { timeout: 5_000 })).toBeTruthy();
  }, 10_000);

  it('sets MAX to the value of the picked coin', async () => {
    const previews: string[][] = [];
    renderSend(() => ({ utxos: [coin(3), coin(5)] }), previews);
    expect(await screen.findByText('1 UTXO · 0.7000,0000 ECX')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Address 1'), { target: { value: 'bcrt1qpay' } });
    fireEvent.click(screen.getByRole('button', { name: 'MAX' }));
    await waitFor(() => expect((screen.getByLabelText('Amount 1') as HTMLInputElement).value).toBe('0.7'));
    expect(previews[0]).toEqual([`${txid}:3`]);
  });

  it('fills an address from the address book and saves a new one', async () => {
    renderSend(() => ({ utxos: [coin(3)] }), []);
    fireEvent.click(screen.getByRole('button', { name: 'Address book' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Pick from address book' }));
    const menu = screen.getByRole('menu', { name: 'Address Book' });
    fireEvent.click(await within(menu).findByRole('menuitem', { name: /Bob/ }));
    expect(screen.queryByText('Mine')).toBeNull();
    expect((screen.getByLabelText('Address 1') as HTMLInputElement).value).toBe('bcrt1qbob');

    fireEvent.change(screen.getByLabelText('Address 1'), { target: { value: 'bcrt1qnew' } });
    fireEvent.click(screen.getByRole('button', { name: 'Address book' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Save to address book' }));
    const dialog = screen.getByRole('dialog', { name: 'Save to Address Book' });
    expect((within(dialog).getByLabelText('Address') as HTMLInputElement).value).toBe('bcrt1qnew');
  });
});

describe('SendPage coin selection', () => {
  const fill = () => {
    fireEvent.change(screen.getByLabelText('Address 1'), { target: { value: 'bcrt1qpay' } });
    fireEvent.change(screen.getByLabelText('Amount 1'), { target: { value: '0.1' } });
  };

  it('saves a strategy with the wallet password and sends the coins of its preview', async () => {
    const calls: Calls = { orders: [], sends: [], strategies: [] };
    renderSend(() => ({ utxos: [coin(3), coin(5, 20_000_000n)] }), [], calls);
    fireEvent.click(screen.getByRole('button', { name: 'Summary menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Clear the form' }));
    fill();
    await waitFor(() => expect(calls.orders.at(-1)).toBe(CoinOrder.LARGEST_FIRST));

    fireEvent.click(await screen.findByRole('button', { name: /Largest First/ }));
    const dialog = screen.getByRole('dialog', { name: 'Pay from' });
    expect(within(dialog).getByText('Minimizes number of inputs for lower fees now')).toBeTruthy();
    fireEvent.click(within(dialog).getByRole('button', { name: 'Coin selection' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Smallest First' }));
    expect(within(dialog).getByText('Cleans up small UTXOs over time')).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    expect(await within(dialog).findByText('wrong wallet password')).toBeTruthy();

    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(within(dialog).queryByRole('button', { name: 'Save' })).toBeNull());
    expect(calls.strategies.map((c) => [c.strategy, c.header])).toEqual([
      [CoinSelectionStrategy.SMALLEST_FIRST, btoa('nope')],
      [CoinSelectionStrategy.SMALLEST_FIRST, btoa('pass')],
    ]);
    fireEvent.click(within(dialog).getByRole('button', { name: 'Close' }));
    expect(await screen.findByText('Smallest First')).toBeTruthy();
    await waitFor(() => expect(calls.orders.at(-1)).toBe(CoinOrder.SMALLEST_FIRST));

    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'pass' } });
    await waitFor(() => expect((screen.getByRole('button', { name: 'Create Transaction' }) as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(screen.getByRole('button', { name: 'Create Transaction' }));
    await waitFor(() => expect(calls.sends).toEqual([[`${txid}:5`]]));
    const link = await screen.findByRole('link', { name: 'View transaction' });
    expect(link.getAttribute('href')).toBe(`https://explorer.signet.drivechain.info/tx/${'f'.repeat(64)}`);
  });

  it('picks and drops coins in Pay from', async () => {
    const previews: string[][] = [];
    renderSend(() => ({ utxos: [coin(3), coin(5, 20_000_000n)] }), previews);
    fireEvent.click(await screen.findByRole('button', { name: /1 UTXO/ }));
    const dialog = screen.getByRole('dialog', { name: 'Pay from' });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Select UTXO(s)' }));
    const options = within(dialog).getAllByRole('option');
    expect(options.map((o) => o.getAttribute('aria-selected'))).toEqual(['true', 'false']);
    fireEvent.click(options[1]);
    expect(await within(dialog).findByText(/dddddd\.\.:3 .*dddddd\.\.:5/)).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Search UTXOs'), { target: { value: '..:5' } });
    expect(within(dialog).getAllByRole('option')).toHaveLength(1);
    fireEvent.click(within(dialog).getByRole('button', { name: 'Close' }));
    expect(await screen.findByText('2 UTXOs · 0.9000,0000 ECX')).toBeTruthy();
    fill();
    await waitFor(() => expect(previews.at(-1)).toEqual([`${txid}:3`, `${txid}:5`]));
  });
});
