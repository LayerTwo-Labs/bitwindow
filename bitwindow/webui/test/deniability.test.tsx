import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { timestampFromDate } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { DeniabilityPage } from '@/components/deniability';
import { BitwindowdService, DenialInfoSchema, ExecutedDenialSchema } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { UnspentOutputSchema, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({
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

// The next guarded call fails one time.
let failNext = false;

function setup(coins: Coin[], failOnce: string | null = null) {
  let failing = failOnce;
  failNext = false;
  const calls: { method: string; req: unknown }[] = [];
  const guard = (method: string, req: unknown) => {
    calls.push({ method, req });
    if (failNext) {
      failNext = false;
      throw new ConnectError('wallet is locked', Code.FailedPrecondition);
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
      createDenial: (req) => {
        if (req.txid === failing) {
          failing = null;
          calls.push({ method: 'createDenial', req });
          throw new ConnectError('utxo busy', Code.Unavailable);
        }
        return guard('createDenial', req);
      },
      cancelDenial: (req) => guard('cancelDenial', req),
      pauseDenial: (req) => guard('pauseDenial', req),
      resumeDenial: (req) => guard('resumeDenial', req),
    });
  });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <DeniabilityPage />
    </RpcProvider>,
  );
  return calls;
}

const list = (name: string) => screen.getByRole('list', { name });
const rows = (name: string) => within(list(name)).getAllByRole('button');
const region = (name: string) => screen.getByRole('region', { name });
const fill = (scope: HTMLElement, label: string, value: string) =>
  fireEvent.change(within(scope).getByLabelText(label), { target: { value } });
const press = (scope: HTMLElement, name: string | RegExp) => fireEvent.click(within(scope).getByRole('button', { name }));

async function sortBy(label: string) {
  fireEvent.click(screen.getByRole('button', { name: 'Filter' }));
  fireEvent.click(await screen.findByRole('menuitem', { name: new RegExp(`^Sort by ${label}`) }));
}

const coins: Coin[] = [
  { txid: txB, vout: 1, sats: 50_000_000n, denial: active },
  { txid: txA, vout: 0, sats: 100_000_000n },
  { txid: txC, vout: 2, sats: 1_000n },
];

describe('DeniabilityPage', () => {
  it('lists the running denials and the other UTXOs, and sorts them', async () => {
    setup(coins);
    await waitFor(() => expect(rows('Your UTXOs')).toHaveLength(2));
    const [running] = rows('In Progress');
    expect(running.textContent).toContain('0.5000,0000 ECX');
    expect(running.textContent).toContain('1 of 3 hops · Next in 4m');
    expect(running.textContent).toContain('Active');
    expect(running.textContent).toContain('2 hops left');
    expect(rows('Your UTXOs').map((r) => r.textContent?.includes('Deny'))).toEqual([true, true]);
    expect(rows('Your UTXOs')[0].textContent).toContain('cccc…cccc:2');
    await sortBy('Amount');
    expect(rows('Your UTXOs')[0].textContent).toContain('0.0000,1000');
    await sortBy('Amount');
    expect(rows('Your UTXOs')[0].textContent).toContain('1.0000,0000');
  });

  it('finds UTXOs by output, state and denial ID', async () => {
    setup(coins);
    await waitFor(() => expect(rows('Your UTXOs')).toHaveLength(2));
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    fireEvent.change(screen.getByPlaceholderText('Search output, status, denial ID'), { target: { value: '4' } });
    expect(rows('In Progress')).toHaveLength(1);
    expect(screen.getByText('No UTXOs match')).toBeTruthy();
  });

  it('starts a denial on one UTXO after a failure', async () => {
    const calls = setup(coins);
    await waitFor(() => expect(rows('Your UTXOs')).toHaveLength(2));
    fireEvent.click(rows('Your UTXOs')[1]);
    expect(within(region('Deny')).getByText('aaaa…aaaa:0')).toBeTruthy();
    expect(within(region('Deny')).getByText('0.0003,0000 ECX')).toBeTruthy();
    press(region('Deny'), /^Stop After/);
    fill(region('Stop After'), 'Hops', '0');
    press(region('Stop After'), 'Done');
    press(region('Deny'), 'Start');
    expect(await within(region('Deny')).findByText('Enter 1 hop or more.')).toBeTruthy();
    expect(calls).toHaveLength(0);

    press(region('Deny'), /^Stop After/);
    fill(region('Stop After'), 'Hops', '2');
    press(region('Stop After'), 'Done');
    press(region('Deny'), /^Random Delay Up To/);
    fill(region('Random Delay Up To'), 'Minutes', '1');
    press(region('Random Delay Up To'), 'Done');
    expect(within(region('Deny')).getByText('2 hops')).toBeTruthy();
    expect(within(region('Deny')).getByText('1 min')).toBeTruthy();
    failNext = true;
    press(region('Deny'), 'Start');
    expect(await within(region('Deny')).findByText('Failed: wallet is locked')).toBeTruthy();

    press(region('Deny'), 'Start');
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Deny' })).toBeNull());
    expect(calls.at(-1)).toMatchObject({
      method: 'createDenial',
      req: { txid: txA, vout: 0, numHops: 2, delaySeconds: 60, targetUtxoSizes: [] },
    });
  });

  it('sets the defaults and spreads a target size over the hops', async () => {
    const calls = setup(coins);
    await waitFor(() => expect(rows('Your UTXOs')).toHaveLength(2));
    fireEvent.click(rows('Your UTXOs')[1]);
    const deny = () => region('Deny');
    press(deny(), /^Paranoid/);
    expect(within(deny()).getByText('6 hops')).toBeTruthy();
    expect(within(deny()).getByText('2 days')).toBeTruthy();
    expect(within(deny()).getAllByRole('option', { selected: true })[0].textContent).toContain('Paranoid');
    press(deny(), /^Normal/);
    expect(within(deny()).getByText('3 hops')).toBeTruthy();
    expect(within(deny()).getByText('15 min')).toBeTruthy();

    press(deny(), /^Target Sizes/);
    press(region('Target Sizes'), 'Add Target Size');
    fill(region('Target Sizes'), 'Size 1, ECX', '0.00000100');
    press(region('Target Sizes'), 'Done');
    press(deny(), 'Start');
    expect(await within(deny()).findByText('Enter a target size of 0.0000,0546 ECX or more.')).toBeTruthy();

    press(deny(), /^Target Sizes/);
    fill(region('Target Sizes'), 'Size 1, ECX', '0.001');
    press(region('Target Sizes'), 'Add Target Size');
    expect(within(region('Target Sizes')).getByLabelText('Size 2, ECX')).toBeTruthy();
    press(region('Target Sizes'), 'Done');
    expect(within(deny()).getByText('0.0010,0000 ECX')).toBeTruthy();
    press(deny(), 'Start');
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Deny' })).toBeNull());
    const req = calls.at(-1)?.req as { numHops: number; delaySeconds: number; targetUtxoSizes: bigint[] };
    expect(req.numHops).toBe(3);
    expect(req.delaySeconds).toBe(900);
    expect(req.targetUtxoSizes).toHaveLength(3);
    expect(req.targetUtxoSizes.filter((s) => s !== 0n)).toEqual([100_000n]);
  });

  it('denies all UTXOs that pay for the hops', async () => {
    const calls = setup(coins);
    await waitFor(() => expect(rows('Your UTXOs')).toHaveLength(2));
    fireEvent.click(screen.getByRole('button', { name: 'Deny All' }));
    const panel = region('Deny All UTXOs');
    expect(within(panel).getByText('Starting deniability on 1 of 2 UTXOs. The others are too small for 3 hops.')).toBeTruthy();
    press(panel, 'Deny All');
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Deny All UTXOs' })).toBeNull());
    expect(calls.map((c) => (c.req as { txid: string }).txid)).toEqual([txA]);
  });

  it('skips the started UTXOs when a failed batch runs again', async () => {
    const calls = setup([...coins, { txid: txC, vout: 3, sats: 2_000_000n }], txC);
    await waitFor(() => expect(rows('Your UTXOs')).toHaveLength(3));
    fireEvent.click(screen.getByRole('button', { name: 'Deny All' }));
    const panel = region('Deny All UTXOs');
    press(panel, 'Deny All');
    expect(await within(panel).findByText(`Failed on UTXO ${txC}:3: utxo busy`)).toBeTruthy();
    press(panel, 'Deny All');
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Deny All UTXOs' })).toBeNull());
    expect(calls.map((c) => (c.req as { txid: string }).txid)).toEqual([txA, txC, txC]);
  });

  it('shows the details and cancels, pauses and resumes a denial', async () => {
    const calls = setup([
      { txid: txB, vout: 1, sats: 50_000_000n, denial: active },
      { txid: txC, vout: 2, sats: 50_000_000n, denial: { ...active, id: 5n, pausedAt: soon() } },
    ]);
    await waitFor(() => expect(rows('In Progress')).toHaveLength(2));
    fireEvent.click(rows('In Progress').find((r) => r.textContent?.includes('Active')) as HTMLElement);
    const panel = () => region('Deniability');
    expect(within(panel()).getByText('Completed Hops').nextSibling?.textContent).toBe('1');
    expect(within(panel()).getByText('Denial ID').nextSibling?.textContent).toBe('4');
    fireEvent.click(within(panel()).getByRole('button', { name: hop }));
    expect(push).toHaveBeenCalledWith(`/wallet?tx=${hop}`);

    failNext = true;
    press(panel(), 'Cancel');
    expect(
      await within(panel()).findByText('BitWindow could not cancel the denial: wallet is locked'),
    ).toBeTruthy();
    press(panel(), 'Cancel');
    await waitFor(() => expect(calls.at(-1)).toMatchObject({ method: 'cancelDenial', req: { id: 4n } }));

    press(panel(), 'Pause');
    await waitFor(() => expect(calls.at(-1)).toMatchObject({ method: 'pauseDenial', req: { id: 4n } }));

    fireEvent.click(rows('In Progress').find((r) => r.textContent?.includes('Paused')) as HTMLElement);
    press(panel(), 'Resume');
    await waitFor(() => expect(calls.at(-1)).toMatchObject({ method: 'resumeDenial', req: { id: 5n } }));
  });

  it('shows a read error in the card', async () => {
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
    expect(await screen.findByRole('alert', {}, { timeout: 3000 })).toBeTruthy();
    expect(screen.getByRole('alert').textContent).toBe('No wallet');
    expect((screen.getByRole('button', { name: 'Deny All' }) as HTMLButtonElement).disabled).toBe(true);
  });
});
