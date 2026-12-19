import { Code, ConnectError, createRouterTransport, type HandlerContext } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useEffect } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MiningPage } from '@/components/mining';
import { NewBlockButton } from '@/components/mining-regtest';
import { MiningProvider } from '@/components/mining-store';
import { PoolsPage } from '@/components/pools';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { BitwindowdService, MiningPoolWindow } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { MiningService } from '@/gen/cusf/mainchain/v1/mining_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { StratumService, type Target, TargetKind } from '@/gen/stratum/v1/stratum_pb';
import { AddressType, NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
const replace = vi.fn();
let search = new URLSearchParams();
vi.mock('next/navigation', () => ({
  useRouter: () => ({ push, replace }),
  usePathname: () => '/mining',
  useSearchParams: () => search,
}));

afterEach(() => {
  cleanup();
  push.mockReset();
  replace.mockReset();
  search = new URLSearchParams();
});

const password = 'right';
const denied = () => new ConnectError('wrong wallet password', Code.PermissionDenied);

function checkPassword(ctx: HandlerContext) {
  if (ctx.requestHeader.get(walletPasswordHeader) !== encodeWalletPassword(password)) {
    throw denied();
  }
}

type Calls = { mined: { address: string; blocks: number }[]; checked: number; stratum: string[]; targets: Target[] };

type Setup = {
  network: string;
  enforcer?: boolean;
  target?: Target | { kind: TargetKind; poolId?: string; url?: string; worker?: string };
  running?: boolean;
  light?: boolean;
  height?: number;
  syncError?: string;
};

function transports(setup: Setup, calls: Calls) {
  let running = setup.running ?? false;
  let target = setup.target ?? { kind: TargetKind.SOLO };
  const drivechaind = createRouterTransport(({ service }) => {
    service(OrchestratorService, {
      getDatadirNetwork: () => ({ selectedId: setup.network }),
      getSyncStatus: () => ({ mainchain: { blocks: setup.height ?? 200, error: setup.syncError ?? '' } }),
    });
    service(BitcoinConfService, {
      listNetworks: () => ({ networks: [{ id: setup.network, network: setup.network, isCurrent: true }] }),
      getBitcoinNetworkInfo: (_req, ctx) => {
        if (ctx.requestHeader.has(walletPasswordHeader)) {
          throw new Error('an open read got the wallet password');
        }
        return {
          network: setup.network,
          addnodes: ['old.example:1', 'signet.example:38333'],
          signetChallenge: '00140123456789abcdef0123456789abcdef01234567',
        };
      },
    });
    service(WalletManagerService, {
      listWallets: () => ({
        activeWalletId: 'w1',
        wallets: [{ id: 'w1', receiveAddressTypes: [AddressType.TAPROOT] }],
      }),
      getNewAddress: (req) => ({ address: `bcrt1p${req.addressType}` }),
      checkWalletPassword: (req, ctx) => {
        checkPassword(ctx);
        if (req.password !== password) {
          throw denied();
        }
        calls.checked++;
        return {};
      },
      getNodeMode: () => ({ mode: setup.light ? NodeMode.LIGHT : NodeMode.FULL }),
    });
    service(MiningService, {
      generateToAddress: (req, ctx) => {
        checkPassword(ctx);
        calls.mined.push({ address: req.address, blocks: req.blocks ?? 0 });
        return {};
      },
    });
    service(StratumService, {
      getStratumStatus: () => ({
        running,
        port: 3333,
        poolUrl: running ? 'stratum+tcp://192.168.1.20:3333' : '',
        hashrate: running ? 6.02e12 : 0,
        bestShare: 1.23e9,
        networkDifficulty: 5.6e10,
        target,
        settings: { port: 3333, cpuThreads: 4 },
        payoutAddress: 'ecash1qpayout',
      }),
      listTargets: () => ({
        pools: [
          { id: 'bip300', name: 'BIP300 Pool', url: 'stratum+tcp://pool.example:3333', fee: '1%' },
          { id: 'drivenet', name: 'Drivenet Pool', url: 'stratum+tcp://drivenet.example:3333', fee: '2%' },
        ],
      }),
      getHashrateHistory: () => ({ points: [] }),
      listPoolBlocks: () => ({ blocks: [] }),
      startStratum: (_req, ctx) => {
        checkPassword(ctx);
        calls.stratum.push('start');
        running = true;
        return {};
      },
      stopStratum: (_req, ctx) => {
        checkPassword(ctx);
        calls.stratum.push('stop');
        running = false;
        return {};
      },
      setTarget: (req, ctx) => {
        checkPassword(ctx);
        if (req.target) {
          calls.targets.push(req.target);
          target = req.target;
        }
        return {};
      },
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      listMiningPools: (req) => ({
        blockCount: req.window === MiningPoolWindow.MINING_POOL_WINDOW_1W ? 1000 : 144,
        fromHeight: 100,
        toHeight: 243,
        networkHashrate: 4.1e17,
        registryAvailable: true,
        registrySource: 'drivechain.dev',
        pools: [
          {
            pool: {
              name: 'BIP300 Pool',
              slug: 'bip300',
              mode: 'PPLNS',
              feeBps: 100,
              stratumUrl: 'stratum+tcp://pool.example:3333',
            },
            blockCount: 100,
            share: 100 / 144,
          },
          {
            pool: {
              name: 'Lone Miners',
              slug: 'lone',
              mode: 'PPS',
              feeBps: 150,
              stratumUrl: 'stratum+tcp://lone.example:3333',
            },
            blockCount: 44,
            share: 44 / 144,
          },
        ],
      }),
    });
  });
  return { drivechaind, bitwindowd };
}

function Binaries({ enforcer }: { enforcer: boolean }) {
  const queryClient = useQueryClient();
  useEffect(() => {
    queryClient.setQueryData(keys.binaries, [{ name: 'enforcer', connected: enforcer }]);
  }, [queryClient, enforcer]);
  return null;
}

function renderWith(node: ReactNode, setup: Setup) {
  const calls: Calls = { mined: [], checked: 0, stratum: [], targets: [] };
  const t = transports(setup, calls);
  render(
    <RpcProvider transport={t.drivechaind} bitwindowdTransport={t.bitwindowd}>
      <Binaries enforcer={setup.enforcer ?? true} />
      <MiningProvider>
        {node}
        <NewBlockButton />
      </MiningProvider>
    </RpcProvider>,
  );
  return calls;
}

async function submitPassword(dialog: HTMLElement, value: string, action: string) {
  fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value } });
  fireEvent.click(within(dialog).getByRole('button', { name: action }));
}

describe('regtest mining', () => {
  it('mines one block to the receive address after a wrong and a right password', async () => {
    const calls = renderWith(<MiningPage />, { network: 'regtest' });
    const find = await screen.findByRole('button', { name: 'Find next block' });
    await waitFor(() => expect((find as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(find);

    const dialog = await screen.findByRole('dialog', { name: 'Find next block' });
    await submitPassword(dialog, 'wrong', 'Find next block');
    expect(await within(dialog).findByText('Could not mine a block: wrong wallet password')).toBeTruthy();
    expect(calls.mined).toEqual([]);

    await submitPassword(dialog, password, 'Find next block');
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.mined).toEqual([{ address: `bcrt1p${AddressType.TAPROOT}`, blocks: 1 }]);
    expect(screen.getByText('Blocks found').parentElement?.parentElement?.textContent).toBe('Blocks found1');
  });

  it('opens the same dialog from New Block in the status bar', async () => {
    const calls = renderWith(null, { network: 'regtest' });
    const button = await screen.findByRole('button', { name: 'New Block' });
    await waitFor(() => expect((button as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(button);
    await submitPassword(await screen.findByRole('dialog', { name: 'Find next block' }), password, 'Find next block');
    await waitFor(() => expect(calls.mined).toHaveLength(1));
  });

  it('waits for the enforcer', async () => {
    renderWith(<MiningPage />, { network: 'regtest', enforcer: false });
    expect(await screen.findByText('Waiting for the enforcer')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Find next block' }) as HTMLButtonElement).disabled).toBe(true);
    expect((screen.getByRole('button', { name: 'New Block' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('starts auto-mine only with the right password', async () => {
    const calls = renderWith(<MiningPage />, { network: 'regtest' });
    fireEvent.change(await screen.findByLabelText('Seconds between blocks'), { target: { value: '5' } });
    const box = screen.getByLabelText('Automatically find a new block every') as HTMLInputElement;
    fireEvent.click(box);

    const dialog = await screen.findByRole('dialog', { name: 'Automatically find a new block every 5 seconds' });
    await submitPassword(dialog, 'wrong', 'Start');
    expect(await within(dialog).findByText('Could not start mining: wrong wallet password')).toBeTruthy();
    expect(box.checked).toBe(false);

    await submitPassword(dialog, password, 'Start');
    await waitFor(() => expect(box.checked).toBe(true));
    expect(calls.checked).toBe(1);

    fireEvent.click(box);
    expect(box.checked).toBe(false);
  });

  it('sends a network with no Mining tab back to the overview', async () => {
    renderWith(<MiningPage />, { network: 'mainnet' });
    await waitFor(() => expect(replace).toHaveBeenCalledWith('/'));
    expect(screen.queryByRole('button', { name: 'New Block' })).toBeNull();
  });
});

describe('regtest bootstrap', () => {
  it('mines a fresh chain to coinbase maturity with one password', async () => {
    const calls = renderWith(<MiningPage />, { network: 'regtest', height: 95 });
    const find = await screen.findByRole('button', { name: 'Find next block' });
    await waitFor(() => expect((find as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(find);
    const dialog = await screen.findByRole('dialog');
    await submitPassword(dialog, password, 'Find next block');
    await waitFor(() => expect(calls.mined.map((c) => c.blocks)).toEqual([6, 1]));
    expect(await screen.findByText('7')).toBeTruthy();
  });
});

describe('regtest bootstrap with a failed sync probe', () => {
  it('mines one block', async () => {
    const calls = renderWith(<MiningPage />, { network: 'regtest', height: 0, syncError: 'Bitcoin Core does not answer' });
    const find = await screen.findByRole('button', { name: 'Find next block' });
    await waitFor(() => expect((find as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(find);
    await submitPassword(await screen.findByRole('dialog'), password, 'Find next block');
    await waitFor(() => expect(calls.mined.map((c) => c.blocks)).toEqual([1]));
  });
});

describe('signet mining', () => {
  it('names the signing server and its key from the open read', async () => {
    renderWith(<MiningPage />, { network: 'signet' });
    expect(
      await screen.findByText(
        'On Signet, you cannot mine. Mining is done by a server located at signet.example:38333, which signs blocks using key 01234567…4567.',
      ),
    ).toBeTruthy();
    expect(screen.getByRole('heading', { name: 'Signet' })).toBeTruthy();
    expect(replace).not.toHaveBeenCalled();
    expect(screen.queryByRole('button', { name: 'New Block' })).toBeNull();
  });
});

describe('Stratum mining', () => {
  it('stops the server after a wrong and a right password', async () => {
    const calls = renderWith(<MiningPage />, { network: 'ecash', running: true });
    expect(await screen.findByText('6.02 TH/s')).toBeTruthy();
    expect(screen.getByText('Running')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Stop' }));

    const dialog = await screen.findByRole('dialog', { name: 'Stop' });
    await submitPassword(dialog, 'wrong', 'Stop');
    expect(await within(dialog).findByText('Could not stop the stratum server: wrong wallet password')).toBeTruthy();
    await submitPassword(dialog, password, 'Stop');
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.stratum).toEqual(['stop']);
    expect(await screen.findByText('Stopped')).toBeTruthy();
  });

  it('sets a catalog pool as the target from the picker', async () => {
    const calls = renderWith(<MiningPage />, { network: 'ecash', running: true });
    const picker = await screen.findByRole('button', { name: 'Mine to' });
    await waitFor(() => expect(picker.textContent).toBe('Solo, your node'));
    fireEvent.click(picker);
    fireEvent.change(screen.getByLabelText('Search pools'), { target: { value: 'drive' } });
    const list = screen.getByRole('listbox', { name: 'Targets' });
    expect(within(list).getAllByRole('option')).toHaveLength(1);
    fireEvent.click(within(list).getByRole('option', { name: /Drivenet Pool/ }));

    const dialog = await screen.findByRole('dialog', { name: 'Mine to' });
    expect(within(dialog).getByText('Drivenet Pool')).toBeTruthy();
    await submitPassword(dialog, password, 'Save');
    await waitFor(() => expect(calls.targets.map((t) => [t.kind, t.poolId])).toEqual([[TargetKind.POOL, 'drivenet']]));
    await waitFor(() => expect(picker.textContent).toBe('Drivenet Pool'));
  });

  it('sends a custom pool with its password before it starts the server', async () => {
    const calls = renderWith(<MiningPage />, { network: 'ecash' });
    fireEvent.click(await screen.findByRole('button', { name: 'Mine to' }));
    fireEvent.click(screen.getByRole('option', { name: /Custom pool/ }));
    fireEvent.change(screen.getByLabelText('Pool address'), { target: { value: ' stratum+tcp://mine.example:3333 ' } });
    fireEvent.change(screen.getByLabelText('Worker'), { target: { value: 'me.rig' } });
    fireEvent.change(screen.getByLabelText('Password'), { target: { value: 'secret' } });
    fireEvent.click(screen.getByRole('button', { name: 'Start' }));

    await submitPassword(await screen.findByRole('dialog', { name: 'Start' }), password, 'Start');
    await waitFor(() => expect(calls.stratum).toEqual(['start']));
    expect(calls.targets.map((t) => [t.kind, t.url, t.worker, t.password])).toEqual([
      [TargetKind.CUSTOM, 'stratum+tcp://mine.example:3333', 'me.rig', 'secret'],
    ]);
  });

  it('keeps a saved custom pool as it is when the form does not change', async () => {
    const calls = renderWith(<MiningPage />, {
      network: 'ecash',
      target: { kind: TargetKind.CUSTOM, url: 'stratum+tcp://saved.example:3333', worker: 'me.rig' },
    });
    await waitFor(() =>
      expect((screen.getByLabelText('Pool address') as HTMLInputElement).value).toBe(
        'stratum+tcp://saved.example:3333',
      ),
    );
    expect((screen.getByLabelText('Password') as HTMLInputElement).value).toBe('');
    fireEvent.click(screen.getByRole('button', { name: 'Start' }));
    await submitPassword(await screen.findByRole('dialog', { name: 'Start' }), password, 'Start');
    await waitFor(() => expect(calls.stratum).toEqual(['start']));
    expect(calls.targets).toEqual([]);
  });

  it('opens the custom form with the pool of the link', async () => {
    search = new URLSearchParams({ pool: 'stratum+tcp://lone.example:3333' });
    renderWith(<MiningPage />, { network: 'ecash' });
    await waitFor(() =>
      expect((screen.getByLabelText('Pool address') as HTMLInputElement).value).toBe('stratum+tcp://lone.example:3333'),
    );
    expect(screen.getByRole('button', { name: 'Mine to' }).textContent).toBe('Custom pool');
  });
});

describe('Stratum pool switch', () => {
  it('offers a new pool from a link while the server mines to another custom pool', async () => {
    search = new URLSearchParams({ pool: 'stratum+tcp://lone.example:3333' });
    const calls = renderWith(<MiningPage />, {
      network: 'ecash',
      running: true,
      target: { kind: TargetKind.CUSTOM, url: 'stratum+tcp://saved.example:3333', worker: 'me.rig' },
    });
    await waitFor(() =>
      expect((screen.getByLabelText('Pool address') as HTMLInputElement).value).toBe('stratum+tcp://lone.example:3333'),
    );
    fireEvent.click(await screen.findByRole('button', { name: 'Mine to this pool' }));
    await submitPassword(
      await screen.findByRole('dialog', { name: 'Mine to this pool' }),
      password,
      'Mine to this pool',
    );
    await waitFor(() => expect(calls.targets.map((t) => t.url)).toEqual(['stratum+tcp://lone.example:3333']));
    expect(await screen.findByText('Pool worker')).toBeTruthy();
  });
});

describe('PoolsPage', () => {
  it('lists the pools and the network hashrate of the window', async () => {
    renderWith(<PoolsPage />, { network: 'regtest' });
    expect(await screen.findByText('410 PH/s')).toBeTruthy();
    expect(
      screen.getByText('Who mined the last 144 blocks, read from each coinbase. Pool list from drivechain.dev.'),
    ).toBeTruthy();
    const rows = within(screen.getByRole('table', { name: 'Pools' }))
      .getAllByRole('row')
      .slice(1);
    expect(rows.map((r) => r.textContent?.includes('BIP300 Pool'))).toEqual([true, false]);
    expect(screen.queryByRole('button', { name: 'Row menu' })).toBeNull();

    fireEvent.click(screen.getByRole('radio', { name: '7 d' }));
    expect((await screen.findAllByText(/1000 blocks/)).length).toBeGreaterThan(0);
  });

  it('sets a catalog pool as the target with Mine here', async () => {
    const calls = renderWith(<PoolsPage />, { network: 'ecash', running: true });
    const menus = await waitFor(() => {
      const m = within(screen.getByRole('table', { name: 'Pools' })).getAllByRole('button', { name: 'Row menu' });
      expect(m).toHaveLength(2);
      return m;
    });
    fireEvent.click(menus[0]);
    fireEvent.click(screen.getByRole('menuitem', { name: 'Mine here' }));

    const dialog = await screen.findByRole('dialog', { name: 'Mine here' });
    await submitPassword(dialog, 'wrong', 'Mine here');
    expect(await within(dialog).findByText('Could not change where the work goes: wrong wallet password')).toBeTruthy();
    await submitPassword(dialog, password, 'Mine here');
    await waitFor(() => expect(calls.targets.map((t) => [t.kind, t.poolId])).toEqual([[TargetKind.POOL, 'bip300']]));
    expect(await screen.findByText('Mining here')).toBeTruthy();
  });

  it('opens the custom form for a pool that the catalog does not know', async () => {
    renderWith(<PoolsPage />, { network: 'ecash' });
    const table = await screen.findByRole('table', { name: 'Pools' });
    fireEvent.click(await within(table).findByText('Lone Miners'));
    fireEvent.click(await screen.findByRole('button', { name: 'Mine here' }));
    expect(push).toHaveBeenCalledWith(`/mining?pool=${encodeURIComponent('stratum+tcp://lone.example:3333')}`);
  });

  it('needs a full node', async () => {
    renderWith(<PoolsPage />, { network: 'regtest', light: true });
    expect(await screen.findByText('Pools needs a full node.')).toBeTruthy();
  });
});
