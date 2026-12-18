import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { type QueryClient, useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { historyAddressText, L1Overview } from '@/components/l1-overview';
import { walletPasswordHeader } from '@/components/wallet-password';
import { AddressBookEntrySchema, BitwindowdService, Direction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  TransactionEntrySchema,
  UnspentOutputSchema,
  WalletManagerService,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { PsbtDraftSchema } from '@/gen/walletpsbt/v1/walletpsbt_pb';
import { groupTransactions } from '@/lib/l1';
import {
  coinLabel,
  draftName,
  labelsByAddress,
  lockingDraftName,
  noteMenuLabel,
  withNotesAndLabels,
} from '@/lib/labels';
import { RpcProvider } from '@/lib/rpc';
import { notesAndBook } from './label-services';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const txA = 'a'.repeat(64);
const txB = 'b'.repeat(64);

const book = (label: string, address: string, direction: Direction) =>
  create(AddressBookEntrySchema, { id: BigInt(label.length), label, address, direction });

function entry(txid: string, address: string, amountSats: bigint, label = '') {
  return create(TransactionEntrySchema, {
    txid,
    category: 'receive',
    address,
    amountSats,
    label,
    confirmations: 2,
    time: 100n,
  });
}

describe('labels logic', () => {
  it('takes the first book label of each address', () => {
    const labels = labelsByAddress([
      book('', 'x', Direction.SEND),
      book('Shop', 'x', Direction.SEND),
      book('Again', 'x', Direction.RECEIVE),
      book('Savings', 'y', Direction.RECEIVE),
    ]);
    expect([...labels]).toEqual([
      ['x', 'Shop'],
      ['y', 'Savings'],
    ]);
  });

  it('puts notes and book labels on the history and keeps a node label', () => {
    const txs = groupTransactions([entry(txA, 'x', 5n, 'node'), entry(txB, 'z', 7n, 'node')]);
    const out = withNotesAndLabels(txs, new Map([[txA, 'Rent']]), new Map([['x', 'Shop']]));
    const byId = new Map(out.map((tx) => [tx.txid, tx]));
    expect(byId.get(txA)).toMatchObject({ note: 'Rent', label: 'Shop' });
    expect(byId.get(txB)).toMatchObject({ note: '', label: 'node' });
    expect(byId.get(txB)).toBe(txs.find((tx) => tx.txid === txB));
  });

  it('writes the address cell with the label', () => {
    const [tx] = groupTransactions([entry(txA, 'bcrt1qabcdefghijklmnop', 5n)]);
    expect(historyAddressText(tx)).toBe('bcrt1qabcd…mnop');
    expect(historyAddressText({ ...tx, label: 'Shop' })).toBe('bcrt1qabcd…mnop (Shop)');
    expect(historyAddressText({ ...tx, address: '' })).toBe('');
  });

  it('labels a coin from its own label, then its address, then the node', () => {
    const coin = create(UnspentOutputSchema, { txid: txA, vout: 1, address: 'x', label: 'node' });
    expect(coinLabel(coin, new Map([[`${txA}:1`, 'own']]), new Map([['x', 'book']]))).toBe('own');
    expect(coinLabel(coin, new Map(), new Map([['x', 'book']]))).toBe('book');
    expect(coinLabel(coin, new Map(), new Map())).toBe('node');
  });

  it('names the saved transaction that locks a coin', () => {
    const drafts = [
      create(PsbtDraftSchema, { id: 'abcd1234', inputs: [`${txA}:0`] }),
      create(PsbtDraftSchema, { id: 'ffff', label: 'Rent', inputs: [`${txB.toUpperCase()}:1`] }),
      create(PsbtDraftSchema, { id: 'eeee', label: 'Sent', txid: 'c'.repeat(64), inputs: [`${txA}:2`] }),
    ];
    expect(draftName(drafts[0])).toBe('Transaction abcd');
    expect(lockingDraftName(drafts, `${txA}:0`)).toBe('Transaction abcd');
    expect(lockingDraftName(drafts, `${txB}:1`)).toBe('Rent');
    expect(lockingDraftName(drafts, `${txA}:2`)).toBeNull();
    expect(noteMenuLabel('')).toBe('Add Note');
    expect(noteMenuLabel('x')).toBe('Update Note');
  });
});

function ClientRef({ into }: { into: { client: QueryClient | null } }) {
  into.client = useQueryClient();
  return null;
}

function setup(notes: { txid: string; note: string }[], notesFail = false) {
  const state = { notes: [...notes], active: 'w1' };
  const query: { client: QueryClient | null } = { client: null };
  const writes: { txid: string; note: string; walletId: string; header: string | null }[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      listTransactions: () => ({
        transactions: [entry(txA, 'bcrt1qshopaddress00', 5_000n), entry(txB, 'bcrt1qother000000', 7_000n)],
      }),
      listWallets: () => ({ wallets: [{ id: 'w1' }, { id: 'w2' }], activeWalletId: state.active }),
      listUnspent: () => ({ utxos: [] }),
      getSidechainDepositTotals: () => ({}),
      getTransactionDetails: () => ({}),
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    service(BitwindowdService, {
      ...notesAndBook([], [book('Shop', 'bcrt1qshopaddress00', Direction.SEND)]),
      listTransactionNotes: () => {
        if (notesFail) {
          throw new ConnectError('bitwindowd is down', Code.Unavailable);
        }
        return { notes: state.notes };
      },
      setTransactionNote: (req, ctx) => {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        writes.push({ txid: req.txid, note: req.note, walletId: req.walletId, header });
        if (header !== btoa('pass')) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        state.notes = [...state.notes.filter((n) => n.txid !== req.txid), { txid: req.txid, note: req.note }];
        return {};
      },
    });
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <L1Overview />
      <ClientRef into={query} />
    </RpcProvider>,
  );
  const switchWallet = async (id: string) => {
    state.active = id;
    await query.client?.invalidateQueries();
  };
  return Object.assign(writes, { switchWallet });
}

const rows = () => screen.getAllByRole('row').slice(1);

describe('L1Overview notes and labels', () => {
  it('shows notes and book labels in the list and the panel, and searches them', async () => {
    setup([{ txid: txB, note: 'Salary' }]);
    await waitFor(() => expect(rows().map((r) => r.textContent?.includes('Salary'))).toContain(true));
    const shop = rows().find((r) => r.textContent?.includes('(Shop)')) as HTMLElement;
    expect(shop.textContent).toContain('Received');

    fireEvent.change(screen.getByLabelText('Search transactions'), { target: { value: 'salary' } });
    expect(rows()).toHaveLength(1);
    fireEvent.change(screen.getByLabelText('Search transactions'), { target: { value: 'SHOP' } });
    expect(rows()).toHaveLength(1);
    fireEvent.click(rows()[0]);
    const panel = (await screen.findByRole('heading', { name: 'Received' })).closest('section') as HTMLElement;
    expect(within(panel).getByText('Address label')).toBeTruthy();
    expect(within(panel).getByText('Shop')).toBeTruthy();
  });

  it('adds a note with the wallet password and edits it', async () => {
    const writes = setup([]);
    await waitFor(() => expect(rows()).toHaveLength(2));
    const row = rows().find((r) => r.textContent?.includes('(Shop)')) as HTMLElement;
    fireEvent.click(within(row).getByRole('button', { name: 'Transaction menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Add Note' }));
    let dialog = screen.getByRole('dialog', { name: 'Add Note' });
    expect(within(dialog).getByText("Set a note and click Save when you're done")).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Note'), { target: { value: 'Coffee beans' } });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    expect(await within(dialog).findByText('Failed to save the note: wrong wallet password')).toBeTruthy();

    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(writes.map((w) => [w.txid, w.note, w.walletId, w.header])).toEqual([
      [txA, 'Coffee beans', 'w1', btoa('nope')],
      [txA, 'Coffee beans', 'w1', btoa('pass')],
    ]);

    fireEvent.click(await screen.findByText('Coffee beans'));
    const panel = (await screen.findByRole('heading', { name: 'Coffee beans' })).closest('section') as HTMLElement;
    expect(within(panel).getAllByText('Note')).toHaveLength(2);
    fireEvent.click(within(panel).getByRole('button', { name: 'Transaction menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Update Note' }));
    dialog = screen.getByRole('dialog', { name: 'Edit Note' });
    expect((within(dialog).getByLabelText('Note') as HTMLInputElement).value).toBe('Coffee beans');
    expect(within(dialog).getByText("Update the note and click Save when you're done")).toBeTruthy();
  });

  it('saves the note to the wallet that opened the editor', async () => {
    const writes = setup([]);
    await waitFor(() => expect(rows()).toHaveLength(2));
    const row = rows().find((r) => r.textContent?.includes('(Shop)')) as HTMLElement;
    fireEvent.click(within(row).getByRole('button', { name: 'Transaction menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Add Note' }));
    const dialog = screen.getByRole('dialog', { name: 'Add Note' });
    fireEvent.change(within(dialog).getByLabelText('Note'), { target: { value: 'Coffee beans' } });
    await writes.switchWallet('w2');
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(writes).toHaveLength(1));
    expect(writes[0].walletId).toBe('w1');
  });

  it('keeps the history when the notes cannot be read', async () => {
    setup([], true);
    expect(
      await screen.findByText(/^Could not read the notes and labels: .*bitwindowd is down/, undefined, {
        timeout: 5_000,
      }),
    ).toBeTruthy();
    expect(rows()).toHaveLength(2);
  }, 10_000);
});
