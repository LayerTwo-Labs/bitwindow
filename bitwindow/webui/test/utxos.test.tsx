import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ConsolidationProvider } from '@/components/consolidation-store';
import { UtxosPage } from '@/components/utxos';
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
  failFirst = false,
  labels: Labels = {},
  denials: { output: string; denialInfo: ReturnType<typeof denial> }[] = [],
) {
  const state = { frozen, own: { ...labels.own } };
  const labelWrites: { outpoint: string; label?: string }[] = [];
  const sets: { outpoints: string[] }[] = [];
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
      setFrozenCoins: (req) => {
        sets.push({ outpoints: req.outpoints.map((o) => `${o.txid}:${o.vout}`) });
        if (failFirst && sets.length === 1) {
          throw new ConnectError('wallet is locked', Code.FailedPrecondition);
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
      setUTXOMetadata: (req) => {
        labelWrites.push({ outpoint: req.outpoint, label: req.label });
        if (failFirst && labelWrites.length === 1) {
          throw new ConnectError('wallet is locked', Code.FailedPrecondition);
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

const rows = () => within(screen.getByRole('list', { name: 'Your UTXOs' })).getAllByRole('listitem');
const open = (row: HTMLElement) => fireEvent.click(within(row).getByRole('button'));
const row = (text: string) => {
  const found = rows().find((r) => r.textContent?.includes(text));
  if (!found) {
    throw new Error(`no row with ${text}`);
  }
  return found;
};
const panelOf = async (title: string) => (await screen.findByRole('region', { name: title })) as HTMLElement;
const filter = (name: string) => {
  fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
  fireEvent.click(screen.getByRole('menuitem', { name }));
};
const search = (text: string) => {
  if (!screen.queryByPlaceholderText('Search output, address, label')) {
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
  }
  fireEvent.change(screen.getByPlaceholderText('Search output, address, label'), { target: { value: text } });
};
const shownValue = (panel: HTMLElement, label: string) => within(panel).getByText(label).nextSibling?.textContent;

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
    expect(rows()[0].textContent).toContain('Frozen');

    filter('Sort by Amount');
    expect(rows().map((r) => r.textContent?.includes('0.0000,2000'))).toEqual([true, false, false]);
    filter('Sort by Amount ↑');
    expect(rows()[0].textContent).toContain('2.0000,0000');

    filter('Hide Frozen (1)');
    expect(rows()).toHaveLength(2);
    fireEvent.click(screen.getByRole('button', { name: 'Clear No Frozen' }));
    expect(rows()).toHaveLength(3);

    search('FIRST');
    expect(rows()).toHaveLength(1);
    search('nothing');
    expect(screen.getByText('No UTXOs match')).toBeTruthy();
  });

  it('freezes a coin after a failed try', async () => {
    const sets = setup(coins, [outpoint(txC, 2)], true);
    await waitFor(() => expect(rows()).toHaveLength(3));
    open(row('first'));
    const panel = await panelOf('first');
    fireEvent.click(within(panel).getByRole('button', { name: 'Freeze UTXO' }));
    expect(await within(panel).findByText('BitWindow could not freeze the coin: wallet is locked')).toBeTruthy();

    fireEvent.click(within(panel).getByRole('button', { name: 'Freeze UTXO' }));
    await waitFor(() => expect(within(panel).getByRole('button', { name: 'Unfreeze UTXO' })).toBeTruthy());
    expect(sets.at(-1)).toEqual({ outpoints: [`${txC}:2`, `${txA}:0`] });
    expect((within(panel).getByRole('button', { name: 'Send This UTXO' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('unfreezes a frozen coin and sends a free coin', async () => {
    const sets = setup(coins, [outpoint(txC, 2)]);
    await waitFor(() => expect(rows()).toHaveLength(3));
    open(row('Frozen'));
    const panel = await panelOf('No label');
    fireEvent.click(within(panel).getByRole('button', { name: 'Unfreeze UTXO' }));
    await waitFor(() => expect(within(panel).getByRole('button', { name: 'Freeze UTXO' })).toBeTruthy());
    expect(sets.at(-1)?.outpoints).toEqual([]);

    open(row('Book name'));
    fireEvent.click(within(await panelOf('Book name')).getByRole('button', { name: 'Send This UTXO' }));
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

  it('shows the deniability of a coin in the panel', async () => {
    setup(coins, [], false, {}, [{ output: `${txB.toUpperCase()}:1`, denialInfo: denial(1, 3) }]);
    await waitFor(() => expect(rows()).toHaveLength(3));
    open(row('Book name'));
    const panel = await panelOf('Book name');
    expect(within(panel).getByText('Privacy')).toBeTruthy();
    expect(shownValue(panel, 'Deniability')).toBe('Active (1/3)');
  });

  it('opens Deny in place of the panel of a coin with no denial, and goes back', async () => {
    setup(coins, [outpoint(txC, 2)], false, {}, [{ output: `${txB}:1`, denialInfo: denial(1, 3) }]);
    await waitFor(() => expect(rows()).toHaveLength(3));
    open(row('Book name'));
    expect(within(await panelOf('Book name')).queryByText('Deny')).toBeNull();
    open(row('Frozen'));
    expect(within(await panelOf('No label')).queryByRole('button', { name: 'Deny' })).toBeNull();
    expect(within(await panelOf('No label')).getByText('Deny')).toBeTruthy();

    open(row('first'));
    fireEvent.click(within(await panelOf('first')).getByRole('button', { name: 'Deny' }));
    const deny = await panelOf('Deny');
    expect(within(deny).getByText('0.0005,0000 ECX')).toBeTruthy();
    expect(within(deny).getByRole('button', { name: 'Start' })).toBeTruthy();
    fireEvent.click(within(deny).getByRole('button', { name: 'Back' }));
    expect(await panelOf('first')).toBeTruthy();
    expect(screen.queryByRole('region', { name: 'Deny' })).toBeNull();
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
    setup(coins, [], false, {
      own: { [`${txC}:2`]: 'Cold storage' },
      drafts: [{ id: 'abcd99', label: '', inputs: [`${txB}:1`] }],
    });
    await waitFor(() =>
      expect(rows().map((r) => r.textContent)).toEqual([
        expect.stringContaining('Cold storage'),
        expect.stringContaining('Book name'),
        expect.stringContaining('node'),
      ]),
    );
    search('book');
    expect(rows()).toHaveLength(1);
    open(rows()[0]);
    const panel = await panelOf('Book name');
    expect(shownValue(panel, 'Locked By')).toBe('Transaction abcd');
    expect((within(panel).getByLabelText('Label') as HTMLInputElement).value).toBe('Book name');
  });

  it('edits the label of a coin after a failed try', async () => {
    const calls = setup(coins, [], true);
    await waitFor(() => expect(rows()).toHaveLength(3));
    open(row('node'));
    const panel = await panelOf('node');
    await waitFor(() => expect((within(panel).getByLabelText('Label') as HTMLInputElement).value).toBe('node'));
    fireEvent.change(within(panel).getByLabelText('Label'), { target: { value: 'Exchange deposit' } });
    fireEvent.click(within(panel).getByRole('button', { name: 'Save' }));
    expect(await within(panel).findByText('BitWindow could not save the label: wallet is locked')).toBeTruthy();
    fireEvent.click(within(panel).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(row('Exchange deposit')).toBeTruthy());
    expect(calls.labelWrites.map((w) => [w.outpoint, w.label])).toEqual([
      [`${txA}:0`, 'Exchange deposit'],
      [`${txA}:0`, 'Exchange deposit'],
    ]);
  });

  it('offers no label field while the labels cannot be read', async () => {
    setup(coins, [], false, { fail: true });
    expect(await screen.findByText(/bitwindowd is down/i, undefined, { timeout: 5_000 })).toBeTruthy();
    open(row('node'));
    const panel = await panelOf('node');
    expect(within(panel).queryByLabelText('Label')).toBeNull();
    expect(within(panel).getByRole('button', { name: 'Freeze UTXO' })).toBeTruthy();
  }, 10_000);
});
