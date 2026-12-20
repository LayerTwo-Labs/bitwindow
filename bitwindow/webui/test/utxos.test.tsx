import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ConsolidationProvider } from '@/components/consolidation-store';
import { UtxosPage } from '@/components/utxos';
import { walletPasswordHeader } from '@/components/wallet-password';
import { AddressBookEntrySchema, BitwindowdService, DenialInfoSchema, Direction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { ConsolidationService } from '@/gen/consolidation/v1/consolidation_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import {
  type FrozenOutpoint,
  FrozenOutpointSchema,
  type UnspentOutput,
  UnspentOutputSchema,
  WalletManagerService,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { WalletPsbtService } from '@/gen/walletpsbt/v1/walletpsbt_pb';
import { RpcProvider } from '@/lib/rpc';
import {
  coinHolds,
  parseOutpoints,
  payFromLabel,
  sortUtxos,
  utxoBuckets,
  utxoStatus,
  utxoStatusDetail,
  withFrozen,
} from '@/lib/utxos';
import { notesAndBook } from './label-services';

const push = vi.fn();
vi.mock('next/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn() }),
  usePathname: () => '/utxos',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  push.mockReset();
});

const txA = 'a'.repeat(64);
const txB = 'b'.repeat(64);
const txC = 'c'.repeat(64);

function utxo(
  txid: string,
  vout: number,
  sats: bigint,
  extra: Omit<MessageInitShape<typeof UnspentOutputSchema>, '$typeName'> = {},
): UnspentOutput {
  return create(UnspentOutputSchema, {
    txid,
    vout,
    amountSats: sats,
    confirmations: 6,
    address: `bcrt1q${txid.slice(0, 10)}${vout}`,
    receivedAt: timestampFromDate(new Date(2026, 11, 1 + vout)),
    ...extra,
  });
}

const outpoint = (txid: string, vout: number): FrozenOutpoint => create(FrozenOutpointSchema, { txid, vout });

describe('utxo logic', () => {
  const coins = [utxo(txA, 0, 50_000n), utxo(txB, 1, 200_000_000n, { label: 'cold' }), utxo(txC, 2, 2_000n)];

  it('names the hold of a coin', () => {
    const holds = coinHolds([outpoint(txA.toUpperCase(), 0)], [outpoint(txB, 1)]);
    expect(utxoStatus(coins[0], holds)).toBe('Frozen');
    expect(utxoStatus(coins[1], holds)).toBe('Locked');
    expect(utxoStatus(coins[2], holds)).toBe('Spendable');
    expect(utxoStatus(utxo(txC, 3, 1n, { confirmations: 0 }), holds)).toBe('Pending');
  });

  it('writes the status detail as Flutter does', () => {
    expect(utxoStatusDetail(utxo(txA, 0, 1n, { confirmations: 0, isChange: true }))).toBe('Change, 0 conf.');
    expect(utxoStatusDetail(utxo(txA, 0, 1n, { confirmations: 0 }))).toBe('0 conf.');
    expect(utxoStatusDetail(utxo(txA, 0, 1n, { splittable: true }))).toBe('Split: yes');
    expect(utxoStatusDetail(utxo(txA, 0, 1n))).toBe('');
    expect(utxoStatusDetail(utxo(txA, 0, 1n, { splittable: true }), 'Paused (1/3)')).toBe('Deniability Paused (1/3)');
    expect(utxoStatusDetail(utxo(txA, 0, 1n, { confirmations: 0 }), 'Paused (1/3)')).toBe('0 conf.');
  });

  it('adds and removes one coin and keeps the others', () => {
    const frozen = [outpoint(txA, 0), outpoint(txB, 1)];
    expect(withFrozen(frozen, `${txA}:0`, false)).toEqual([{ txid: txB, vout: 1 }]);
    expect(withFrozen(frozen, `${txA}:0`, true)).toEqual([
      { txid: txB, vout: 1 },
      { txid: txA, vout: 0 },
    ]);
    expect(withFrozen(frozen, `${txC}:7`, false)).toEqual([
      { txid: txA, vout: 0 },
      { txid: txB, vout: 1 },
    ]);
    expect(withFrozen(frozen, `${txC}:7`, true)).toEqual([
      { txid: txA, vout: 0 },
      { txid: txB, vout: 1 },
      { txid: txC, vout: 7 },
    ]);
  });

  it('sorts on each column both ways', () => {
    const holds = coinHolds([outpoint(txC, 2)], []);
    const order = (list: UnspentOutput[]) => list.map((u) => u.vout);
    expect(order(sortUtxos(coins, 'value', true, holds))).toEqual([2, 0, 1]);
    expect(order(sortUtxos(coins, 'value', false, holds))).toEqual([1, 0, 2]);
    expect(order(sortUtxos(coins, 'date', true, holds))).toEqual([0, 1, 2]);
    expect(order(sortUtxos(coins, 'frozen', false, holds))[0]).toBe(2);
    expect(order(sortUtxos(coins, 'label', false, holds))[0]).toBe(1);
  });

  it('puts the coins in six buckets', () => {
    const buckets = utxoBuckets(coins);
    expect(buckets.map((b) => b.count)).toEqual([2, 0, 0, 0, 1, 0]);
    expect(buckets[0].outpoints).toEqual([`${txA}:0`, `${txC}:2`]);
  });

  it('reads an outpoint list and labels the pay from line', () => {
    expect(parseOutpoints(`${txA.toUpperCase()}:0, bad, ${txB}:x,${txB}:1`)).toEqual([
      { txid: txA, vout: 0 },
      { txid: txB, vout: 1 },
    ]);
    expect(payFromLabel([], 'ECX', 'Largest First')).toBe('Largest First');
    expect(payFromLabel([coins[0], coins[2]], 'ECX', 'Largest First')).toBe('2 UTXOs · 0.0005,2000 ECX');
  });
});

type Labels = {
  own?: Record<string, string>;
  drafts?: { id: string; label: string; inputs: string[] }[];
  fail?: boolean;
};

const walletId = 'w';

function setup(
  utxos: UnspentOutput[],
  frozen: FrozenOutpoint[] = [],
  password = 'pass',
  labels: Labels = {},
  denials: { output: string; denialInfo: ReturnType<typeof denial> }[] = [],
) {
  const state = { frozen, own: { ...labels.own } };
  const labelWrites: { outpoint: string; label?: string; header: string | null }[] = [];
  const sets: { outpoints: string[]; header: string | null }[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      listUnspent: () => ({ utxos }),
      listFrozenCoins: () => ({
        frozen: state.frozen,
        drafts: (labels.drafts ?? []).flatMap((d) =>
          d.inputs.map((i) => outpoint(i.split(':')[0], Number(i.split(':')[1]))),
        ),
      }),
      listWallets: () => ({ wallets: [{ id: walletId }], activeWalletId: walletId }),
      setFrozenCoins: (req, ctx) => {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        sets.push({ outpoints: req.outpoints.map((o) => `${o.txid}:${o.vout}`), header });
        if (header !== btoa(password)) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        state.frozen = req.outpoints;
        return {};
      },
    });
    service(ConsolidationService, { listRuns: () => ({ runs: [] }) });
    const named = create(AddressBookEntrySchema, {
      id: 1n,
      label: 'Book name',
      address: utxos[1]?.address ?? '',
      direction: Direction.RECEIVE,
    });
    service(BitwindowdService, notesAndBook([], [named]));
    service(WalletPsbtService, { listDrafts: () => ({ drafts: labels.drafts ?? [] }) });
    service(WalletService, {
      listUnspent: (req) => {
        expect(req.walletId).toBe(walletId);
        return { utxos: denials };
      },
      getUTXOMetadata: () => {
        if (labels.fail) {
          throw new ConnectError('bitwindowd is down', Code.Unavailable);
        }
        return {
          metadata: Object.fromEntries(Object.entries(state.own).map(([o, label]) => [o, { outpoint: o, label }])),
        };
      },
      setUTXOMetadata: (req, ctx) => {
        const header = ctx.requestHeader.get(walletPasswordHeader);
        labelWrites.push({ outpoint: req.outpoint, label: req.label, header });
        if (header !== btoa(password)) {
          throw new ConnectError('wrong wallet password', Code.PermissionDenied);
        }
        state.own[req.outpoint] = req.label ?? '';
        return {};
      },
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <ConsolidationProvider>
        <UtxosPage />
      </ConsolidationProvider>
    </RpcProvider>,
  );
  return Object.assign(sets, { labelWrites });
}

const rows = () => screen.getAllByRole('row').slice(1);

const denial = (hopsCompleted: number, numHops: number) =>
  create(DenialInfoSchema, {
    id: 4n,
    numHops,
    hopsCompleted,
    nextExecutionTime: timestampFromDate(new Date(Date.now() + 60_000)),
  });

describe('UtxosPage', () => {
  const coins = [utxo(txA, 0, 50_000n, { label: 'first' }), utxo(txB, 1, 200_000_000n), utxo(txC, 2, 2_000n)];

  it('lists, searches, sorts and hides frozen coins', async () => {
    setup(coins, [outpoint(txC, 2)]);
    await waitFor(() => expect(rows()).toHaveLength(3));
    expect(screen.getByText('Hide frozen (1)')).toBeTruthy();
    expect(rows()[2].textContent).toContain('Frozen');

    fireEvent.click(screen.getByRole('button', { name: 'Amount' }));
    expect(rows().map((r) => r.textContent?.includes('0.0000,2000'))).toEqual([true, false, false]);
    fireEvent.click(screen.getByRole('button', { name: 'Amount' }));
    expect(rows()[0].textContent).toContain('2.0000,0000');

    fireEvent.click(screen.getByLabelText('Hide frozen (1)'));
    expect(rows()).toHaveLength(2);

    fireEvent.change(screen.getByLabelText('Search UTXOs'), { target: { value: 'FIRST' } });
    expect(rows()).toHaveLength(1);
    fireEvent.change(screen.getByLabelText('Search UTXOs'), { target: { value: 'nothing' } });
    expect(screen.getByText('No UTXOs match')).toBeTruthy();
  });

  it('freezes a coin with the wallet password and shows a wrong password', async () => {
    const sets = setup(coins, [outpoint(txC, 2)]);
    await waitFor(() => expect(rows()).toHaveLength(3));
    fireEvent.click(rows()[0]);
    const panel = (await screen.findByRole('heading', { name: 'first' })).closest('section') as HTMLElement;
    fireEvent.click(within(panel).getByRole('button', { name: 'UTXO menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Freeze UTXO' }));

    const dialog = screen.getByRole('dialog', { name: 'Freeze UTXO' });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Freeze UTXO' }));
    expect(await within(dialog).findByText('BitWindow could not freeze the coin: wrong wallet password')).toBeTruthy();

    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Freeze UTXO' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(sets.at(-1)).toEqual({ outpoints: [`${txC}:2`, `${txA}:0`], header: btoa('pass') });
    await waitFor(() => expect(screen.getByText('Hide frozen (2)')).toBeTruthy());
    expect((screen.getByRole('button', { name: 'Send this UTXO' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('unfreezes a frozen coin and sends a free coin', async () => {
    const sets = setup(coins, [outpoint(txC, 2)]);
    await waitFor(() => expect(rows()).toHaveLength(3));
    fireEvent.click(within(rows()[2]).getByRole('button', { name: 'UTXO menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Unfreeze UTXO' }));
    const dialog = screen.getByRole('dialog', { name: 'Unfreeze UTXO' });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Unfreeze UTXO' }));
    await waitFor(() => expect(screen.getByText('Hide frozen (0)')).toBeTruthy());
    expect(sets.at(-1)?.outpoints).toEqual([]);

    fireEvent.click(rows()[1]);
    fireEvent.click(await screen.findByRole('button', { name: 'Send this UTXO' }));
    expect(push).toHaveBeenCalledWith(`/send?coins=${txB}:1`);
  });

  it('opens Consolidate when many coins are small', async () => {
    setup(coins);
    fireEvent.click(await screen.findByRole('button', { name: 'Consolidate Small UTXOs' }));
    expect(push).toHaveBeenCalledWith('/consolidate');
    cleanup();
    setup([coins[0], coins[1]]);
    await waitFor(() => expect(rows()).toHaveLength(2));
    expect(screen.queryByRole('button', { name: 'Consolidate Small UTXOs' })).toBeNull();
  });

  it('shows the deniability of a coin in the row and the panel', async () => {
    setup(coins, [], 'pass', {}, [{ output: `${txB.toUpperCase()}:1`, denialInfo: denial(1, 3) }]);
    await waitFor(() => expect(rows()).toHaveLength(3));
    expect(rows()[1].textContent).toContain('Deniability Active (1/3)');
    fireEvent.click(rows()[1]);
    const panel = (await screen.findByRole('heading', { name: 'Book name' })).closest('section') as HTMLElement;
    expect(within(panel).getByText('Privacy')).toBeTruthy();
    expect(within(panel).getByText('Deniability').nextSibling?.textContent).toBe('Active (1/3)');
  });

  it('opens the bucket menu of a bar', async () => {
    setup(coins, [outpoint(txC, 2)]);
    fireEvent.click(await screen.findByRole('button', { name: '< 0.001: 2 UTXOs' }));
    expect(screen.getAllByRole('menuitem').map((m) => m.textContent)).toEqual(['Send This UTXO']);
    fireEvent.click(screen.getByRole('menuitem', { name: 'Send This UTXO' }));
    expect(push).toHaveBeenCalledWith(`/send?coins=${txA}:0`);

    fireEvent.click(screen.getByRole('button', { name: '1–10: 1 UTXO' }));
    expect(screen.getAllByRole('menuitem').map((m) => m.textContent)).toEqual([
      'Freeze UTXO',
      'Show Transaction',
      'Send This UTXO',
    ]);
    fireEvent.click(screen.getByRole('menuitem', { name: 'Show Transaction' }));
    expect(push).toHaveBeenCalledWith(`/wallet?tx=${txB}`);
  });
});

describe('UtxosPage labels', () => {
  const coins = [utxo(txA, 0, 50_000n, { label: 'node' }), utxo(txB, 1, 200_000_000n), utxo(txC, 2, 2_000n)];

  it('shows own, book and node labels and the saved transaction that locks a coin', async () => {
    setup(coins, [], 'pass', {
      own: { [`${txC}:2`]: 'Cold storage' },
      drafts: [{ id: 'abcd99', label: '', inputs: [`${txB}:1`] }],
    });
    await waitFor(() =>
      expect(rows().map((r) => r.textContent)).toEqual([
        expect.stringContaining('node'),
        expect.stringContaining('Book name'),
        expect.stringContaining('Cold storage'),
      ]),
    );
    fireEvent.change(screen.getByLabelText('Search UTXOs'), { target: { value: 'book' } });
    expect(rows()).toHaveLength(1);
    fireEvent.click(rows()[0]);
    const panel = (await screen.findByRole('heading', { name: 'Book name' })).closest('section') as HTMLElement;
    expect(within(panel).getByText('Locked by').nextSibling?.textContent).toBe('Transaction abcd');
    expect(within(panel).getByText('Label').nextSibling?.textContent).toBe('Book name');
  });

  it('edits the label of a coin with the wallet password', async () => {
    const calls = setup(coins);
    await waitFor(() => expect(rows()).toHaveLength(3));
    fireEvent.click(within(rows()[0]).getByRole('button', { name: 'UTXO menu' }));
    expect(screen.getAllByRole('menuitem').map((m) => m.textContent)).toEqual([
      'Freeze UTXO',
      'Edit Label',
      'Show Details',
    ]);
    fireEvent.click(screen.getByRole('menuitem', { name: 'Edit Label' }));
    const dialog = screen.getByRole('dialog', { name: 'Edit UTXO Label' });
    expect(within(dialog).getByText('Add a label to help identify this UTXO')).toBeTruthy();
    expect((within(dialog).getByLabelText('Label') as HTMLInputElement).value).toBe('node');
    fireEvent.change(within(dialog).getByLabelText('Label'), { target: { value: 'Exchange deposit' } });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    expect(await within(dialog).findByText('BitWindow could not save the label: wrong wallet password')).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.labelWrites.map((w) => [w.outpoint, w.label, w.header])).toEqual([
      [`${txA}:0`, 'Exchange deposit', btoa('nope')],
      [`${txA}:0`, 'Exchange deposit', btoa('pass')],
    ]);
    await waitFor(() => expect(rows()[0].textContent).toContain('Exchange deposit'));
  });

  it('offers no Edit Label while the labels cannot be read', async () => {
    setup(coins, [], 'pass', { fail: true });
    expect(await screen.findByText(/bitwindowd is down/, undefined, { timeout: 5_000 })).toBeTruthy();
    fireEvent.click(within(rows()[0]).getByRole('button', { name: 'UTXO menu' }));
    expect(screen.getAllByRole('menuitem').map((m) => m.textContent)).toEqual(['Freeze UTXO', 'Show Details']);
  }, 10_000);
});
