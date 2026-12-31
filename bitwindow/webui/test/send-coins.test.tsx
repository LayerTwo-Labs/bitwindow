import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SendPanel } from '@/components/send';
import { AddressBookEntrySchema, BitwindowdService, Direction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { CoinSelectionStrategy, WalletService } from '@/gen/wallet/v1/wallet_pb';
import { CoinOrder, UnspentOutputSchema, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

const replace = vi.fn();
const onClose = vi.fn();
let coinsParam = `coins=${'D'.repeat(64)}:3`;
const txid = 'd'.repeat(64);
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace }),
  usePathname: () => '/send',
  useSearchParams: () => new URLSearchParams(coinsParam),
}));

afterEach(() => {
  cleanup();
  coinsParam = `coins=${'D'.repeat(64)}:3`;
  onClose.mockReset();
});

type Calls = {
  orders: CoinOrder[];
  sends: string[][];
  strategies: CoinSelectionStrategy[];
  destinations: Record<string, bigint>[];
  subtract: boolean[];
};

const noCalls = (): Calls => ({ orders: [], sends: [], strategies: [], destinations: [], subtract: [] });

function renderSend(
  utxos: () => { utxos: ReturnType<typeof coin>[] },
  previews: string[][],
  calls: Calls = noCalls(),
  previewGate: Promise<void> = Promise.resolve(),
) {
  let stored = CoinSelectionStrategy.UNSPECIFIED;
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, activeWalletId: 'w1' }),
      getBalance: () => ({ confirmedSats: 90_000_000, unconfirmedSats: 0 }),
      listUnspent: utxos,
      listFrozenCoins: () => ({ frozen: [], drafts: [] }),
      estimateFee: () => ({ satPerVbyte: 2 }),
      previewSend: async (req) => {
        await previewGate;
        previews.push(req.requiredInputs.map((u) => `${u.txid}:${u.vout}`));
        calls.orders.push(req.coinOrder);
        calls.subtract.push(req.subtractFeeFromAmount);
        const order = req.coinOrder === CoinOrder.SMALLEST_FIRST ? [5, 3] : [3, 5];
        return { feeSats: 300n, inputs: req.requiredInputs.length > 0 ? req.requiredInputs : [coin(order[0])] };
      },
      sendTransaction: (req) => {
        calls.sends.push(req.requiredInputs.map((u) => `${u.txid}:${u.vout}`));
        calls.destinations.push(req.destinations);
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
      setCoinSelectionStrategy: (req) => {
        calls.strategies.push(req.strategy);
        if (calls.strategies.length === 1) {
          throw new ConnectError('bitwindowd is busy', Code.Unavailable);
        }
        stored = req.strategy;
        return {};
      },
    });
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={bitwindowd}>
      <SendPanel onClose={onClose} />
    </RpcProvider>,
  );
}

function coin(vout: number, sats = 70_000_000n) {
  return create(UnspentOutputSchema, { txid, vout, amountSats: sats, confirmations: 2 });
}

const send = () => screen.getByRole('region', { name: 'Send' });
const panel = (name: string) => screen.getByRole('region', { name });
const to = () => within(send()).getByLabelText('To');
const amount = () => within(send()).getByLabelText('Amount') as HTMLInputElement;
const fill = (address = 'bcrt1qpay', value = '0.1') => {
  fireEvent.change(to(), { target: { value: address } });
  fireEvent.change(amount(), { target: { value } });
};
const mainButton = () => within(send()).getByRole('button', { name: 'Send' }) as HTMLButtonElement;

describe('SendPanel with coins from the UTXOs tab', () => {
  it('pays from the picked coin until the form clears', async () => {
    const previews: string[][] = [];
    renderSend(() => ({ utxos: [coin(3)] }), previews);
    expect(await within(send()).findByText('1 UTXO · 0.7000,0000 ECX')).toBeTruthy();
    fill();
    await waitFor(() => expect(previews.at(-1)).toEqual([`${txid}:3`]));
    expect(await within(send()).findByText('0.0000,0300 ECX')).toBeTruthy();
    expect(within(send()).getByText('0.7999,9700 ECX')).toBeTruthy();

    fireEvent.click(within(send()).getByRole('button', { name: 'More actions' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Clear All' }));
    expect(await within(send()).findByText('Any UTXO')).toBeTruthy();
    expect(replace).toHaveBeenCalledWith('/send');
  });

  it('stops the send when the picked coin is gone', async () => {
    const previews: string[][] = [];
    const calls = noCalls();
    renderSend(() => ({ utxos: [coin(4)] }), previews, calls);
    expect(await screen.findByText('A selected UTXO is not in the wallet.')).toBeTruthy();
    fill();
    fireEvent.click(mainButton());
    await new Promise((r) => setTimeout(r, 50));
    expect(previews).toEqual([]);
    expect(calls.sends).toEqual([]);
  });

  it('stops the send when the UTXOs cannot be read', async () => {
    renderSend(() => {
      throw new ConnectError('the wallet is busy', Code.Unavailable);
    }, []);
    expect(await screen.findByText(/^Could not read the UTXOs: .*the wallet is busy/, undefined, { timeout: 5_000 })).toBeTruthy();
  }, 10_000);

  it('sets Max to the value of the picked coin', async () => {
    const previews: string[][] = [];
    renderSend(() => ({ utxos: [coin(3), coin(5)] }), previews);
    expect(await within(send()).findByText('1 UTXO · 0.7000,0000 ECX')).toBeTruthy();
    fireEvent.change(to(), { target: { value: 'bcrt1qpay' } });
    fireEvent.click(within(send()).getByRole('button', { name: 'Max' }));
    await waitFor(() => expect(amount().value).toBe('0.7'));
    expect(previews[0]).toEqual([`${txid}:3`]);
  });
});

describe('SendPanel recipients', () => {
  it('names the missing address when Send is tapped on an empty form', async () => {
    const calls = noCalls();
    renderSend(() => ({ utxos: [coin(3)] }), [], calls);
    fireEvent.click(mainButton());
    expect(await within(send()).findByText('Please enter an address for all recipients.')).toBeTruthy();
    expect(calls.sends).toEqual([]);
  });

  it('picks an address from the address book and saves a new one', async () => {
    renderSend(() => ({ utxos: [coin(3)] }), []);
    fireEvent.click(within(send()).getByRole('button', { name: 'Address Book' }));
    fireEvent.click(await within(panel('Address Book')).findByRole('button', { name: /Bob/ }));
    expect(screen.queryByText('Mine')).toBeNull();
    const row = within(send()).getByRole('button', { name: /Bob/ });
    expect(row.textContent).toContain('bcrt1qbob');

    fireEvent.click(row);
    const recipient = panel('Recipient');
    expect(within(recipient).queryByText('Save to Address Book')).toBeNull();
    fireEvent.change(within(recipient).getByLabelText('To'), { target: { value: 'bcrt1qnew' } });
    fireEvent.click(within(recipient).getByRole('button', { name: 'Save to Address Book' }));
    expect(within(panel('Save to Address Book')).getByText('bcrt1qnew')).toBeTruthy();
  });

  it('opens a payment request into the address and the amount', async () => {
    renderSend(() => ({ utxos: [coin(3)] }), []);
    fireEvent.change(to(), { target: { value: 'bitcoin:bcrt1qpay?amount=0.25&label=Rent' } });
    await waitFor(() => expect(amount().value).toBe('0.25'));
    expect(within(send()).getByRole('button', { name: /To/ }).textContent).toContain('bcrt1qpay');

    fireEvent.click(within(send()).getByRole('button', { name: /To/ }));
    fireEvent.change(within(panel('Recipient')).getByLabelText('To'), { target: { value: 'bitcoin:bcrt1qpay?req-x=1' } });
    expect(await screen.findByText('Required parameter not understood: req-x')).toBeTruthy();
  });

  it('sends to two recipients with their own amounts', async () => {
    coinsParam = '';
    const calls = noCalls();
    renderSend(() => ({ utxos: [coin(3), coin(5)] }), [], calls);
    fill('bcrt1qone', '0.1');
    fireEvent.click(within(send()).getByRole('button', { name: 'Add Recipient' }));
    const recipient = panel('Recipient');
    fireEvent.change(within(recipient).getByLabelText('Amount'), { target: { value: '0.2' } });
    fireEvent.change(within(recipient).getByLabelText('To'), { target: { value: 'bcrt1qtwo' } });
    fireEvent.click(within(recipient).getByRole('button', { name: 'Done' }));
    expect(within(send()).getByText('0.3000,0000 ECX')).toBeTruthy();
    await waitFor(() => expect(mainButton().disabled).toBe(false));
    fireEvent.click(mainButton());
    await waitFor(() => expect(calls.destinations).toEqual([{ bcrt1qone: 10_000_000n, bcrt1qtwo: 20_000_000n }]));
    expect(await screen.findByText('Sent 0.3000,0000 ECX to 2 recipients')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Done' }));
    expect(onClose).toHaveBeenCalled();
  });

  it('drops a Send tap when the payment changes before its preview', async () => {
    coinsParam = '';
    const calls = noCalls();
    let open = () => {};
    const gate = new Promise<void>((resolve) => {
      open = resolve;
    });
    const previews: string[][] = [];
    renderSend(() => ({ utxos: [coin(3), coin(5)] }), previews, calls, gate);
    fill('bcrt1qone', '0.1');
    fireEvent.click(mainButton());
    fireEvent.change(amount(), { target: { value: '0.2' } });
    open();
    await waitFor(() => expect(previews.length).toBeGreaterThan(0));
    await waitFor(() => expect(within(send()).getByRole('button', { name: 'Send' }).getAttribute('aria-busy')).not.toBe('true'));
    await new Promise((resolve) => setTimeout(resolve, 50));
    expect(calls.sends).toEqual([]);
  });

  it('takes the fee from the amount when the recipient pays it', async () => {
    coinsParam = '';
    const calls = noCalls();
    renderSend(() => ({ utxos: [coin(3)] }), [], calls);
    fill();
    fireEvent.click(within(send()).getByRole('button', { name: /^Fee/ }));
    const fee = panel('Fee');
    expect(await within(fee).findByText('2 szat/vB')).toBeTruthy();
    fireEvent.click(within(fee).getByText('The Recipient'));
    fireEvent.click(within(fee).getByRole('button', { name: 'Done' }));
    await waitFor(() => expect(calls.subtract.at(-1)).toBe(true));
  });
});

describe('SendPanel coin selection', () => {
  it('saves a strategy after a failed try and sends the coins of its preview', async () => {
    coinsParam = '';
    const calls = noCalls();
    renderSend(() => ({ utxos: [coin(3), coin(5, 20_000_000n)] }), [], calls);
    fill();
    await waitFor(() => expect(calls.orders.at(-1)).toBe(CoinOrder.LARGEST_FIRST));

    fireEvent.click(within(send()).getByRole('button', { name: /Pay From/ }));
    const payFrom = panel('Pay From');
    expect(within(payFrom).getByText('Minimizes number of inputs for lower fees now')).toBeTruthy();
    fireEvent.click(within(payFrom).getByText('Smallest First'));
    expect(await within(payFrom).findByText('Could not save the coin selection: bitwindowd is busy')).toBeTruthy();
    fireEvent.click(within(payFrom).getByText('Smallest First'));
    await waitFor(() => expect(within(payFrom).getByText('Smallest first')).toBeTruthy());
    expect(calls.strategies).toEqual([CoinSelectionStrategy.SMALLEST_FIRST, CoinSelectionStrategy.SMALLEST_FIRST]);
    fireEvent.click(within(payFrom).getByRole('button', { name: 'Done' }));
    await waitFor(() => expect(calls.orders.at(-1)).toBe(CoinOrder.SMALLEST_FIRST));

    await waitFor(() => expect(mainButton().disabled).toBe(false));
    fireEvent.click(mainButton());
    await waitFor(() => expect(calls.sends).toEqual([[`${txid}:5`]]));
    expect(await screen.findByText('Sent 0.1000,0000 ECX to')).toBeTruthy();
  });

  it('picks and drops coins in Pay From', async () => {
    const previews: string[][] = [];
    renderSend(() => ({ utxos: [coin(3), coin(5, 20_000_000n)] }), previews);
    fireEvent.click(await within(send()).findByRole('button', { name: /1 UTXO/ }));
    const payFrom = panel('Pay From');
    const options = () => within(payFrom).getAllByRole('option').slice(5);
    expect(options().map((o) => o.getAttribute('aria-selected'))).toEqual(['true', 'false']);
    fireEvent.click(within(options()[1]).getByRole('button'));
    fireEvent.change(within(payFrom).getByLabelText('Search UTXOs'), { target: { value: ':5' } });
    expect(options()).toHaveLength(1);
    fireEvent.click(within(payFrom).getByRole('button', { name: 'Done' }));
    expect(await within(send()).findByText('2 UTXOs · 0.9000,0000 ECX')).toBeTruthy();
    fill();
    await waitFor(() => expect(previews.at(-1)).toEqual([`${txid}:3`, `${txid}:5`]));
  });
});
