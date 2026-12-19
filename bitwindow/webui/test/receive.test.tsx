import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ReceivePage } from '@/components/receive';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import {
  type AddressBookEntry,
  AddressBookEntrySchema,
  BitwindowdService,
  Direction,
} from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { AddressType, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/receive',
  useSearchParams: () => new URLSearchParams(),
}));

const writeText = vi.fn(async (_text: string) => {});
Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });

afterEach(() => {
  cleanup();
  writeText.mockClear();
});

const password = 'kitpass';
const mine = 'bcrt1qmine';
const payCode = 'PM8TJSBiQmNQDwTogMAbyqJe2PE2kQXjtgh88MRTxsrnHC8zpEtJ8j7Aj628oUFk8X6P5rJ7P5qDudE4Hwq9JXSRzGcZJbdJAjM9oVQ1UKU5j2nqWTNQ';

type Call = { method: string; request: { label: string; address: string; direction: Direction }; password: string | null };

function setup(start: AddressBookEntry[] = [], code = payCode, codeInOtherWallet = false) {
  let entries = [...start];
  const calls: Call[] = [];
  let nextId = 100;
  const transport = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest', selectedName: 'Regtest' }) });
    service(WalletManagerService, {
      listWallets: () => ({
        activeWalletId: 'w1',
        wallets: [{ id: 'w1', bip47PaymentCode: code, receiveAddressTypes: [AddressType.SEGWIT] }],
      }),
      getNewAddress: () => ({ address: mine, derivationPath: "m/84'/1'/0'/0/3", index: 3 }),
      listReceiveAddresses: () => ({ addresses: [{ address: mine, derivationPath: "m/84'/1'/0'/0/3" }] }),
      listUnspent: () => ({ utxos: [] }),
    });
  });
  const bitwindowdTransport = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      listAddressBook: () => ({ entries }),
      async *watchAddressBook(_req, ctx) {
        await new Promise((resolve) => ctx.signal.addEventListener('abort', resolve));
      },
      createAddressBookEntry(req, ctx) {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        calls.push({ method: 'create', request: req, password: header });
        if (header !== encodeWalletPassword(password)) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        if (codeInOtherWallet && req.address === code) {
          throw new ConnectError('the address belongs to another wallet', Code.FailedPrecondition);
        }
        const saved = create(AddressBookEntrySchema, { id: BigInt(nextId++), label: req.label, address: req.address, direction: req.direction });
        entries = [...entries.filter((e) => !(e.address === req.address && e.direction === req.direction)), saved];
        return { entry: saved };
      },
    });
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={bitwindowdTransport}>
      <ReceivePage />
    </RpcProvider>,
  );
  return calls;
}

const field = (name: string) => screen.getByLabelText(name) as HTMLInputElement;
const type = (name: string, value: string) => fireEvent.change(field(name), { target: { value } });
const qrText = () => screen.getByRole('img', { name: 'QR code' });

describe('ReceivePage request', () => {
  it('builds the request from amount, label and message and copies it', async () => {
    setup();
    await screen.findByLabelText('Amount');
    expect(screen.queryByText('Payment request')).toBeNull();
    const plainQr = qrText().innerHTML;

    type('Amount', '0.0015');
    type('Label', 'Rent & bills');
    type('Message', 'For December');
    const uri = `bitcoin:${mine}?amount=0.0015&label=Rent%20%26%20bills&message=For%20December`;
    expect(screen.getByTestId('payment-request').textContent).toBe(uri);
    expect(qrText().innerHTML).not.toBe(plainQr);

    fireEvent.click(screen.getByRole('button', { name: 'Copy payment request' }));
    await waitFor(() => expect(writeText).toHaveBeenCalledWith(uri));
    fireEvent.click(screen.getByRole('button', { name: 'Copy' }));
    await waitFor(() => expect(writeText).toHaveBeenCalledTimes(2));
    expect(writeText).toHaveBeenLastCalledWith(uri);
  });

  it('shows the amount error and falls back to the plain address', async () => {
    setup();
    await screen.findByLabelText('Amount');
    type('Amount', '0');
    expect(screen.getByText('Enter an amount above zero, or leave the field empty')).toBeTruthy();
    expect(screen.queryByTestId('payment-request')).toBeNull();
    type('Amount', '21000001');
    expect(screen.getByText('The amount is more than 21 million ECX')).toBeTruthy();
    type('Amount', '');
    type('Message', 'x'.repeat(480));
    expect(screen.getByText('The label and the message are too long for a payment request')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Copy' }));
    await waitFor(() => expect(writeText).toHaveBeenCalledWith(mine));
  });

  it('fills the label from the book and saves a new label with the BIP47 entry', async () => {
    const calls = setup([create(AddressBookEntrySchema, { id: 1n, label: 'Old', address: mine, direction: Direction.RECEIVE })]);
    await waitFor(() => expect(field('Label').value).toBe('Old'));
    expect(screen.queryByRole('button', { name: 'Save' })).toBeNull();

    type('Label', 'Rent');
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    const dialog = screen.getByRole('dialog', { name: 'Edit Label' });
    expect((within(dialog).getByLabelText('Label') as HTMLInputElement).value).toBe('Rent');
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'wrong' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await within(dialog).findByText('wrong wallet password');
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());

    expect(calls.slice(1).map((c) => c.request)).toMatchObject([
      { label: 'Rent', address: mine, direction: Direction.RECEIVE },
      { label: 'BIP47 Payment Code', address: payCode, direction: Direction.RECEIVE },
    ]);
    expect(calls.slice(1).every((c) => c.password === encodeWalletPassword(password))).toBe(true);
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Save' })).toBeNull());
    expect(field('Label').value).toBe('Rent');
  });

  it('opens the save dialog with Enter in the label field', async () => {
    setup();
    await screen.findByLabelText('Amount');
    fireEvent.keyDown(field('Label'), { key: 'Enter' });
    expect(screen.queryByRole('dialog')).toBeNull();
    type('Label', 'Rent');
    fireEvent.keyDown(field('Label'), { key: 'Enter' });
    expect(screen.getByRole('dialog', { name: 'Add Label' })).toBeTruthy();
  });

  it('writes no second BIP47 entry when the book has one', async () => {
    const calls = setup([
      create(AddressBookEntrySchema, { id: 1n, label: 'My code', address: payCode, direction: Direction.RECEIVE }),
    ]);
    await screen.findByLabelText('Amount');
    await waitFor(() => expect(screen.queryByText('Loading addresses')).toBeNull());
    type('Label', 'Rent');
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    const dialog = screen.getByRole('dialog', { name: 'Add Label' });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.map((c) => c.request.address)).toEqual([mine]);
  });

  it('writes no BIP47 entry for a wallet with no payment code', async () => {
    const calls = setup([], '');
    await screen.findByLabelText('Amount');
    type('Label', 'Rent');
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    const dialog = screen.getByRole('dialog', { name: 'Add Label' });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.map((c) => c.request.address)).toEqual([mine]);
  });

  it('keeps the label save when a same-seed wallet holds the payment code', async () => {
    const calls = setup([], payCode, true);
    await screen.findByLabelText('Amount');
    await waitFor(() => expect(screen.queryByText('Loading addresses')).toBeNull());
    type('Label', 'Rent');
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    const dialog = screen.getByRole('dialog', { name: 'Add Label' });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.map((c) => c.request.address)).toEqual([mine, payCode]);
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Save' })).toBeNull());
  });

  it('puts the label from the dialog into the request', async () => {
    setup([], '');
    await screen.findByLabelText('Amount');
    type('Label', 'Rent');
    fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    const dialog = screen.getByRole('dialog', { name: 'Add Label' });
    fireEvent.change(within(dialog).getByLabelText('Label'), { target: { value: 'December rent' } });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(field('Label').value).toBe('December rent');
    expect(screen.getByTestId('payment-request').textContent).toBe(`bitcoin:${mine}?label=December%20rent`);
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Save' })).toBeNull());
  });
});
