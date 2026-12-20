import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ConsolidatePage } from '@/components/consolidate';
import { ConsolidationProvider } from '@/components/consolidation-store';
import { walletPasswordHeader } from '@/components/wallet-password';
import { ConsolidationService, type Run, RunSchema, RunStatus } from '@/gen/consolidation/v1/consolidation_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import {
  type TransactionEntry,
  TransactionEntrySchema,
  UnspentOutputSchema,
  WalletManagerService,
} from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('next/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn() }),
  usePathname: () => '/consolidate',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  push.mockReset();
  vi.restoreAllMocks();
});

const sentTxid = 'f'.repeat(64);

const coin = (id: string, sats: bigint) =>
  create(UnspentOutputSchema, {
    txid: id.repeat(64),
    vout: 0,
    amountSats: sats,
    address: `bcrt1q6njrk7dd474vdmp3lrewjy9e52tny879g56ky${id}`,
    inputWeightUnits: 272,
    safe: true,
    confirmations: 6,
  });

const coins = [coin('a', 50_000n), coin('b', 60_000n), coin('c', 70_000n), coin('d', 200_000_000n)];

function setup({ watchOnly = false } = {}) {
  const state = { runs: [] as Run[], history: [] as TransactionEntry[], sends: [] as string[] };
  const check = (header: string | null) => {
    if (header !== btoa('pass')) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
  };
  const transport = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      listWallets: () => ({ activeWalletId: 'w1', wallets: [{ id: 'w1', name: 'Main', watchOnly }] }),
      listUnspent: () => ({ utxos: coins }),
      listFrozenCoins: () => ({ frozen: [], drafts: [] }),
      listTransactions: () => ({ transactions: state.history }),
      getNewAddress: (req) => {
        expect(req.fresh).toBe(true);
        return { address: 'bcrt1qdest' };
      },
      sendTransaction: (req, ctx) => {
        check(ctx.requestHeader.get(walletPasswordHeader));
        state.sends.push(
          `${Object.entries(req.destinations).join()} rate=${req.feeRateSatPerVbyte} sub=${req.subtractFeeFromAmount} in=${req.requiredInputs.length}`,
        );
        return { txid: sentTxid };
      },
      getTransactionDetails: (req) => ({
        txid: req.txid,
        vsizeVbytes: 180,
        outputs: [{ address: 'bcrt1qdest', valueSats: 179_820n, isMine: true }],
      }),
    });
    service(ConsolidationService, {
      listRuns: () => ({ runs: state.runs }),
      replaceRuns: (req, ctx) => {
        check(ctx.requestHeader.get(walletPasswordHeader));
        state.runs = req.runs.map((r, i) => create(RunSchema, { ...r, id: `r${i}` }));
        return { ids: state.runs.map((r) => r.id) };
      },
      saveRun: (req, ctx) => {
        check(ctx.requestHeader.get(walletPasswordHeader));
        state.runs = state.runs.map((r) => (r.id === req.run?.id ? (req.run as Run) : r));
        return {};
      },
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
  });
  render(
    <RpcProvider transport={transport} bitwindowdTransport={transport}>
      <ConsolidationProvider>
        <ConsolidatePage />
      </ConsolidationProvider>
    </RpcProvider>,
  );
  return state;
}

const consolidateButton = () => screen.getByRole('button', { name: /^Consolidate \d+ coins$/ });

describe('ConsolidatePage', () => {
  it('blocks a watch-only wallet', async () => {
    setup({ watchOnly: true });
    expect(await screen.findByText(/^This wallet is watch-only/)).toBeTruthy();
    expect(screen.queryByRole('button', { name: /^Consolidate/ })).toBeNull();
  });

  it('selects by the limit and by hand, and plans the fee', async () => {
    setup();
    expect(await screen.findByText('3 of 4 coins selected')).toBeTruthy();
    expect(screen.getByText('3 coins are below the limit')).toBeTruthy();
    expect(consolidateButton().textContent).toBe('Consolidate 3 coins');
    const plan = screen.getByRole('heading', { name: 'Plan' }).parentElement as HTMLElement;
    expect(within(plan).getByText('258 vB')).toBeTruthy();
    expect(within(plan).getByText('0.0000,0258 ECX')).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Fee rate' }));
    fireEvent.click(screen.getByRole('menuitem', { name: '5 szat/vB' }));
    expect(within(plan).getByText('0.0000,1290 ECX')).toBeTruthy();

    fireEvent.click(screen.getByLabelText(`Select ${'a'.repeat(64)}:0`));
    expect(screen.getByText('2 of 4 coins selected')).toBeTruthy();

    fireEvent.change(screen.getByLabelText('Coin size limit'), { target: { value: '0' } });
    expect(screen.getByText('0 of 4 coins selected')).toBeTruthy();
    expect((consolidateButton() as HTMLButtonElement).disabled).toBe(true);

    fireEvent.click(screen.getByRole('button', { name: 'Coins menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Select all' }));
    expect(screen.getByText('4 of 4 coins selected')).toBeTruthy();
  });

  it('runs a plan with the wallet password, then unfreezes and clears it', async () => {
    const state = setup();
    await screen.findByText('3 of 4 coins selected');
    await waitFor(() => expect(consolidateButton().hasAttribute('disabled')).toBe(false));

    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(consolidateButton());
    expect(await screen.findByText('Transaction 1: wrong wallet password')).toBeTruthy();
    expect(state.sends).toEqual([]);

    fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(consolidateButton());
    expect(await screen.findByText('In the mempool')).toBeTruthy();
    expect(state.sends).toEqual(['bcrt1qdest,180000 rate=1 sub=true in=3']);
    expect(state.runs.map((r) => [RunStatus[r.status], r.coinsFrozen, r.txid])).toEqual([['PENDING', true, sentTxid]]);
    expect(screen.getByText('BitWindow sent 1 of 1 transaction. 0 transactions confirmed.')).toBeTruthy();
    expect(
      screen.getByText(
        'The last consolidation still waits. Let it confirm, or unfreeze its coins, before you start another.',
      ),
    ).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Run menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Show' }));
    expect(push).toHaveBeenCalledWith(`/wallet?tx=${sentTxid}`);

    fireEvent.click(screen.getByRole('button', { name: 'Run menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Unfreeze' }));
    let dialog = screen.getByRole('dialog', { name: 'Unfreeze' });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'nope' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Unfreeze' }));
    expect(
      await within(dialog).findByText('BitWindow could not unfreeze the coins: wrong wallet password'),
    ).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Unfreeze' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(screen.getByText('Transaction 1: You unfroze the coins. The transaction may still confirm.')).toBeTruthy();
    expect(state.runs.map((r) => [RunStatus[r.status], r.coinsFrozen])).toEqual([['FAILED', false]]);

    fireEvent.click(screen.getByRole('button', { name: 'Runs menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Clear' }));
    dialog = screen.getByRole('dialog', { name: 'Clear' });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'pass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Clear' }));
    await waitFor(() => expect(screen.queryByText('Consolidation runs')).toBeNull());
    expect(state.runs).toEqual([]);
  });

  it('shows a stored run that confirmed', async () => {
    const state = setup();
    state.runs = [
      create(RunSchema, {
        id: 'r0',
        outpoints: ['x:0', 'y:0'],
        status: RunStatus.PENDING,
        txid: sentTxid,
        coinsFrozen: true,
        outputSats: 1000n,
      }),
    ];
    state.history = [
      create(TransactionEntrySchema, { txid: sentTxid, address: 'bcrt1qdest', blockHeight: 9, confirmations: 1 }),
    ];
    expect(await screen.findByText('Confirmed')).toBeTruthy();
    expect(screen.getByText('BitWindow sent 1 of 1 transaction. 1 transaction confirmed.')).toBeTruthy();
    await waitFor(() => expect(consolidateButton().hasAttribute('disabled')).toBe(false));
  });

  it('stacks the cards and shows row buttons on a phone', async () => {
    vi.spyOn(window, 'matchMedia').mockImplementation(
      (query: string) =>
        ({
          matches: true,
          media: query,
          addEventListener: () => {},
          removeEventListener: () => {},
        }) as unknown as MediaQueryList,
    );
    setup();
    expect(await screen.findByText('3 of 4 coins selected')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Clear' }));
    expect(screen.getByText('0 of 4 coins selected')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Select all' }));
    expect(screen.getByText('4 of 4 coins selected')).toBeTruthy();
    expect(screen.queryByRole('columnheader', { name: 'Address' })).toBeNull();
  });
});
