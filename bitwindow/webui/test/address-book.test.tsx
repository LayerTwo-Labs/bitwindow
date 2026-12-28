import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { AddressBookButton, AddressBookPage, ReceiveLabelDialog, SaveToBookDialog, SaveToBookPanel } from '@/components/address-book';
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

type Call = { method: string; request: unknown };

function entry(id: number, label: string, address: string, direction = Direction.SEND): AddressBookEntry {
  return create(AddressBookEntrySchema, { id: BigInt(id), label, address, direction });
}

function fakeBitwindowd(start: AddressBookEntry[], exported = '') {
  let entries = [...start];
  let nextId = 100;
  const calls: Call[] = [];
  // Each first try of a write fails, so a test sees the error and then the retry.
  const gate = (method: string, request: unknown) => {
    calls.push({ method, request });
    if (calls.length % 2 === 1) {
      throw new ConnectError('bitwindowd is busy', Code.Unavailable);
    }
  };
  const transport = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      listAddressBook: () => ({ entries }),
      async *watchAddressBook(_req, ctx) {
        await new Promise((resolve) => ctx.signal.addEventListener('abort', resolve));
      },
      createAddressBookEntry(req) {
        gate('create', req);
        const saved = entry(nextId++, req.label, req.address, req.direction);
        entries = [...entries.filter((e) => !(e.address === req.address && e.direction === req.direction)), saved];
        return { entry: saved };
      },
      updateAddressBookEntry(req) {
        gate('update', req);
        entries = entries.map((e) => (e.id === req.id ? entry(Number(e.id), req.label, e.address, e.direction) : e));
        return {};
      },
      deleteAddressBookEntry(req) {
        gate('delete', req);
        entries = entries.filter((e) => e.id !== req.id);
        return {};
      },
      exportLabels: () => ({ jsonl: exported }),
      importLabels(req) {
        gate('import', req);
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

/** Sends the open dialog, sees its error, and sends it again. */
async function submitTwice(
  dialog: HTMLElement,
  button: string,
  closed = () => expect(screen.queryByRole('dialog')).toBeNull(),
) {
  fireEvent.click(within(dialog).getByRole('button', { name: button }));
  expect(await within(dialog).findByText('bitwindowd is busy')).toBeTruthy();
  fireEvent.click(within(dialog).getByRole('button', { name: button }));
  await waitFor(closed);
}

function rowLabels(): string[] {
  return within(screen.getByRole('list'))
    .getAllByRole('listitem')
    .map((li) => li.querySelector('button div div')?.textContent ?? '');
}

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

const panel = (name: string) => screen.getByRole('region', { name });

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

  it('sorts by address from the filter menu', async () => {
    renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Sort by Address' }));
    expect(rowLabels()).toEqual(['Bob', 'Carol', '(no label)']);
    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: /Sort by Address ↑/ }));
    expect(rowLabels()).toEqual(['(no label)', 'Carol', 'Bob']);
  });

  it('shows the empty text with no entries', async () => {
    renderWith(<AddressBookPage />, []);
    expect(await screen.findByText('No addresses yet')).toBeTruthy();
  });

  it('adds a send entry', async () => {
    const calls = renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    fireEvent.click(screen.getByRole('button', { name: 'Add Address' }));
    const form = panel('New Sending Address');
    const create = within(form).getByRole('button', { name: 'Create' }) as HTMLButtonElement;
    expect(create.disabled).toBe(true);
    fireEvent.change(within(form).getByLabelText('Address'), { target: { value: ' bcrt1qdave ' } });
    fireEvent.change(within(form).getByLabelText('Label'), { target: { value: 'Dave' } });
    expect(create.disabled).toBe(false);
    fireEvent.click(create);
    expect(await within(form).findByText('Bitwindowd is busy')).toBeTruthy();
    fireEvent.click(within(form).getByRole('button', { name: 'Create' }));
    await waitFor(() => expect(screen.queryByRole('region', { name: 'New Sending Address' })).toBeNull());
    expect(await screen.findByText('Dave')).toBeTruthy();
    expect(calls.map((c) => c.method)).toEqual(['create', 'create']);
    expect(calls[1].request).toMatchObject({ label: 'Dave', address: 'bcrt1qdave', direction: Direction.SEND });
  });

  it('edits a label and deletes an entry from its panel', async () => {
    const calls = renderWith(<AddressBookPage />, book);
    fireEvent.click(await screen.findByText('Carol'));
    fireEvent.click(within(panel('Carol')).getByRole('button', { name: 'Edit Label' }));
    const edit = panel('Edit Label');
    expect((within(edit).getByLabelText('Label') as HTMLInputElement).value).toBe('Carol');
    fireEvent.change(within(edit).getByLabelText('Label'), { target: { value: '' } });
    expect((within(edit).getByRole('button', { name: 'Update' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(within(edit).getByLabelText('Label'), { target: { value: 'Caroline' } });
    fireEvent.click(within(edit).getByRole('button', { name: 'Update' }));
    expect(await within(edit).findByText('Bitwindowd is busy')).toBeTruthy();
    fireEvent.click(within(edit).getByRole('button', { name: 'Update' }));
    expect(await screen.findByText('Caroline')).toBeTruthy();
    expect(calls[1].request).toMatchObject({ id: 1n, label: 'Caroline' });

    fireEvent.click(screen.getByText('Bob'));
    fireEvent.click(within(panel('Bob')).getByRole('button', { name: 'Delete' }));
    const remove = panel('Delete Address');
    expect(within(remove).getByText('Are you sure you want to delete "Bob"?')).toBeTruthy();
    fireEvent.click(within(remove).getByRole('button', { name: 'Back' }));
    fireEvent.click(within(panel('Bob')).getByRole('button', { name: 'Delete' }));
    fireEvent.click(within(panel('Delete Address')).getByRole('button', { name: 'Delete' }));
    expect(await screen.findByText('Bitwindowd is busy')).toBeTruthy();
    fireEvent.click(within(panel('Delete Address')).getByRole('button', { name: 'Delete' }));
    await waitFor(() => expect(screen.queryByText('Bob')).toBeNull());
    expect(calls[3]).toMatchObject({ method: 'delete', request: { id: 2n } });
  });

  it('asks to delete an entry with no label by its address', async () => {
    renderWith(<AddressBookPage />, book);
    fireEvent.click(await screen.findByText('(no label)'));
    fireEvent.click(within(panel('(no label)')).getByRole('button', { name: 'Delete' }));
    expect(screen.getByText('Are you sure you want to delete "bcrt1qnolabel"?')).toBeTruthy();
  });

  it('copies an address from its panel', async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(window, 'isSecureContext', { value: true, configurable: true });
    Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true });
    renderWith(<AddressBookPage />, book);
    fireEvent.click(await screen.findByText('Carol'));
    fireEvent.click(within(panel('Carol')).getByRole('button', { name: 'Copy Address' }));
    expect(writeText).toHaveBeenCalledWith('bcrt1qcarol');
  });

  it('imports a labels file', async () => {
    const calls = renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    const file = new File(['{"type":"addr","ref":"bcrt1qx","label":"X"}\n'], 'labels.jsonl');
    fireEvent.change(screen.getByLabelText('Labels file'), { target: { files: [file] } });
    await screen.findByRole('region', { name: 'Import Labels (BIP329)' });
    const form = panel('Import Labels (BIP329)');
    expect(within(form).getByText('labels.jsonl')).toBeTruthy();
    fireEvent.click(within(form).getByRole('button', { name: 'Import' }));
    expect(await within(form).findByText('Import failed: bitwindowd is busy')).toBeTruthy();
    fireEvent.click(within(form).getByRole('button', { name: 'Import' }));
    expect(await screen.findByText('Imported 3 labels, skipped 3')).toBeTruthy();
    expect(calls[1].request).toMatchObject({ jsonl: '{"type":"addr","ref":"bcrt1qx","label":"X"}\n' });
  });

  it('says when there are no labels to export', async () => {
    renderWith(<AddressBookPage />, book);
    await screen.findByText('Carol');
    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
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
    fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Export' }));
    await waitFor(() => expect(click).toHaveBeenCalled());
    expect((click.mock.contexts[0] as HTMLAnchorElement).download).toMatch(
      /^bitwindow-labels-\d{4}-\d{2}-\d{2}\.jsonl$/,
    );
    expect(await createObjectURL.mock.calls[0][0].text()).toBe('{"type":"addr"}\n');
  });
});

describe('SaveToBookPanel', () => {
  it('saves the address as a send entry', async () => {
    const onClose = vi.fn();
    const calls = renderWith(<SaveToBookPanel address="bcrt1qnew" onClose={onClose} />, []);
    const form = panel('Save to Address Book');
    expect(within(form).getByText('bcrt1qnew')).toBeTruthy();
    expect((within(form).getByRole('button', { name: 'Save' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(within(form).getByLabelText('Label'), { target: { value: 'New' } });
    fireEvent.click(within(form).getByRole('button', { name: 'Save' }));
    expect(await within(form).findByText('Failed to save address: bitwindowd is busy')).toBeTruthy();
    fireEvent.click(within(form).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(onClose).toHaveBeenCalled());
    expect(calls[1].request).toMatchObject({ label: 'New', address: 'bcrt1qnew', direction: Direction.SEND });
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
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    expect(await within(dialog).findByText('Failed to save address: bitwindowd is busy')).toBeTruthy();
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
