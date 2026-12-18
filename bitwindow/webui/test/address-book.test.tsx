import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AddressBookButton, AddressBookPage, ReceiveLabelDialog, SaveToBookDialog } from '@/components/address-book';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import {
  type AddressBookEntry,
  AddressBookEntrySchema,
  BitwindowdService,
  Direction,
} from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/address-book',
  useSearchParams: () => new URLSearchParams(),
}));

const password = 'kitpass';
const longLabel = 'A label that is much too long to fit on one line of a phone screen';

type Call = { method: string; request: unknown; password: string | null };

function entry(id: number, label: string, address: string, direction = Direction.SEND): AddressBookEntry {
  return create(AddressBookEntrySchema, { id: BigInt(id), label, address, direction });
}

function fakeBitwindowd(start: AddressBookEntry[], exported = '') {
  let entries = [...start];
  let nextId = 100;
  const calls: Call[] = [];
  const gate = (method: string, request: unknown, header: string | null) => {
    calls.push({ method, request, password: header });
    if (header !== encodeWalletPassword(password)) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
  };
  const transport = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      listAddressBook: () => ({ entries }),
      async *watchAddressBook(_req, ctx) {
        await new Promise((resolve) => ctx.signal.addEventListener('abort', resolve));
      },
      createAddressBookEntry(req, ctx) {
        gate('create', req, ctx.requestHeader.get(walletPasswordHeader));
        const saved = entry(nextId++, req.label, req.address, req.direction);
        entries = [...entries.filter((e) => !(e.address === req.address && e.direction === req.direction)), saved];
        return { entry: saved };
      },
      updateAddressBookEntry(req, ctx) {
        gate('update', req, ctx.requestHeader.get(walletPasswordHeader));
        entries = entries.map((e) => (e.id === req.id ? entry(Number(e.id), req.label, e.address, e.direction) : e));
        return {};
      },
      deleteAddressBookEntry(req, ctx) {
        gate('delete', req, ctx.requestHeader.get(walletPasswordHeader));
        entries = entries.filter((e) => e.id !== req.id);
        return {};
      },
      exportLabels: () => ({ jsonl: exported }),
      importLabels(req, ctx) {
        gate('import', req, ctx.requestHeader.get(walletPasswordHeader));
        return { importedAddresses: 2n, importedTransactions: 1n, importedOutputs: 0n, skipped: 3n };
      },
    });
  });
  return { transport, calls };
}

function renderWith(node: React.ReactNode, start: AddressBookEntry[], exported = '') {
  const fake = fakeBitwindowd(start, exported);
  render(<RpcProvider bitwindowdTransport={fake.transport}>{node}</RpcProvider>);
  return fake.calls;
}

const book = [
  entry(1, 'Carol', 'bcrt1qcarol'),
  entry(2, 'Bob', 'bcrt1qbob'),
  entry(3, '', 'bcrt1qnolabel'),
  entry(4, 'Savings', 'bcrt1qsavings', Direction.RECEIVE),
];

/** Sends the open dialog with a wrong password, then with the right one. */
async function submitTwice(
  dialog: HTMLElement,
  button: string,
  closed = () => expect(screen.queryByRole('dialog')).toBeNull(),
) {
  fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'wrong' } });
  fireEvent.click(within(dialog).getByRole('button', { name: button }));
  expect(await within(dialog).findByText('wrong wallet password')).toBeTruthy();
  fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
  fireEvent.click(within(dialog).getByRole('button', { name: button }));
  await waitFor(closed);
}

function rowLabels(): string[] {
  return screen
    .getAllByRole('row')
    .slice(1)
    .map((row) => row.querySelector('[role=cell]')?.textContent ?? '');
}

let matchMedia: typeof window.matchMedia;

beforeEach(() => {
  matchMedia = window.matchMedia;
});

afterEach(() => {
  cleanup();
  window.matchMedia = matchMedia;
  vi.restoreAllMocks();
});

describe('AddressBookPage', () => {
  it('lists the send entries by label and the receive entries on their tab', async () => {
    renderWith(<AddressBookPage />, book);
    expect(await screen.findByText('Carol')).toBeTruthy();
    expect(screen.getByRole('heading', { name: 'Sending Addresses' })).toBeTruthy();
    expect(rowLabels()).toEqual(['(no label)', 'Bob', 'Carol']);
    expect(screen.queryByText('Savings')).toBeNull();

    fireEvent.click(screen.getByRole('tab', { name: 'Receive' }));
    expect(screen.getByRole('heading', { name: 'Receiving Addresses' })).toBeTruthy();
    expect(screen.getByText('Savings')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Add Address' })).toBeNull();
  });

  it('finds an entry by label or address', async () => {
    renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    fireEvent.change(screen.getByLabelText('Search addresses'), { target: { value: 'BOB' } });
    expect(rowLabels()).toEqual(['Bob']);
    fireEvent.change(screen.getByLabelText('Search addresses'), { target: { value: 'qnolab' } });
    expect(rowLabels()).toEqual(['(no label)']);
    fireEvent.change(screen.getByLabelText('Search addresses'), { target: { value: 'zzz' } });
    expect(screen.getByText('No address matches')).toBeTruthy();
  });

  it('shows the empty text with no entries', async () => {
    renderWith(<AddressBookPage />, []);
    expect(await screen.findByText('No addresses yet')).toBeTruthy();
  });

  it('adds a send entry with the wallet password', async () => {
    const calls = renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    fireEvent.click(screen.getByRole('button', { name: 'Add Address' }));
    const dialog = screen.getByRole('dialog', { name: 'New Sending Address' });
    const create = within(dialog).getByRole('button', { name: 'Create' }) as HTMLButtonElement;
    expect(create.disabled).toBe(true);
    fireEvent.change(within(dialog).getByLabelText('Address'), { target: { value: ' bcrt1qdave ' } });
    fireEvent.change(within(dialog).getByLabelText('Label'), { target: { value: 'Dave' } });
    expect(create.disabled).toBe(false);
    await submitTwice(dialog, 'Create');
    expect(await screen.findByText('Dave')).toBeTruthy();
    expect(calls.map((c) => [c.method, c.password])).toEqual([
      ['create', encodeWalletPassword('wrong')],
      ['create', encodeWalletPassword(password)],
    ]);
    expect(calls[1].request).toMatchObject({ label: 'Dave', address: 'bcrt1qdave', direction: Direction.SEND });
  });

  it('edits a label and deletes an entry', async () => {
    const calls = renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    const carol = screen.getByText('Carol').closest('[role=row]') as HTMLElement;
    fireEvent.click(within(carol).getByRole('button', { name: 'Row menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Edit Label' }));
    const edit = screen.getByRole('dialog', { name: 'Edit Label' });
    expect((within(edit).getByLabelText('Label') as HTMLInputElement).value).toBe('Carol');
    fireEvent.change(within(edit).getByLabelText('Label'), { target: { value: '' } });
    expect((within(edit).getByRole('button', { name: 'Update' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(within(edit).getByLabelText('Label'), { target: { value: 'Caroline' } });
    await submitTwice(edit, 'Update');
    expect(await screen.findByText('Caroline')).toBeTruthy();
    expect(calls[1].request).toMatchObject({ id: 1n, label: 'Caroline' });

    const bob = screen.getByText('Bob').closest('[role=row]') as HTMLElement;
    fireEvent.click(within(bob).getByRole('button', { name: 'Row menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Delete' }));
    const remove = screen.getByRole('dialog', { name: 'Delete Address' });
    expect(within(remove).getByText('Are you sure you want to delete "Bob"?')).toBeTruthy();
    await submitTwice(remove, 'Delete');
    await waitFor(() => expect(screen.queryByText('Bob')).toBeNull());
    expect(calls[3]).toMatchObject({ method: 'delete', request: { id: 2n } });
  });

  it('asks to delete an entry with no label by its address', async () => {
    renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    const row = screen.getByText('(no label)').closest('[role=row]') as HTMLElement;
    fireEvent.click(within(row).getByRole('button', { name: 'Row menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Delete' }));
    expect(screen.getByText('Are you sure you want to delete "bcrt1qnolabel"?')).toBeTruthy();
  });

  it('copies an address from the row menu', async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });
    Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
    renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    const carol = screen.getByText('Carol').closest('[role=row]') as HTMLElement;
    fireEvent.click(within(carol).getByRole('button', { name: 'Row menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Copy address' }));
    expect(writeText).toHaveBeenCalledWith('bcrt1qcarol');
  });

  it('imports a labels file with the wallet password', async () => {
    const calls = renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    const file = new File(['{"type":"addr","ref":"bcrt1qx","label":"X"}\n'], 'labels.jsonl');
    fireEvent.change(screen.getByLabelText('Labels file'), { target: { files: [file] } });
    const dialog = await screen.findByRole('dialog', { name: 'Import Labels (BIP329)' });
    expect(within(dialog).getByText('labels.jsonl')).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'wrong' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Import' }));
    expect(await within(dialog).findByText('Import failed: wrong wallet password')).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Import' }));
    expect(await screen.findByText('Imported 3 labels, skipped 3')).toBeTruthy();
    expect(calls[1].request).toMatchObject({ jsonl: '{"type":"addr","ref":"bcrt1qx","label":"X"}\n' });
  });

  it('says when there are no labels to export', async () => {
    renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    fireEvent.click(screen.getByRole('button', { name: 'Address book menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Export' }));
    expect(await screen.findByText('No labels to export')).toBeTruthy();
  });

  it('downloads the labels as a JSONL file', async () => {
    const createObjectURL = vi.fn((_blob: Blob) => 'blob:labels');
    URL.createObjectURL = createObjectURL;
    URL.revokeObjectURL = vi.fn();
    const click = vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(() => {});
    renderWith(<AddressBookPage />, book, '{"type":"addr"}\n');
    await screen.findByText('Carol');
    fireEvent.click(screen.getByRole('button', { name: 'Address book menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Export' }));
    await waitFor(() => expect(click).toHaveBeenCalled());
    expect((click.mock.contexts[0] as HTMLAnchorElement).download).toMatch(
      /^bitwindow-labels-\d{4}-\d{2}-\d{2}\.jsonl$/,
    );
    expect(await createObjectURL.mock.calls[0][0].text()).toBe('{"type":"addr"}\n');
  });

  it('shows a list with a row menu on a phone', async () => {
    window.matchMedia = ((query: string) => ({
      matches: true,
      media: query,
      addEventListener: () => {},
      removeEventListener: () => {},
    })) as unknown as typeof window.matchMedia;
    renderWith(<AddressBookPage />, [...book, entry(9, longLabel, `bcrt1q${'x'.repeat(58)}`)]);
    const list = await screen.findByRole('list', { name: 'Sending Addresses' });
    expect(
      within(list)
        .getAllByRole('listitem')
        .map((li) => li.querySelector('span')?.textContent),
    ).toEqual(['(no label)', longLabel, 'Bob', 'Carol']);
    expect(within(list).getAllByRole('button', { name: 'Row menu' })).toHaveLength(4);
  });
});

describe('AddressBookButton', () => {
  function Field({ entries, address }: { entries: AddressBookEntry[]; address: string }) {
    return <AddressBookButton entries={entries} address={address} onPick={onPick} onSave={onSave} />;
  }
  const onPick = vi.fn();
  const onSave = vi.fn();

  it('picks a send entry', () => {
    render(<Field entries={book.slice(0, 2)} address="" />);
    fireEvent.click(screen.getByRole('button', { name: 'Address book' }));
    expect((screen.getByRole('menuitem', { name: 'Save to address book' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByRole('menuitem', { name: 'Pick from address book' }));
    const menu = screen.getByRole('menu', { name: 'Address Book' });
    fireEvent.click(within(menu).getByRole('menuitem', { name: /Bob/ }));
    expect(onPick).toHaveBeenCalledWith(book[1]);
    expect(screen.queryByRole('menu')).toBeNull();
  });

  it('shows an empty book', () => {
    render(<Field entries={[]} address="" />);
    fireEvent.click(screen.getByRole('button', { name: 'Address book' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Pick from address book' }));
    expect((screen.getByRole('menuitem', { name: 'No Addresses Saved' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('saves only an address that the book does not hold', () => {
    const { rerender } = render(<Field entries={book} address="bcrt1qbob" />);
    fireEvent.click(screen.getByRole('button', { name: 'Address book' }));
    expect((screen.getByRole('menuitem', { name: 'Save to address book' }) as HTMLButtonElement).disabled).toBe(true);
    rerender(<Field entries={book} address="bcrt1qnew" />);
    fireEvent.click(screen.getByRole('menuitem', { name: 'Save to address book' }));
    expect(onSave).toHaveBeenCalled();
  });

  it('closes on Escape and on an outside click', () => {
    render(<Field entries={book} address="" />);
    fireEvent.click(screen.getByRole('button', { name: 'Address book' }));
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('menu')).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Address book' }));
    fireEvent.mouseDown(document.body);
    expect(screen.queryByRole('menu')).toBeNull();
  });
});

describe('SaveToBookDialog', () => {
  it('saves the address as a send entry', async () => {
    const onClose = vi.fn();
    const calls = renderWith(<SaveToBookDialog address="bcrt1qnew" onClose={onClose} />, []);
    const dialog = screen.getByRole('dialog', { name: 'Save to Address Book' });
    expect((within(dialog).getByLabelText('Address') as HTMLInputElement).readOnly).toBe(true);
    expect((within(dialog).getByRole('button', { name: 'Save' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(within(dialog).getByLabelText('Label'), { target: { value: 'New' } });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'wrong' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    expect(await within(dialog).findByText('Failed to save address: wrong wallet password')).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls[1].request).toMatchObject({ label: 'New', address: 'bcrt1qnew', direction: Direction.SEND });
  });
});

describe('ReceiveLabelDialog', () => {
  it('adds a label to a wallet address', async () => {
    const onClose = vi.fn();
    const calls = renderWith(<ReceiveLabelDialog address="bcrt1qmine" label="" onClose={onClose} />, []);
    const dialog = screen.getByRole('dialog', { name: 'Add Label' });
    expect(within(dialog).getByText("Set a label and click Save when you're done")).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Label'), { target: { value: 'Rent' } });
    await submitTwice(dialog, 'Save', () => expect(onClose).toHaveBeenCalled());
    expect(calls[1].request).toMatchObject({ label: 'Rent', address: 'bcrt1qmine', direction: Direction.RECEIVE });
  });

  it('edits a label that the address has', () => {
    renderWith(<ReceiveLabelDialog address="bcrt1qmine" label="Rent" onClose={() => {}} />, []);
    const dialog = screen.getByRole('dialog', { name: 'Edit Label' });
    expect(within(dialog).getByText("Update the label and click Save when you're done")).toBeTruthy();
    expect((within(dialog).getByLabelText('Label') as HTMLInputElement).value).toBe('Rent');
  });
});
