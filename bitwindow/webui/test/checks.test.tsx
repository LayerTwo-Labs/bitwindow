import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { type QueryClient, useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ChecksPage } from '@/components/checks';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { type Cheque, ChequeSchema, WalletService } from '@/gen/wallet/v1/wallet_pb';
import { UnspentOutputSchema, WalletManagerService, WalletState } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

const replace = vi.fn();
let search = new URLSearchParams();

vi.mock('next/navigation', () => ({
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
});

const password = 'kitpass';
const good = encodeWalletPassword(password);
const checkKey = 'cVcheckKeyOfTheFundedCheckxxxxxxxxxxxxxxxxxxxxxxxxx';
const foreignKey = 'cVforeignKeyFromAFriendxxxxxxxxxxxxxxxxxxxxxxxxxxxxx';
const time = { seconds: 1_766_000_000n, nanos: 0 };

type Call = { method: string; request: Record<string, unknown>; header: string | null };

function fakeDaemons(start: Cheque[]) {
  let cheques = [...start];
  let nextId = 10n;
  const calls: Call[] = [];
  const swept = new Set<string>();
  const gate = (method: string, request: unknown, header: string | null) => {
    calls.push({ method, request: request as Record<string, unknown>, header });
    if (header !== good) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
  };
  const transport = createRouterTransport(({ service }) => {
    service(WalletService, {
      listCheques: (req, ctx) => {
        gate('listCheques', req, ctx.requestHeader.get(walletPasswordHeader));
        return { cheques };
      },
      checkChequeFunding: (req, ctx) => {
        gate('checkChequeFunding', req, ctx.requestHeader.get(walletPasswordHeader));
        return { cheque: cheques.find((c) => c.id === req.id) };
      },
      createCheque: (req, ctx) => {
        gate('createCheque', req, ctx.requestHeader.get(walletPasswordHeader));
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
      getCheque: (req, ctx) => {
        gate('getCheque', req, ctx.requestHeader.get(walletPasswordHeader));
        return { cheque: cheques.find((c) => c.id === req.id) };
      },
      previewSweep: (req, ctx) => {
        gate('previewSweep', req, ctx.requestHeader.get(walletPasswordHeader));
        const holds = !swept.has(req.privateKeyWif);
        return {
          address: 'bcrt1qsource',
          amountSats: holds ? 50_000n : 0n,
          feeSatPerVbyte: 2n,
          feeSats: holds ? 300n : 0n,
          receiveSats: holds ? 49_700n : 0n,
        };
      },
      sweepCheque: (req, ctx) => {
        gate('sweepCheque', req, ctx.requestHeader.get(walletPasswordHeader));
        swept.add(req.privateKeyWif);
        return { txid: 'ab'.repeat(32), amountSats: 50_000n, receiveSats: 49_700n, feeSatPerVbyte: 2n };
      },
      deleteCheque: (req, ctx) => {
        gate('deleteCheque', req, ctx.requestHeader.get(walletPasswordHeader));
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
        calls.push({ method: 'previewSend', request: req as unknown as Record<string, unknown>, header: null });
        return {
          feeSats: 420n,
          inputs: [create(UnspentOutputSchema, { txid: 'cc'.repeat(32), vout: 1, amountSats: 1_000_000n })],
        };
      },
      sendTransaction: (req, ctx) => {
        gate('sendTransaction', req, ctx.requestHeader.get(walletPasswordHeader));
        return { txid: 'dd'.repeat(32) };
      },
    });
    service(BitcoinConfService, {
      getBitcoinConfig: (req, ctx) => {
        gate('getBitcoinConfig', req, ctx.requestHeader.get(walletPasswordHeader));
        return { network: 'regtest' };
      },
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
  privateKeyWif: checkKey,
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

async function signIn(text = password) {
  fireEvent.change(await screen.findByLabelText('Wallet password'), { target: { value: text } });
  fireEvent.click(screen.getByRole('button', { name: 'Continue' }));
}

async function openChecks() {
  await signIn();
  return screen.findByRole('table', { name: 'Your Checks' });
}

function dialog() {
  return screen.getByRole('dialog');
}

function typePassword(scope: HTMLElement, text: string) {
  fireEvent.change(within(scope).getByLabelText('Wallet password'), { target: { value: text } });
}

describe('Checks', () => {
  it('asks for the wallet password and refuses a wrong one', async () => {
    const fake = renderPage([awaiting]);
    await signIn('wrong');
    expect(await screen.findByText('wrong wallet password')).toBeTruthy();
    expect(screen.queryByRole('table')).toBeNull();
    await openChecks();
    expect(fake.calls.filter((c) => c.method === 'listCheques').map((c) => c.header)).toEqual([
      encodeWalletPassword('wrong'),
      good,
    ]);
    expect(screen.getByText('Your Checks')).toBeTruthy();
    expect(screen.getByText('Unfunded')).toBeTruthy();
  });

  it('shows how checks work when the wallet has none', async () => {
    renderPage([]);
    await signIn();
    expect(await screen.findByText('Send coins without Internet')).toBeTruthy();
    expect(screen.getByText('How It Works')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Create Your First Check' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Cash a Check' })).toBeTruthy();
  });

  it('creates a check with the password and shows its address to fund', async () => {
    const fake = renderPage([]);
    await signIn();
    fireEvent.click(await screen.findByRole('button', { name: 'Create Your First Check' }));
    fireEvent.click(within(dialog()).getByRole('button', { name: 'Create' }));
    expect(await within(dialog()).findByText('Please enter an amount')).toBeTruthy();
    fireEvent.change(within(dialog()).getByLabelText('How much should the check be for?'), {
      target: { value: '0.000001' },
    });
    fireEvent.click(within(dialog()).getByRole('button', { name: 'Create' }));
    expect(await within(dialog()).findByText('Please enter a valid amount')).toBeTruthy();
    fireEvent.change(within(dialog()).getByLabelText('How much should the check be for?'), {
      target: { value: '0.001' },
    });
    typePassword(dialog(), 'wrong');
    fireEvent.click(within(dialog()).getByRole('button', { name: 'Create' }));
    expect(await within(dialog()).findByText('wrong wallet password')).toBeTruthy();
    typePassword(dialog(), password);
    fireEvent.click(within(dialog()).getByRole('button', { name: 'Create' }));
    expect(await screen.findByRole('heading', { name: /Check for 0\.0010,0000/ })).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.getAllByText('bcrt1qnew10')).toHaveLength(3);
    expect(screen.getByRole('img', { name: 'QR code' })).toBeTruthy();
    const created = fake.calls.filter((c) => c.method === 'createCheque');
    expect(created.map((c) => c.request.expectedAmountSats)).toEqual([100_000n, 100_000n]);
    await waitFor(() => expect(screen.getByText('To the check')).toBeTruthy());
    expect(fake.calls.find((c) => c.method === 'previewSend')?.request.destinations).toEqual({ bcrt1qnew10: 100_000n });
  });

  it('funds a check with the coins of the preview', async () => {
    const fake = renderPage([awaiting]);
    await openChecks();
    fireEvent.click(screen.getByText('Unfunded'));
    await screen.findByText('From your wallet');
    const panel = screen.getByRole('heading', { name: /Check for/ }).closest('section') as HTMLElement;
    typePassword(panel, 'wrong');
    fireEvent.click(within(panel).getByRole('button', { name: 'Fund with Wallet' }));
    expect(await within(panel).findByText('Failed to fund check: wrong wallet password')).toBeTruthy();
    await within(panel).findByText('From your wallet');
    expect(within(panel).getByText('Failed to fund check: wrong wallet password')).toBeTruthy();
    typePassword(panel, password);
    fireEvent.click(within(panel).getByRole('button', { name: 'Fund with Wallet' }));
    expect(await screen.findByText(/Transaction sent\. TXID/)).toBeTruthy();
    const sent = fake.calls.filter((c) => c.method === 'sendTransaction').at(-1);
    expect(sent?.header).toBe(good);
    expect(sent?.request.destinations).toEqual({ bcrt1qawaiting: 100_000n });
    expect(sent?.request.feeRateSatPerVbyte).toBe(3);
    expect((sent?.request.requiredInputs as { txid: string }[])[0].txid).toBe('cc'.repeat(32));
  });

  it('shows the key of a funded check and forgets it when the page closes', async () => {
    renderPage([funded]);
    await openChecks();
    fireEvent.click(screen.getByText('Funded'));
    expect(await screen.findByText(checkKey)).toBeTruthy();
    expect(await screen.findByText('You receive')).toBeTruthy();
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
    fireEvent.click(screen.getByRole('button', { name: 'Toggle page' }));
    expect(await screen.findByLabelText('Wallet password')).toBeTruthy();
  });

  it('sweeps an own check to the wallet', async () => {
    const fake = renderPage([funded]);
    await openChecks();
    fireEvent.click(screen.getByText('Funded'));
    await screen.findByText('You receive');
    const panel = screen.getByRole('heading', { name: /Check for/ }).closest('section') as HTMLElement;
    typePassword(panel, password);
    fireEvent.click(within(panel).getByRole('button', { name: 'Sweep Check to Wallet' }));
    expect(await screen.findByText(`Check swept! TXID: ${'ab'.repeat(5)}...`)).toBeTruthy();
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
    fireEvent.click(screen.getByRole('button', { name: 'Cash Check' }));
    fireEvent.change(within(dialog()).getByPlaceholderText('Private key (WIF format)'), {
      target: { value: foreignKey },
    });
    expect(await within(dialog()).findByText('You receive:')).toBeTruthy();
    typePassword(dialog(), 'wrong');
    fireEvent.click(within(dialog()).getByRole('button', { name: 'Cash Check' }));
    expect(await within(dialog()).findByText('Failed to cash check: wrong wallet password')).toBeTruthy();
    typePassword(dialog(), password);
    fireEvent.click(within(dialog()).getByRole('button', { name: 'Cash Check' }));
    expect(await screen.findByText('Your Check was Cashed')).toBeTruthy();
    expect(within(dialog()).getByText('0.0004,9700 ECX')).toBeTruthy();
    fireEvent.click(within(dialog()).getByRole('button', { name: 'Done' }));
    fireEvent.click(screen.getByRole('button', { name: 'Cash Check' }));
    fireEvent.change(within(dialog()).getByPlaceholderText('Private key (WIF format)'), {
      target: { value: foreignKey },
    });
    expect(await within(dialog()).findByText('This key holds no coins.')).toBeTruthy();
    expect(within(dialog()).getByRole('button', { name: 'Cash Check' })).toHaveProperty('disabled', true);
  });

  it('refuses to delete a funded check and deletes an empty one with the password', async () => {
    const fake = renderPage([awaiting, funded]);
    await openChecks();
    const rowOf = (status: string) => screen.getByText(status).closest('[role="row"]') as HTMLElement;
    fireEvent.click(within(rowOf('Funded')).getByRole('button', { name: 'Row menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Delete' }));
    expect(await screen.findByText('Cannot delete funded check. Sweep the funds first.')).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();
    fireEvent.click(within(rowOf('Unfunded')).getByRole('button', { name: 'Row menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Delete' }));
    expect(
      within(dialog()).getByText('Make sure you have backed up the private key if funds were sent to this address.'),
    ).toBeTruthy();
    typePassword(dialog(), 'wrong');
    fireEvent.click(within(dialog()).getByRole('button', { name: 'Delete' }));
    expect(await within(dialog()).findByText('Could not delete the check: wrong wallet password')).toBeTruthy();
    typePassword(dialog(), password);
    fireEvent.click(within(dialog()).getByRole('button', { name: 'Delete' }));
    expect(await screen.findByText('Check deleted successfully')).toBeTruthy();
    expect(screen.queryByText('Unfunded')).toBeNull();
    expect(fake.calls.filter((c) => c.method === 'deleteCheque').map((c) => c.request.id)).toEqual([1n, 1n]);
  });

  it('opens Create Check from the Write a Check link and drops the flag', async () => {
    search = new URLSearchParams('create=1');
    renderPage([awaiting]);
    await signIn('wrong');
    expect(await screen.findByText('wrong wallet password')).toBeTruthy();
    expect(replace).not.toHaveBeenCalled();
    await openChecks();
    expect(await screen.findByRole('dialog', { name: 'Create Check' })).toBeTruthy();
    expect(replace).toHaveBeenCalledWith('/checks');
  });

  it('sends each read with the page password, one at a time', async () => {
    const fake = renderPage([awaiting, funded]);
    await openChecks();
    await waitFor(() => expect(fake.calls.filter((c) => c.method === 'checkChequeFunding')).toHaveLength(2));
    await waitFor(() => expect(fake.calls.some((c) => c.method === 'getBitcoinConfig')).toBe(true));
    expect(fake.calls.filter((c) => c.method !== 'previewSend').every((c) => c.header === good)).toBe(true);
  });
});
