import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ConsolidatePage } from '@/components/consolidate';
import { ConsolidationProvider } from '@/components/consolidation-store';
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
vi.mock('@/lib/navigation', () => ({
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
  const state = { runs: [] as Run[], history: [] as TransactionEntry[], sends: [] as string[], failNext: false };
  const check = () => {
    if (state.failNext) {
      state.failNext = false;
      throw new ConnectError('wallet is locked', Code.FailedPrecondition);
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
      sendTransaction: (req) => {
        check();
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
      replaceRuns: (req) => {
        check();
        state.runs = req.runs.map((r, i) => create(RunSchema, { ...r, id: `r${i}` }));
        return { ids: state.runs.map((r) => r.id) };
      },
      saveRun: (req) => {
        check();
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

const plan = () => screen.getAllByRole('region', { name: 'Plan' })[0];
const consolidateButton = () => within(plan()).getByRole('button', { name: /^Consolidate \d+ Coins?$/ });
const runs = () => screen.getByRole('heading', { name: 'Consolidation Runs' }).closest('section') as HTMLElement;
const sumValue = (scope: HTMLElement, label: string) => within(scope).getByText(label).nextSibling?.textContent;
const filter = (name: string) => {
  fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
  fireEvent.click(screen.getByRole('menuitem', { name }));
};

describe('ConsolidatePage', () => {
  it('blocks a watch-only wallet', async () => {
    setup({ watchOnly: true });
    expect(await screen.findByText(/^This wallet is watch-only/)).toBeTruthy();
    expect(screen.queryByRole('button', { name: /^Consolidate/ })).toBeNull();
  });

  it('selects by the limit and by hand, and plans the fee', async () => {
    setup();
    expect(await screen.findByText('3 of 4 selected')).toBeTruthy();
    expect(screen.getByText('3 coins are below the limit')).toBeTruthy();
    expect(consolidateButton().textContent).toBe('Consolidate 3 Coins');
    expect(sumValue(plan(), 'Largest Transaction')).toBe('258 vB');
    expect(sumValue(plan(), 'Total Fee')).toBe('0.0000,0258 ECX');

    fireEvent.click(within(plan()).getByRole('button', { name: /^Fee Rate/ }));
    fireEvent.click(screen.getByRole('menuitem', { name: '5 szat/vB' }));
    expect(sumValue(plan(), 'Total Fee')).toBe('0.0000,1290 ECX');

    const optionOf = (id: string) =>
      screen.getAllByRole('option').find((o) => o.textContent?.includes(`${id.repeat(4)}…${id.repeat(4)}:0`)) as HTMLElement;
    fireEvent.click(within(optionOf('a')).getByRole('button'));
    expect(screen.getByText('2 of 4 selected')).toBeTruthy();
    expect(optionOf('a').getAttribute('aria-selected')).toBe('false');

    fireEvent.change(screen.getByRole('slider', { name: 'Coin Size Limit' }), { target: { value: '0' } });
    expect(screen.getByText('0 of 4 selected')).toBeTruthy();
    expect((consolidateButton() as HTMLButtonElement).disabled).toBe(true);

    filter('Select All');
    expect(screen.getByText('4 of 4 selected')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Clear' }));
    expect(screen.getByText('0 of 4 selected')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Select All' }));
    expect(screen.getByText('4 of 4 selected')).toBeTruthy();
  });

  it('closes the plan, opens it again and tells about it', async () => {
    setup();
    await screen.findByText('3 of 4 selected');
    fireEvent.click(within(plan()).getByRole('button', { name: 'More actions' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'About This Plan' }));
    const about = screen.getByRole('region', { name: 'About This Plan' });
    expect(within(about).getByText(/The wallet holds 2 coins after this run/)).toBeTruthy();
    fireEvent.click(within(about).getByRole('button', { name: 'Back' }));
    fireEvent.click(within(plan()).getByRole('button', { name: 'Close' }));
    expect(screen.queryByRole('region', { name: 'Plan' })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: /^Plan/ }));
    expect(within(plan()).getByText('You Get')).toBeTruthy();
  });

  it('runs a plan after a failure, then unfreezes and clears it', async () => {
    const state = setup();
    await screen.findByText('3 of 4 selected');
    await waitFor(() => expect(consolidateButton().hasAttribute('disabled')).toBe(false));

    state.failNext = true;
    fireEvent.click(consolidateButton());
    expect(await screen.findByText('Transaction 1: wallet is locked')).toBeTruthy();
    expect(state.sends).toEqual([]);

    fireEvent.click(consolidateButton());
    expect(await within(runs()).findByText(/In the mempool$/)).toBeTruthy();
    expect(state.sends).toEqual(['bcrt1qdest,180000 rate=1 sub=true in=3']);
    expect(state.runs.map((r) => [RunStatus[r.status], r.coinsFrozen, r.txid])).toEqual([['PENDING', true, sentTxid]]);
    expect(within(runs()).getByText('BitWindow sent 1 of 1 transaction. 0 transactions confirmed.')).toBeTruthy();
    expect(
      within(plan()).getByText(
        'The last consolidation still waits. Let it confirm, or unfreeze its coins, before you start another.',
      ),
    ).toBeTruthy();

    fireEvent.click(within(runs()).getByRole('button', { name: /^1 of 1 · 3 coins/ }));
    const run = () => screen.getByRole('region', { name: '1 of 1' });
    fireEvent.click(within(run()).getByRole('button', { name: 'Show Transaction' }));
    expect(push).toHaveBeenCalledWith(`/wallet?tx=${sentTxid}`);

    state.failNext = true;
    fireEvent.click(within(run()).getByRole('button', { name: 'Unfreeze' }));
    expect(await within(run()).findByText('BitWindow could not unfreeze the coins: wallet is locked')).toBeTruthy();
    fireEvent.click(within(run()).getByRole('button', { name: 'Unfreeze' }));
    expect(
      await within(runs()).findByText('Transaction 1: You unfroze the coins. The transaction may still confirm.'),
    ).toBeTruthy();
    expect(state.runs.map((r) => [RunStatus[r.status], r.coinsFrozen])).toEqual([['FAILED', false]]);

    fireEvent.click(within(runs()).getByRole('button', { name: 'Clear' }));
    await waitFor(() => expect(screen.queryByRole('heading', { name: 'Consolidation Runs' })).toBeNull());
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
    expect(await within(await waitFor(runs)).findByText(/Confirmed$/)).toBeTruthy();
    expect(screen.getByText('BitWindow sent 1 of 1 transaction. 1 transaction confirmed.')).toBeTruthy();
    await waitFor(() => expect(consolidateButton().hasAttribute('disabled')).toBe(false));
  });
});
