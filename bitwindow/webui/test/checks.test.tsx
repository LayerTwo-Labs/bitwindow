import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { type QueryClient, useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ChecksPage } from '@/components/checks';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { type Cheque, ChequeSchema, WalletService } from '@/gen/wallet/v1/wallet_pb';
import { UnspentOutputSchema, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { notifications } from '@/lib/notifications';
import { RpcProvider } from '@/lib/rpc';
import { loadWalletCoreBeforeAll } from './wallet-core-wasm';

loadWalletCoreBeforeAll();

const replace = vi.fn();
let search = new URLSearchParams();

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace }),
  usePathname: () => '/checks',
  useSearchParams: () => search,
}));

afterEach(() => {
  cleanup();
  sessionStorage.clear();
  localStorage.clear();
  replace.mockClear();
  search = new URLSearchParams();
  failNext = false;
  failList = false;
});

// The next gated call fails one time.
let failNext = false;
let failList = false;
const checkKey = 'cVcheckKeyOfTheFundedCheckxxxxxxxxxxxxxxxxxxxxxxxxx';
const foreignKey = 'cVforeignKeyFromAFriendxxxxxxxxxxxxxxxxxxxxxxxxxxxxx';
const time = { seconds: 1_766_000_000n, nanos: 0 };

type Call = { method: string; request: Record<string, unknown> };

function fakeDaemons(start: Cheque[]) {
  let cheques = [...start];
  let nextId = 10n;
  const calls: Call[] = [];
  const swept = new Set<string>();
  const gate = (method: string, request: unknown) => {
    calls.push({ method, request: request as Record<string, unknown> });
    if (failNext) {
      failNext = false;
      throw new ConnectError('wallet is locked', Code.FailedPrecondition);
    }
  };
  const transport = createRouterTransport(({ service }) => {
    service(WalletService, {
      listChequeStates: (req) => {
        calls.push({
          method: 'listChequeStates',
          request: { ...req },
        });
        if (failList) {
          throw new ConnectError('no wallet chain source', Code.Unavailable);
        }
        return { cheques: cheques.map((c) => create(ChequeSchema, { ...c, privateKeyWif: undefined })) };
      },
      getChequePrivateKey: (req) => {
        gate('getChequePrivateKey', req);
        return { privateKeyWif: req.id === funded.id ? checkKey : '' };
      },
      createCheque: (req) => {
        gate('createCheque', req);
        const id = nextId++;
        cheques = [
          create(ChequeSchema, {
            id,
            address: `bcrt1qnew${id}`,
            expectedAmountSats: req.expectedAmountSats,
            createdAt: time,
          }),
          ...cheques,
        ];
        return { id, address: `bcrt1qnew${id}` };
      },
      previewSweep: (req) => {
        calls.push({
          method: 'previewSweep',
          request: { ...req },
        });
        const holds = !swept.has(req.privateKeyWif);
        return {
          address: 'bcrt1qsource',
          amountSats: holds ? 50_000n : 0n,
          feeSatPerVbyte: 2n,
          feeSats: holds ? 300n : 0n,
          receiveSats: holds ? 49_700n : 0n,
        };
      },
      sweepCheque: (req) => {
        gate('sweepCheque', req);
        swept.add(req.privateKeyWif);
        return { txid: 'ab'.repeat(32), amountSats: 50_000n, receiveSats: 49_700n, feeSatPerVbyte: 2n };
      },
      deleteCheque: (req) => {
        gate('deleteCheque', req);
        cheques = cheques.filter((c) => c.id !== req.id);
        return {};
      },
    });
    service(WalletManagerService, {
      getWalletStatus: () => ({ state: WalletState.UNLOCKED, encrypted: true }),
      listWallets: () => ({ activeWalletId: 'w1', wallets: [{ id: 'w1', name: 'Main' }] }),
      getNewAddress: () => ({ address: 'bcrt1qmine' }),
      estimateFee: () => ({ satPerVbyte: 3 }),
      previewSend: (req) => {
        calls.push({ method: 'previewSend', request: req as unknown as Record<string, unknown> });
        return {
          feeSats: 420n,
          inputs: [create(UnspentOutputSchema, { txid: 'cc'.repeat(32), vout: 1, amountSats: 1_000_000n })],
        };
      },
      sendTransaction: (req) => {
        gate('sendTransaction', req);
        return { txid: 'dd'.repeat(32) };
      },
    });
    service(BitcoinConfService, {
      listNetworks: () => ({
        networks: [
          { id: 'ecash', network: 'ecash', explorerHost: 'explorer.ecash.example' },
          { id: 'regtest', network: 'regtest', isCurrent: true },
        ],
      }),
    });
    service(OrchestratorService, {
      getDatadirNetwork: () => ({ selectedId: 'regtest', selectedName: 'Regtest' }),
    });
  });
  return { transport, calls };
}

const awaiting = create(ChequeSchema, {
  id: 1n,
  address: 'bcrt1qawaiting',
  expectedAmountSats: 100_000n,
  createdAt: time,
});
const funded = create(ChequeSchema, {
  id: 2n,
  address: 'bcrt1qfunded',
  expectedAmountSats: 50_000n,
  funded: true,
  fundedTxids: ['ee'.repeat(32)],
  actualAmountSats: 50_000n,
  onCheckSats: 50_000n,
  createdAt: time,
});

let client: QueryClient | null = null;

function CacheProbe() {
  client = useQueryClient();
  return null;
}

function Harness() {
  const [open, setOpen] = useState(true);
  return (
    <>
      <CacheProbe />
      <button type="button" onClick={() => setOpen(!open)}>
        Toggle page
      </button>
      {open && <ChecksPage />}
    </>
  );
}

function renderPage(start: Cheque[]) {
  const fake = fakeDaemons(start);
  render(
    <RpcProvider transport={fake.transport} bitwindowdTransport={fake.transport}>
      <Harness />
    </RpcProvider>,
  );
  return fake;
}

function openChecks() {
  return screen.findByRole('list', { name: 'Your Checks' });
}

function panel(name = 'Check') {
  return screen.getByRole('region', { name });
}

function rowOf(status: RegExp) {
  return within(screen.getByRole('list', { name: 'Your Checks' })).getByRole('button', { name: status });
}

function toasts() {
  return notifications.snapshot().toasts.map((t) => t.title);
}

describe('Checks', () => {
  it('lists the checks', async () => {
    const fake = renderPage([awaiting, funded]);
    await openChecks();
    expect(rowOf(/Unfunded/)).toBeTruthy();
    expect(rowOf(/Funded ·/)).toBeTruthy();
    const lists = fake.calls.filter((c) => c.method === 'listChequeStates');
    expect(lists[0].request.scan).toBe(true);
  });

  it('shows the read error in a new check panel when the list does not load', async () => {
    failList = true;
    renderPage([]);
    fireEvent.click(await screen.findByRole('button', { name: 'Write a Check' }));
    fireEvent.change(within(panel('Write a Check')).getByLabelText('Amount'), { target: { value: '0.001' } });
    fireEvent.click(within(panel('Write a Check')).getByRole('button', { name: 'Create' }));
    await waitFor(() => panel());
    expect(within(panel()).queryByRole('status', { name: 'Loading' })).toBeNull();
    expect(within(panel()).getByText('no wallet chain source')).toBeTruthy();
  });

  it('says what checks are when the wallet has none', async () => {
    renderPage([]);
    expect(
      await screen.findByText('Checks let you transfer eCash to anyone. The recipient can cash a check later.'),
    ).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Write a Check' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Cash a Check' })).toBeTruthy();
  });

  it('writes a check after a failure and shows its address to fund', async () => {
    const fake = renderPage([]);
    fireEvent.click(await screen.findByRole('button', { name: 'Write a Check' }));
    const write = () => panel('Write a Check');
    fireEvent.click(within(write()).getByRole('button', { name: 'Create' }));
    expect(await within(write()).findByText('Please enter an amount')).toBeTruthy();
    fireEvent.change(within(write()).getByLabelText('Amount'), { target: { value: '0.000001' } });
    fireEvent.click(within(write()).getByRole('button', { name: 'Create' }));
    expect(await within(write()).findByText('Please enter a valid amount')).toBeTruthy();
    fireEvent.change(within(write()).getByLabelText('Amount'), { target: { value: '0.001' } });
    failNext = true;
    fireEvent.click(within(write()).getByRole('button', { name: 'Create' }));
    expect(await within(write()).findByText('Wallet is locked')).toBeTruthy();
    fireEvent.click(within(write()).getByRole('button', { name: 'Create' }));
    await waitFor(() => panel());
    expect(within(panel()).getByText('0.0010,0000 ECX')).toBeTruthy();
    expect(within(panel()).getByRole('img', { name: 'QR code' })).toBeTruthy();
    expect(within(panel()).getByText('bcrt1qnew10')).toBeTruthy();
    const created = fake.calls.filter((c) => c.method === 'createCheque');
    expect(created.map((c) => c.request.expectedAmountSats)).toEqual([100_000n, 100_000n]);
    await waitFor(() => expect(within(panel()).getByText('0.0010,0420 ECX')).toBeTruthy());
    expect(fake.calls.find((c) => c.method === 'previewSend')?.request.destinations).toEqual({ bcrt1qnew10: 100_000n });
  });

  it('funds a check with the coins of the preview', async () => {
    const fake = renderPage([awaiting]);
    await openChecks();
    fireEvent.click(rowOf(/Unfunded/));
    await within(panel()).findByText('0.0010,0420 ECX');
    failNext = true;
    fireEvent.click(within(panel()).getByRole('button', { name: 'Fund with Wallet' }));
    expect(await within(panel()).findByText('Failed to fund check: wallet is locked')).toBeTruthy();
    await within(panel()).findByText('0.0010,0420 ECX');
    fireEvent.click(within(panel()).getByRole('button', { name: 'Fund with Wallet' }));
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Check' })).toBeNull());
    const sent = fake.calls.filter((c) => c.method === 'sendTransaction').at(-1);
    expect(sent?.request.destinations).toEqual({ bcrt1qawaiting: 100_000n });
    expect(sent?.request.feeRateSatPerVbyte).toBe(3);
    expect((sent?.request.requiredInputs as { txid: string }[])[0].txid).toBe('cc'.repeat(32));
  });

  it('shows the key of a funded check only on request and forgets it when the page closes', async () => {
    const fake = renderPage([funded]);
    await openChecks();
    failNext = true;
    fireEvent.click(rowOf(/Funded/));
    expect(await within(panel()).findByText('Failed to read the private key: wallet is locked')).toBeTruthy();
    fireEvent.click(within(panel()).getByRole('button', { name: 'Sweep to Wallet' }));
    await within(panel()).findByRole('button', { name: 'Show Private Key' });
    expect(document.body.textContent).not.toContain(checkKey);
    fireEvent.click(within(panel()).getByRole('button', { name: 'Show Private Key' }));
    expect(within(panel('Private Key')).getByText(checkKey)).toBeTruthy();
    fireEvent.click(within(panel('Private Key')).getByRole('button', { name: 'Back' }));
    expect(await within(panel()).findByText('0.0004,9700 ECX')).toBeTruthy();
    expect(fake.calls.filter((c) => c.method === 'getChequePrivateKey')).toHaveLength(2);
    fireEvent.click(screen.getByRole('button', { name: 'Toggle page' }));
    expect(document.body.textContent).not.toContain(checkKey);
    expect(JSON.stringify(sessionStorage)).not.toContain(checkKey);
    expect(JSON.stringify(localStorage)).not.toContain(checkKey);
    expect(window.location.href).not.toContain(checkKey);
    const cached =
      client
        ?.getQueryCache()
        .getAll()
        .map((q) => q.state.data) ?? [];
    expect(JSON.stringify(cached, (_k, v) => (typeof v === 'bigint' ? `${v}` : v))).not.toContain(checkKey);
  });

  it('sweeps an own check to the wallet', async () => {
    const fake = renderPage([funded]);
    await openChecks();
    fireEvent.click(rowOf(/Funded/));
    await within(panel()).findByText('0.0004,9700 ECX');
    fireEvent.click(within(panel()).getByRole('button', { name: 'Sweep to Wallet' }));
    await waitFor(() => expect(toasts()).toContain(`Check swept! TXID: ${'ab'.repeat(5)}...`));
    const sweep = fake.calls.find((c) => c.method === 'sweepCheque');
    expect(sweep?.request).toMatchObject({
      privateKeyWif: checkKey,
      destinationAddress: 'bcrt1qmine',
      feeSatPerVbyte: 2n,
    });
  });

  it('cashes a check one time and refuses the second time', async () => {
    renderPage([awaiting]);
    await openChecks();
    fireEvent.click(screen.getByRole('button', { name: 'Cash a Check' }));
    const cash = () => panel('Cash a Check');
    fireEvent.change(within(cash()).getByPlaceholderText('Private key (WIF format)'), { target: { value: foreignKey } });
    expect(await within(cash()).findByText('0.0004,9700 ECX')).toBeTruthy();
    failNext = true;
    fireEvent.click(within(cash()).getByRole('button', { name: 'Cash Check' }));
    expect(await within(cash()).findByText('Failed to cash check: wallet is locked')).toBeTruthy();
    await waitFor(() => expect(within(cash()).getByRole('button', { name: 'Cash Check' })).toHaveProperty('disabled', false));
    fireEvent.click(within(cash()).getByRole('button', { name: 'Cash Check' }));
    expect(await screen.findByText('Your Check Was Cashed')).toBeTruthy();
    expect(within(cash()).getByText('0.0004,9700 ECX')).toBeTruthy();
    fireEvent.click(within(cash()).getByRole('button', { name: 'Done' }));
    fireEvent.click(screen.getByRole('button', { name: 'Cash a Check' }));
    fireEvent.change(within(cash()).getByPlaceholderText('Private key (WIF format)'), { target: { value: foreignKey } });
    expect(await within(cash()).findByText('This key holds no coins.')).toBeTruthy();
    expect(within(cash()).getByRole('button', { name: 'Cash Check' })).toHaveProperty('disabled', true);
  });

  it('refuses to delete a funded check and deletes an empty one', async () => {
    const fake = renderPage([awaiting, funded]);
    await openChecks();
    fireEvent.click(rowOf(/Funded ·/));
    fireEvent.click(within(panel()).getByRole('button', { name: 'Delete' }));
    expect(toasts()).toContain('Cannot delete funded check. Sweep the funds first.');
    expect(screen.queryByRole('region', { name: 'Delete Check' })).toBeNull();
    fireEvent.click(rowOf(/Unfunded/));
    fireEvent.click(within(panel()).getByRole('button', { name: 'Delete' }));
    const ask = () => panel('Delete Check');
    expect(
      within(ask()).getByText('Make sure you have backed up the private key if funds were sent to this address.'),
    ).toBeTruthy();
    failNext = true;
    fireEvent.click(within(ask()).getByRole('button', { name: 'Delete' }));
    expect(await within(ask()).findByText('Could not delete the check: wallet is locked')).toBeTruthy();
    fireEvent.click(within(ask()).getByRole('button', { name: 'Delete' }));
    await waitFor(() => expect(toasts()).toContain('Check deleted successfully'));
    expect(screen.queryByRole('region', { name: 'Delete Check' })).toBeNull();
    expect(screen.queryByRole('button', { name: /Unfunded/ })).toBeNull();
    expect(fake.calls.filter((c) => c.method === 'deleteCheque').map((c) => c.request.id)).toEqual([1n, 1n]);
  });

  it('opens Write a Check from the link and drops the flag', async () => {
    search = new URLSearchParams('create=1');
    renderPage([awaiting]);
    expect(await screen.findByRole('region', { name: 'Write a Check' })).toBeTruthy();
    expect(replace).toHaveBeenCalledWith('/checks');
  });

  it('polls the open list while a check is open', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      const fake = renderPage([awaiting]);
      await openChecks();
      await vi.advanceTimersByTimeAsync(5000);
      await waitFor(() => expect(fake.calls.filter((c) => c.method === 'listChequeStates')).toHaveLength(2));
      expect(fake.calls.filter((c) => c.method === 'listChequeStates').map((c) => c.request.scan)).toEqual([
        true,
        false,
      ]);
    } finally {
      vi.useRealTimers();
    }
  });
});
