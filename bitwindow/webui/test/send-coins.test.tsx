import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SendPage } from '@/components/send';
import { AddressBookEntrySchema, BitwindowdService, Direction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { UnspentOutputSchema, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

const replace = vi.fn();
const txid = 'd'.repeat(64);
vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace }),
  usePathname: () => '/send',
  useSearchParams: () => new URLSearchParams(`coins=${'D'.repeat(64)}:3`),
}));

afterEach(cleanup);

function renderSend(utxos: () => { utxos: ReturnType<typeof coin>[] }, previews: string[][]) {
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      listUnspent: utxos,
      estimateFee: () => ({ satPerVbyte: 2 }),
      previewSend: (req) => {
        previews.push(req.requiredInputs.map((u) => `${u.txid}:${u.vout}`));
        return { feeSats: 300n };
      },
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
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
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={bitwindowd}>
      <SendPage />
    </RpcProvider>,
  );
}

function coin(vout: number) {
  return create(UnspentOutputSchema, { txid, vout, amountSats: 70_000_000n, confirmations: 2 });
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
    expect(await screen.findByText('Any UTXO')).toBeTruthy();
    expect(replace).toHaveBeenCalledWith('/send');
  });

  it('stops the send when the picked coin is gone', async () => {
    const previews: string[][] = [];
    renderSend(() => ({ utxos: [coin(4)] }), previews);
    expect(await screen.findByText('A selected UTXO is not in the wallet.')).toBeTruthy();
    expect(screen.queryByText('Any UTXO')).toBeNull();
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
