import { create } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AddressesPage, ReceivePage } from '@/components/receive';
import {
  type AddressBookEntry,
  AddressBookEntrySchema,
  BitwindowdService,
  Direction,
} from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  AddressType,
  ReceiveAddressSchema,
  UnspentOutputSchema,
  WalletManagerService,
  WalletState,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { addressTypeText, sortReceiveAddresses } from '@/lib/receive';
import { RpcProvider } from '@/lib/rpc';
import { loadWalletCoreBeforeAll } from './wallet-core-wasm';

loadWalletCoreBeforeAll();

const nav = vi.hoisted(() => ({ addresses: false, push: vi.fn() }));

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: nav.push, replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/receive',
}));
vi.mock('@/components/homepage', () => ({ Home: ({ panel }: { panel: ReactNode }) => <div>{panel}</div> }));

const writeText = vi.fn(async (_text: string) => {});
Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });

afterEach(() => {
  cleanup();
  writeText.mockClear();
});

const mine = 'bcrt1qmine';
const payCode = 'PM8TJSBiQmNQDwTogMAbyqJe2PE2kQXjtgh88MRTxsrnHC8zpEtJ8j7Aj628oUFk8X6P5rJ7P5qDudE4Hwq9JXSRzGcZJbdJAjM9oVQ1UKU5j2nqWTNQ';

type Call = { method: string; request: { label: string; address: string; direction: Direction } };

const fresh = 'bcrt1qfresh';
const taproot = 'bcrt1ptaproot';
const change = 'bcrt1qchange';

let client: ReturnType<typeof useQueryClient> | null = null;

function Grab() {
  client = useQueryClient();
  return null;
}

function setup(start: AddressBookEntry[] = [], code = payCode, codeInOtherWallet = false) {
  let entries = [...start];
  const shown = { active: 'w1' };
  const calls: Call[] = [];
  const newAddress: { addressType: AddressType; fresh: boolean }[] = [];
  let nextId = 100;
  const transport = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest', selectedName: 'Regtest' }) });
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, activeWalletId: 'w1' }),
      listWallets: () => ({
        activeWalletId: shown.active,
        wallets: [
          { id: 'w1', bip47PaymentCode: code, receiveAddressTypes: [AddressType.SEGWIT, AddressType.TAPROOT] },
          { id: 'w2', receiveAddressTypes: [AddressType.SEGWIT] },
        ],
      }),
      getNewAddress: (req) => {
        newAddress.push({ addressType: req.addressType, fresh: req.fresh });
        const address = req.fresh ? fresh : req.addressType === AddressType.TAPROOT ? taproot : mine;
        return { address, derivationPath: "m/84'/1'/0'/0/3", index: 3 };
      },
      listReceiveAddresses: () => ({
        addresses: [
          { address: mine, derivationPath: "m/84'/1'/0'/0/3" },
          {
            address: change,
            derivationPath: "m/84'/1'/0'/1/0",
            isChange: true,
            lastUsedAt: timestampFromDate(new Date(2026, 9, 24)),
          },
        ],
      }),
      listUnspent: () => ({ utxos: [create(UnspentOutputSchema, { address: change, amountSats: 100_000_000n })] }),
    });
  });
  const bitwindowdTransport = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      listAddressBook: () => ({ entries }),
      async *watchAddressBook(_req, ctx) {
        await new Promise((resolve) => ctx.signal.addEventListener('abort', resolve));
      },
      createAddressBookEntry(req) {
        calls.push({ method: 'create', request: req });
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
      <Grab />
      {nav.addresses ? <AddressesPage /> : <ReceivePage />}
    </RpcProvider>,
  );
  return { calls, newAddress, shown };
}

const panel = (name: string) => screen.getByRole('region', { name });
const field = (name: string) => within(panel('Payment Request')).getByLabelText(name) as HTMLInputElement;
const type = (name: string, value: string) => fireEvent.change(field(name), { target: { value } });
const qrText = () => within(panel('Receive')).getByRole('img', { name: 'QR code' });

async function openRequest() {
  await waitFor(() => expect(within(panel('Receive')).getByRole('img', { name: 'QR code' })).toBeTruthy());
  fireEvent.click(within(panel('Receive')).getByRole('button', { name: /Payment Request/ }));
  return panel('Payment Request');
}

describe('ReceivePanel', () => {
  it('shows the address of the wallet as a QR code with its rows', async () => {
    setup();
    await waitFor(() => expect(qrText()).toBeTruthy());
    const receive = panel('Receive');
    expect(within(receive).getByText(mine)).toBeTruthy();
    expect(within(receive).getByText('Native SegWit')).toBeTruthy();
    expect(within(receive).getByText('Your BIP47 Payment Code')).toBeTruthy();
    fireEvent.click(within(receive).getByRole('button', { name: 'Copy' }));
    await waitFor(() => expect(writeText).toHaveBeenCalledWith(mine));
  });

  it('picks another address type and takes a new address', async () => {
    const { newAddress } = setup();
    await waitFor(() => expect(qrText()).toBeTruthy());
    fireEvent.click(within(panel('Receive')).getByRole('button', { name: /Address Type/ }));
    const types = panel('Address Type');
    expect(within(types).getByText("m/84'/1'/0'/0/3")).toBeTruthy();
    expect(within(types).getByText('Never used')).toBeTruthy();
    fireEvent.click(within(types).getByText('Taproot'));
    fireEvent.click(within(types).getByRole('button', { name: 'Done' }));
    expect(await within(panel('Receive')).findByText(taproot)).toBeTruthy();
    fireEvent.click(within(panel('Receive')).getByRole('button', { name: 'New Address' }));
    expect(await within(panel('Receive')).findByText(fresh)).toBeTruthy();
    expect(newAddress.at(-1)).toEqual({ addressType: AddressType.TAPROOT, fresh: true });
  });

  it('drops a picked type that the new active wallet does not have', async () => {
    const { shown } = setup();
    await waitFor(() => expect(qrText()).toBeTruthy());
    fireEvent.click(within(panel('Receive')).getByRole('button', { name: /Address Type/ }));
    fireEvent.click(within(panel('Address Type')).getByText('Taproot'));
    fireEvent.click(within(panel('Address Type')).getByRole('button', { name: 'Done' }));
    expect(await within(panel('Receive')).findByText(taproot)).toBeTruthy();
    shown.active = 'w2';
    await act(() => client?.invalidateQueries());
    expect(await within(panel('Receive')).findByText(mine)).toBeTruthy();
    expect(within(panel('Receive')).getByText('Native SegWit')).toBeTruthy();
  });

  it('builds the request from amount, label and message and copies it', async () => {
    setup([], '');
    const request = await openRequest();
    const copy = within(request).getByRole('button', { name: 'Copy' }) as HTMLButtonElement;
    expect(copy.disabled).toBe(true);
    type('Amount, ECX', '0.0015');
    type('Label', 'Rent & bills');
    type('Message', 'For December');
    const uri = `bitcoin:${mine}?amount=0.0015&label=Rent%20%26%20bills&message=For%20December`;
    expect(screen.getByTestId('payment-request').textContent).toBe(uri);
    fireEvent.click(copy);
    await waitFor(() => expect(writeText).toHaveBeenCalledWith(uri));
    fireEvent.click(within(request).getByRole('button', { name: 'Back' }));
    fireEvent.click(within(panel('Receive')).getByRole('button', { name: 'Copied' }));
    await waitFor(() => expect(writeText).toHaveBeenCalledTimes(2));
    expect(writeText).toHaveBeenLastCalledWith(uri);
  });

  it('shows the amount error and falls back to the plain address', async () => {
    setup();
    const request = await openRequest();
    type('Amount, ECX', '0');
    expect(screen.getByText('Enter an amount above zero, or leave the field empty')).toBeTruthy();
    expect(screen.queryByTestId('payment-request')).toBeNull();
    type('Amount, ECX', '21000001');
    expect(screen.getByText('The amount is more than 21 million ECX')).toBeTruthy();
    type('Amount, ECX', '');
    type('Message', 'x'.repeat(480));
    expect(screen.getByText('The label and the message are too long for a payment request')).toBeTruthy();
    expect((within(request).getByRole('button', { name: 'Copy' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('fills the label from the book and saves a new label with the BIP47 entry', async () => {
    const { calls } = setup([create(AddressBookEntrySchema, { id: 1n, label: 'Old', address: mine, direction: Direction.RECEIVE })]);
    await openRequest();
    await waitFor(() => expect(field('Label').value).toBe('Old'));
    type('Label', 'Rent');
    fireEvent.keyDown(field('Label'), { key: 'Enter' });
    await waitFor(() => expect(calls).toHaveLength(2));
    expect(calls.map((c) => c.request)).toMatchObject([
      { label: 'Rent', address: mine, direction: Direction.RECEIVE },
      { label: 'BIP47 Payment Code', address: payCode, direction: Direction.RECEIVE },
    ]);
  });

  it('saves the label on copy', async () => {
    const { calls } = setup([], '');
    await openRequest();
    type('Label', 'Rent');
    fireEvent.click(within(panel('Payment Request')).getByRole('button', { name: 'Copy' }));
    await waitFor(() => expect(calls.map((c) => c.request.address)).toEqual([mine]));
  });

  it('writes no second BIP47 entry when the book has one', async () => {
    const { calls } = setup([
      create(AddressBookEntrySchema, { id: 1n, label: 'My code', address: payCode, direction: Direction.RECEIVE }),
    ]);
    await openRequest();
    await new Promise((resolve) => setTimeout(resolve, 100));
    type('Label', 'Rent');
    fireEvent.keyDown(field('Label'), { key: 'Enter' });
    await waitFor(() => expect(calls.map((c) => c.request.address)).toEqual([mine]));
  });

  it('keeps the label save when a same-seed wallet holds the payment code', async () => {
    const { calls } = setup([], payCode, true);
    await openRequest();
    type('Label', 'Rent');
    fireEvent.keyDown(field('Label'), { key: 'Enter' });
    await waitFor(() => expect(calls.map((c) => c.request.address)).toEqual([mine, payCode]));
    expect(within(panel('Payment Request')).queryByRole('alert')).toBeNull();
  });

  it('opens the Addresses list', async () => {
    setup();
    fireEvent.click(await within(panel('Receive')).findByRole('button', { name: /^Addresses/ }));
    expect(nav.push).toHaveBeenCalledWith('/addresses');
  });

  it('shows the payment code', async () => {
    setup();
    await waitFor(() => expect(qrText()).toBeTruthy());
    fireEvent.click(within(panel('Receive')).getByRole('button', { name: /Your BIP47 Payment Code/ }));
    fireEvent.click(within(panel('BIP47 Payment Code')).getByRole('button', { name: 'Copy' }));
    await waitFor(() => expect(writeText).toHaveBeenCalledWith(payCode));
  });
});

describe('Addresses', () => {
  beforeEach(() => {
    nav.addresses = true;
  });
  afterEach(() => {
    nav.addresses = false;
  });

  it('lists the addresses with a used one first, and opens one in the panel', async () => {
    setup();
    const list = await screen.findByRole('list', { name: 'Addresses' });
    const rows = within(list).getAllByRole('listitem');
    expect(rows.map((r) => r.textContent)).toEqual([
      expect.stringContaining('Change'),
      expect.stringContaining('No label'),
    ]);
    expect(rows[0].textContent).toContain('1.0000,0000');
    fireEvent.click(within(rows[0]).getByRole('button'));
    const address = panel('Change Address');
    expect(within(address).getByText('Native SegWit')).toBeTruthy();
    expect(within(address).getByText("m/84'/1'/0'/1/0")).toBeTruthy();
  });

  it('filters by kind and finds by address', async () => {
    setup();
    const list = await screen.findByRole('list', { name: 'Addresses' });
    await waitFor(() => expect(within(list).getAllByRole('listitem')).toHaveLength(2));
    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Receive' }));
    expect(within(screen.getByRole('list', { name: 'Addresses' })).getAllByRole('listitem')).toHaveLength(1);
    fireEvent.click(screen.getByRole('button', { name: 'Clear Receive' }));
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    fireEvent.change(screen.getByPlaceholderText('Search address or label'), { target: { value: 'zzz' } });
    expect(screen.getByText('No addresses match')).toBeTruthy();
  });
});

describe('receive logic', () => {
  it('names address types as Flutter does', () => {
    expect(addressTypeText(AddressType.UNSPECIFIED, '2N1abc')).toEqual({ name: 'Pay to Script Hash', detail: '2…' });
    expect(addressTypeText(AddressType.UNSPECIFIED, 'bcrt1pxyz')).toEqual({ name: 'Taproot', detail: 'bech32m' });
    expect(addressTypeText(AddressType.LEGACY, 'm123')).toEqual({ name: 'Legacy', detail: '1…' });
    expect(addressTypeText(AddressType.SEGWIT, 'bcrt1q')).toEqual({ name: 'Native SegWit', detail: 'bech32' });
  });

  it('sorts addresses with no use last in both directions', () => {
    const at = (address: string, day?: number) =>
      create(ReceiveAddressSchema, { address, lastUsedAt: day ? timestampFromDate(new Date(2026, 0, day)) : undefined });
    const list = [at('a'), at('b', 2), at('c', 5)];
    const sort = (ascending: boolean) =>
      sortReceiveAddresses(list, { query: '', kind: 'all', column: 'last_used_at', ascending, balances: new Map() }).map(
        (a) => a.address,
      );
    expect(sort(false)).toEqual(['c', 'b', 'a']);
    expect(sort(true)).toEqual(['b', 'c', 'a']);
  });
});
