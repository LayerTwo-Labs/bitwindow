import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { DeniabilityPage } from '@/components/deniability';
import { walletPasswordHeader } from '@/components/wallet-password';
import { BitwindowdService, DenialInfoSchema, ExecutedDenialSchema } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { UnspentOutputSchema, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('next/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn() }),
  usePathname: () => '/deniability',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  push.mockReset();
  vi.restoreAllMocks();
});

const txA = 'a'.repeat(64);
const txB = 'b'.repeat(64);
const txC = 'c'.repeat(64);
const hop = 'd'.repeat(64);
const soon = () => timestampFromDate(new Date(Date.now() + 5 * 60_000));

type Info = Omit<MessageInitShape<typeof DenialInfoSchema>, '$typeName'>;
type Coin = { txid: string; vout: number; sats: bigint; denial?: Info };

const active: Info = {
  id: 4n,
  numHops: 3,
  hopsCompleted: 1,
  nextExecutionTime: soon(),
  executions: [create(ExecutedDenialSchema, { toTxid: hop })],
};

function setup(coins: Coin[], password = 'pass', failOnce: string | null = null) {
  let failing = failOnce;
  const calls: { method: string; req: unknown; header: string | null }[] = [];
  const guard = (method: string, req: unknown, header: string | null) => {
    calls.push({ method, req, header });
    if (header !== btoa(password)) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
    return {};
  };
  const drivechaind = createRouterTransport(({ service }) => {
    service(WalletManagerService, {
      listUnspent: () => ({
        utxos: coins.map((c) =>
          create(UnspentOutputSchema, {
            txid: c.txid,
            vout: c.vout,
            amountSats: c.sats,
            confirmations: 3,
            receivedAt: timestampFromDate(new Date(2026, 11, 1 + c.vout)),
          }),
        ),
      }),
      listWallets: () => ({ activeWalletId: 'W1' }),
    });
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(WalletService, {
      listUnspent: () => ({
        utxos: coins.map((c) => ({
          output: `${c.txid}:${c.vout}`,
          denialInfo: c.denial ? create(DenialInfoSchema, c.denial) : undefined,
        })),
      }),
    });
    service(BitwindowdService, {
      createDenial: (req, ctx) => {
        if (req.txid === failing) {
          failing = null;
          calls.push({ method: 'createDenial', req, header: null });
          throw new ConnectError('utxo busy', Code.Unavailable);
        }
        return guard('createDenial', req, ctx.requestHeader.get(walletPasswordHeader));
      },
      cancelDenial: (req, ctx) => guard('cancelDenial', req, ctx.requestHeader.get(walletPasswordHeader)),
      pauseDenial: (req, ctx) => guard('pauseDenial', req, ctx.requestHeader.get(walletPasswordHeader)),
      resumeDenial: (req, ctx) => guard('resumeDenial', req, ctx.requestHeader.get(walletPasswordHeader)),
    });
  });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <DeniabilityPage />
    </RpcProvider>,
  );
  return calls;
}

const table = () => screen.getByRole('table', { name: 'UTXOs with denial info' });
const rows = () => within(table()).getAllByRole('row').slice(1);
const fill = (scope: HTMLElement, label: string, value: string) =>
  fireEvent.change(within(scope).getByLabelText(label), { target: { value } });

function phoneWidth() {
  return vi.spyOn(window, 'matchMedia').mockImplementation(
    (query: string) =>
      ({
        matches: true,
        media: query,
        addEventListener: () => {},
        removeEventListener: () => {},
      }) as unknown as MediaQueryList,
  );
}

const coins: Coin[] = [
  { txid: txB, vout: 1, sats: 50_000_000n, denial: active },
  { txid: txA, vout: 0, sats: 100_000_000n },
  { txid: txC, vout: 2, sats: 1_000n },
];

describe('DeniabilityPage', () => {
  it('lists the UTXOs with their denial state and sorts them', async () => {
    setup(coins);
    await waitFor(() => expect(rows()).toHaveLength(3));
    expect(screen.getByText('Click here to start deniability on all 2 UTXOs')).toBeTruthy();
    expect(rows()[0].textContent).toContain('aaaaaa..:0');
    expect(rows()[1].textContent).toContain('Ongoing');
    expect(rows()[1].textContent).toContain('1/3');
    expect(rows()[1].textContent).toContain('in 4m');
    expect(rows()[1].textContent).toContain('0.5000,0000 ECX');
    expect(rows()[0].textContent).toContain('-');

    fireEvent.click(within(table()).getByRole('columnheader', { name: 'Amount' }));
    expect(rows()[0].textContent).toContain('0.0000,1000');
    fireEvent.click(within(table()).getByRole('columnheader', { name: 'Hops' }));
    expect(rows()[0].textContent).toContain('1/3');
  });

  it('starts a denial on one UTXO after a wrong password', async () => {
    const calls = setup(coins);
    await waitFor(() => expect(rows()).toHaveLength(3));
    fireEvent.click(within(rows()[0]).getByRole('button', { name: 'Row menu' }));
    expect(screen.getAllByRole('menuitem').map((m) => m.textContent)).toEqual(['Deny', 'Show Details']);
    fireEvent.click(screen.getByRole('menuitem', { name: 'Deny' }));

    const dialog = screen.getByRole('dialog', { name: 'Start Automatic Denial' });
    expect(within(dialog).getByText('Fee: 0.0001,0000 ECX per hop, 0.0003,0000 ECX in total.')).toBeTruthy();
    fill(dialog, 'Hops', '0');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Start' }));
    expect(await within(dialog).findByText('Enter 1 hop or more.')).toBeTruthy();
    expect(calls).toHaveLength(0);

    fill(dialog, 'Hops', '2');
    fill(dialog, 'Minutes', '1');
    fill(dialog, 'Wallet password', 'nope');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Start' }));
    expect(await within(dialog).findByText('Failed: wrong wallet password')).toBeTruthy();

    fill(dialog, 'Wallet password', 'pass');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Start' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.at(-1)).toMatchObject({
      method: 'createDenial',
      req: { txid: txA, vout: 0, numHops: 2, delaySeconds: 60, targetUtxoSizes: [] },
      header: btoa('pass'),
    });
  });

  it('sets the defaults and spreads a target size over the hops', async () => {
    const calls = setup(coins);
    await waitFor(() => expect(rows()).toHaveLength(3));
    fireEvent.click(within(rows()[0]).getByRole('button', { name: 'Row menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Deny' }));
    const dialog = screen.getByRole('dialog', { name: 'Start Automatic Denial' });

    fireEvent.click(within(dialog).getByRole('button', { name: 'Paranoid' }));
    expect((within(dialog).getByLabelText('Hops') as HTMLInputElement).value).toBe('6');
    expect((within(dialog).getByLabelText('Days') as HTMLInputElement).value).toBe('2');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Normal' }));
    expect((within(dialog).getByLabelText('Hops') as HTMLInputElement).value).toBe('3');
    expect((within(dialog).getByLabelText('Minutes') as HTMLInputElement).value).toBe('15');

    fireEvent.click(within(dialog).getByRole('button', { name: '+ Add target size' }));
    fill(dialog, 'Target size 1', '0.00000100');
    fill(dialog, 'Wallet password', 'pass');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Start' }));
    expect(await within(dialog).findByText('Enter a target size of 0.0000,0546 ECX or more.')).toBeTruthy();

    fill(dialog, 'Target size 1', '0.001');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Add target size' }));
    expect(within(dialog).getByLabelText('Target size 2')).toBeTruthy();
    fireEvent.click(within(dialog).getByRole('button', { name: 'Start' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    const req = calls.at(-1)?.req as { numHops: number; delaySeconds: number; targetUtxoSizes: bigint[] };
    expect(req.numHops).toBe(3);
    expect(req.delaySeconds).toBe(900);
    expect(req.targetUtxoSizes).toHaveLength(3);
    expect(req.targetUtxoSizes.filter((s) => s !== 0n)).toEqual([100_000n]);
  });

  it('denies all UTXOs that pay for the hops', async () => {
    const calls = setup(coins);
    await waitFor(() => expect(rows()).toHaveLength(3));
    fireEvent.click(screen.getByRole('button', { name: 'Deny All' }));
    const dialog = screen.getByRole('dialog', { name: 'Deny All UTXOs' });
    expect(
      within(dialog).getByText('Starting deniability on 1 of 2 UTXOs. The others are too small for 3 hops.'),
    ).toBeTruthy();
    fill(dialog, 'Wallet password', 'pass');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Deny All' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.map((c) => (c.req as { txid: string }).txid)).toEqual([txA]);
  });

  it('skips the started UTXOs when a failed batch runs again', async () => {
    const calls = setup([...coins, { txid: txC, vout: 3, sats: 2_000_000n }], 'pass', txC);
    await waitFor(() => expect(rows()).toHaveLength(4));
    fireEvent.click(screen.getByRole('button', { name: 'Deny All' }));
    const dialog = screen.getByRole('dialog', { name: 'Deny All UTXOs' });
    fill(dialog, 'Wallet password', 'pass');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Deny All' }));
    expect(await within(dialog).findByText(`Failed on UTXO ${txC}:3: utxo busy`)).toBeTruthy();
    fill(dialog, 'Wallet password', 'pass');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Deny All' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.map((c) => (c.req as { txid: string }).txid)).toEqual([txA, txC, txC]);
  });

  it('shows the details and cancels, pauses and resumes a denial', async () => {
    const calls = setup([
      { txid: txB, vout: 1, sats: 50_000_000n, denial: active },
      { txid: txC, vout: 2, sats: 50_000_000n, denial: { ...active, id: 5n, pausedAt: soon() } },
    ]);
    await waitFor(() => expect(rows()).toHaveLength(2));
    fireEvent.click(rows()[0]);
    const panel = screen.getByRole('heading', { name: 'UTXO Details' }).closest('section') as HTMLElement;
    expect(within(panel).getAllByText('Ongoing (1/3 hops)')).toHaveLength(2);
    expect(within(panel).getByText('Completed Hops').nextSibling?.textContent).toBe('1');
    fireEvent.click(within(panel).getByTitle(hop));
    expect(push).toHaveBeenCalledWith(`/wallet?tx=${hop}`);

    fireEvent.click(within(panel).getByRole('button', { name: 'Denial menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Cancel' }));
    let dialog = screen.getByRole('dialog', { name: 'Cancel Denial' });
    fill(dialog, 'Wallet password', 'nope');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Cancel Denial' }));
    expect(
      await within(dialog).findByText('BitWindow could not cancel the denial: wrong wallet password'),
    ).toBeTruthy();
    fill(dialog, 'Wallet password', 'pass');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Cancel Denial' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.at(-1)).toMatchObject({ method: 'cancelDenial', req: { id: 4n } });

    fireEvent.click(within(panel).getByRole('button', { name: 'Pause' }));
    dialog = screen.getByRole('dialog', { name: 'Pause Denial' });
    fill(dialog, 'Wallet password', 'pass');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Pause Denial' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.at(-1)).toMatchObject({ method: 'pauseDenial', req: { id: 4n } });

    fireEvent.click(within(rows()[1]).getByRole('button', { name: 'Row menu' }));
    expect(screen.getAllByRole('menuitem').map((m) => m.textContent)).toEqual(['Resume', 'Cancel', 'Show Details']);
    fireEvent.click(screen.getByRole('menuitem', { name: 'Resume' }));
    dialog = screen.getByRole('dialog', { name: 'Resume Denial' });
    fill(dialog, 'Wallet password', 'pass');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Resume Denial' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.at(-1)).toMatchObject({ method: 'resumeDenial', req: { id: 5n } });
  });

  it('shows the phone list with its buttons', async () => {
    phoneWidth();
    const calls = setup(coins);
    const list = await screen.findByRole('list', { name: 'UTXOs with denial info' });
    await waitFor(() => expect(within(list).getAllByRole('listitem')).toHaveLength(3));
    expect(screen.queryByText('Click here to start deniability on all 2 UTXOs')).toBeNull();
    const items = within(list).getAllByRole('listitem');
    expect(items[1].textContent).toContain('Denial ID 4');
    expect(within(items[1]).getByRole('button', { name: 'Pause' })).toBeTruthy();
    expect(within(items[0]).getByText('Denial ID -')).toBeTruthy();

    fireEvent.click(within(items[1]).getByRole('button', { name: 'Cancel' }));
    const dialog = screen.getByRole('dialog', { name: 'Cancel Denial' });
    fill(dialog, 'Wallet password', 'pass');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Cancel Denial' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.at(-1)).toMatchObject({ method: 'cancelDenial', req: { id: 4n } });

    fireEvent.click(screen.getByRole('button', { name: 'Deny All' }));
    expect(screen.getByRole('dialog', { name: 'Deny All UTXOs' })).toBeTruthy();
  });

  it('shows a read error in the strip and the card', async () => {
    const transport = createRouterTransport(({ service }) => {
      service(WalletManagerService, {
        listUnspent: () => {
          throw new ConnectError('no wallet', Code.Unavailable);
        },
        listWallets: () => ({ activeWalletId: 'W1' }),
      });
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    });
    const bitwindowd = createRouterTransport(({ service }) => {
      service(WalletService, { listUnspent: () => ({ utxos: [] }) });
    });
    render(
      <RpcProvider transport={transport} bitwindowdTransport={bitwindowd}>
        <DeniabilityPage />
      </RpcProvider>,
    );
    expect(await screen.findByText('Could not read the UTXOs', {}, { timeout: 3000 })).toBeTruthy();
    expect(screen.getByRole('alert').textContent).toBe('no wallet');
    expect((screen.getByRole('button', { name: 'Deny All' }) as HTMLButtonElement).disabled).toBe(true);
  });
});
