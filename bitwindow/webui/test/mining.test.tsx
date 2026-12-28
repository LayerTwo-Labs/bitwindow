import { Code, ConnectError, createRouterTransport, } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useEffect } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MiningPage } from '@/components/mining';
import { NewBlockButton } from '@/components/mining-regtest';
import { MiningProvider } from '@/components/mining-store';
import { PoolsPage } from '@/components/pools';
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

type Calls = { mined: { address: string; blocks: number }[]; stratum: string[]; targets: Target[]; failNext: boolean };

function gate(calls: Calls) {
  if (calls.failNext) {
    calls.failNext = false;
    throw new ConnectError('wallet is locked', Code.FailedPrecondition);
  }
}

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
      getBitcoinNetworkInfo: () => {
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
      getNodeMode: () => ({ mode: setup.light ? NodeMode.LIGHT : NodeMode.FULL }),
    });
    service(MiningService, {
      generateToAddress: (req) => {
        gate(calls);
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
      startStratum: () => {
        gate(calls);
        calls.stratum.push('start');
        running = true;
        return {};
      },
      stopStratum: () => {
        gate(calls);
        calls.stratum.push('stop');
        running = false;
        return {};
      },
      setTarget: (req) => {
        gate(calls);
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
  const calls: Calls = { mined: [], stratum: [], targets: [], failNext: false };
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

describe('regtest mining', () => {
  it('mines one block to the receive address after a failed try', async () => {
    const calls = renderWith(<MiningPage />, { network: 'regtest' });
    const find = await screen.findByRole('button', { name: 'Find Next Block' });
    await waitFor(() => expect((find as HTMLButtonElement).disabled).toBe(false));
    calls.failNext = true;
    fireEvent.click(find);
    expect((await screen.findAllByText('Could not mine a block: wallet is locked')).length).toBeGreaterThan(0);
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(calls.mined).toEqual([]);

    await waitFor(() => expect((find as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(find);
    await waitFor(() => expect(calls.mined).toHaveLength(1));
    expect(calls.mined).toEqual([{ address: `bcrt1p${AddressType.TAPROOT}`, blocks: 1 }]);
    expect(screen.getByText('Blocks Found').parentElement?.textContent).toBe('1Blocks Found');
  });

  it('mines a block from New Block in the status bar', async () => {
    const calls = renderWith(null, { network: 'regtest' });
    const button = await screen.findByRole('button', { name: 'New Block' });
    await waitFor(() => expect((button as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(button);
    await waitFor(() => expect(calls.mined).toHaveLength(1));
  });

  it('waits for the enforcer', async () => {
    renderWith(<MiningPage />, { network: 'regtest', enforcer: false });
    expect(await screen.findByText('Waiting for the enforcer')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Find Next Block' }) as HTMLButtonElement).disabled).toBe(true);
    expect((screen.getByRole('button', { name: 'New Block' }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('starts auto-mine at once from its panel', async () => {
    renderWith(<MiningPage />, { network: 'regtest' });
    fireEvent.click(await screen.findByRole('button', { name: /Find a Block Automatically/ }));
    const panel = screen.getByRole('region', { name: 'Automatic Blocks' });
    fireEvent.change(within(panel).getByLabelText('Seconds Between Two Blocks'), { target: { value: '5' } });
    const toggle = within(panel).getByRole('switch', { name: 'Find a Block Automatically' });
    fireEvent.click(within(toggle).getByRole('button'));
    await waitFor(() => expect(toggle.getAttribute('aria-checked')).toBe('true'));
    expect(await screen.findByText('Every 5 seconds')).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();

    fireEvent.click(within(toggle).getByRole('button'));
    expect(toggle.getAttribute('aria-checked')).toBe('false');
  });

  it('gives a typed interval to the miner when the panel closes', async () => {
    renderWith(<MiningPage />, { network: 'regtest' });
    fireEvent.click(await screen.findByRole('button', { name: /Find a Block Automatically/ }));
    const panel = screen.getByRole('region', { name: 'Automatic Blocks' });
    fireEvent.change(within(panel).getByLabelText('Seconds Between Two Blocks'), { target: { value: '7' } });
    fireEvent.click(within(panel).getByRole('button', { name: 'Close' }));
    expect(await screen.findByText('Every 7 seconds')).toBeTruthy();
  });

  it('sends a network with no Mining tab back to the overview', async () => {
    renderWith(<MiningPage />, { network: 'mainnet' });
    await waitFor(() => expect(replace).toHaveBeenCalledWith('/'));
    expect(screen.queryByRole('button', { name: 'New Block' })).toBeNull();
  });
});

describe('regtest bootstrap', () => {
  it('mines a fresh chain to coinbase maturity with one click', async () => {
    const calls = renderWith(<MiningPage />, { network: 'regtest', height: 95 });
    const find = await screen.findByRole('button', { name: 'Find Next Block' });
    await waitFor(() => expect((find as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(find);
    await waitFor(() => expect(calls.mined.map((c) => c.blocks)).toEqual([6, 1]));
    expect(await screen.findByText('7')).toBeTruthy();
  });
});

describe('regtest bootstrap with a failed sync probe', () => {
  it('mines one block', async () => {
    const calls = renderWith(<MiningPage />, { network: 'regtest', height: 0, syncError: 'Bitcoin Core does not answer' });
    const find = await screen.findByRole('button', { name: 'Find Next Block' });
    await waitFor(() => expect((find as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(find);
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

/** The Stratum Server card in the right column. */
async function stratumCard(): Promise<HTMLElement> {
  const head = await screen.findByRole('heading', { name: 'Stratum Server' });
  const card = head.closest('section');
  if (!card) {
    throw new Error('no Stratum Server card');
  }
  return card;
}

describe('Stratum mining', () => {
  it('stops the server after a failed try', async () => {
    const calls = renderWith(<MiningPage />, { network: 'ecash', running: true });
    expect(await screen.findByText('6.02 TH/s')).toBeTruthy();
    const card = await stratumCard();
    await within(card).findByText('Running');
    calls.failNext = true;
    fireEvent.click(within(card).getByRole('button', { name: 'Stop' }));
    expect((await screen.findAllByText('Could not stop the stratum server: wallet is locked')).length).toBeGreaterThan(0);
    expect(screen.queryByRole('dialog')).toBeNull();
    fireEvent.click(within(card).getByRole('button', { name: 'Stop' }));
    await waitFor(() => expect(calls.stratum).toEqual(['stop']));
    expect(await within(card).findByText('Stopped')).toBeTruthy();
  });

  it('sets a catalog pool as the target from the Pools panel', async () => {
    const calls = renderWith(<MiningPage />, { network: 'ecash', running: true });
    const card = await stratumCard();
    fireEvent.click(await within(card).findByRole('button', { name: /^Pools/ }));
    const panel = screen.getByRole('region', { name: 'Pools' });
    fireEvent.change(within(panel).getByPlaceholderText('Search pools'), { target: { value: 'drive' } });
    expect(within(panel).getAllByRole('option')).toHaveLength(1);
    fireEvent.click(within(panel).getByRole('button', { name: /Drivenet Pool/ }));
    await waitFor(() => expect(calls.targets.map((t) => [t.kind, t.poolId])).toEqual([[TargetKind.POOL, 'drivenet']]));
    expect(screen.queryByRole('region', { name: 'Pools' })).toBeNull();
    expect(await within(await stratumCard()).findByRole('button', { name: /^Drivenet Pool/ })).toBeTruthy();
  });

  it('sends a custom pool with its pool password before it starts the server', async () => {
    const calls = renderWith(<MiningPage />, { network: 'ecash' });
    const card = await stratumCard();
    fireEvent.click(within(card).getByRole('button', { name: /^Custom Pool/ }));
    const panel = screen.getByRole('region', { name: 'Custom Pool' });
    fireEvent.change(within(panel).getByLabelText('Pool Address'), {
      target: { value: ' stratum+tcp://mine.example:3333 ' },
    });
    fireEvent.change(within(panel).getByLabelText('Worker'), { target: { value: 'me.rig' } });
    fireEvent.change(within(panel).getByLabelText('Password'), { target: { value: 'secret' } });
    fireEvent.click(within(panel).getByRole('button', { name: 'Mine to This Pool' }));
    await waitFor(() =>
      expect(calls.targets.map((t) => [t.kind, t.url, t.worker, t.password])).toEqual([
        [TargetKind.CUSTOM, 'stratum+tcp://mine.example:3333', 'me.rig', 'secret'],
      ]),
    );
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Custom Pool' })).toBeNull());
    fireEvent.click(within(await stratumCard()).getByRole('button', { name: 'Start' }));
    await waitFor(() => expect(calls.stratum).toEqual(['start']));
  });

  it('keeps a saved custom pool as it is when the form does not change', async () => {
    const calls = renderWith(<MiningPage />, {
      network: 'ecash',
      target: { kind: TargetKind.CUSTOM, url: 'stratum+tcp://saved.example:3333', worker: 'me.rig' },
    });
    const card = await stratumCard();
    fireEvent.click(await within(card).findByRole('button', { name: /^Custom Pool.*saved\.example/ }));
    const panel = screen.getByRole('region', { name: 'Custom Pool' });
    await waitFor(() =>
      expect((within(panel).getByLabelText('Pool Address') as HTMLInputElement).value).toBe(
        'stratum+tcp://saved.example:3333',
      ),
    );
    expect((within(panel).getByLabelText('Password') as HTMLInputElement).value).toBe('');
    fireEvent.click(within(panel).getByRole('button', { name: 'Mine to This Pool' }));
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Custom Pool' })).toBeNull());
    fireEvent.click(within(await stratumCard()).getByRole('button', { name: 'Start' }));
    await waitFor(() => expect(calls.stratum).toEqual(['start']));
    expect(calls.targets).toEqual([]);
  });

  it('opens the custom form with the pool of the link', async () => {
    search = new URLSearchParams({ pool: 'stratum+tcp://lone.example:3333' });
    renderWith(<MiningPage />, { network: 'ecash' });
    const panel = await screen.findByRole('region', { name: 'Custom Pool' });
    expect((within(panel).getByLabelText('Pool Address') as HTMLInputElement).value).toBe(
      'stratum+tcp://lone.example:3333',
    );
  });

  it('opens a miner and the explanation of a number', async () => {
    renderWith(<MiningPage />, { network: 'ecash', running: true });
    fireEvent.click(await screen.findByRole('button', { name: /^Best Share/ }));
    const info = screen.getByRole('region', { name: 'Best Share' });
    expect(within(info).getByText(/The closest your miner came to a block/)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'About the Hashrate' }));
    expect(screen.getByRole('region', { name: 'Hashrate' })).toBeTruthy();
    expect(screen.queryByRole('region', { name: 'Best Share' })).toBeNull();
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
    const panel = await screen.findByRole('region', { name: 'Custom Pool' });
    await waitFor(() =>
      expect((within(panel).getByLabelText('Pool Address') as HTMLInputElement).value).toBe(
        'stratum+tcp://lone.example:3333',
      ),
    );
    fireEvent.click(within(panel).getByRole('button', { name: 'Mine to This Pool' }));
    await waitFor(() => expect(calls.targets.map((t) => t.url)).toEqual(['stratum+tcp://lone.example:3333']));
    expect(await screen.findByText('Pool Worker')).toBeTruthy();
  });
});

describe('PoolsPage', () => {
  const poolRows = () => within(screen.getByRole('list', { name: 'Pools on the Network' })).getAllByRole('listitem');

  it('lists the pools and the network hashrate of the window', async () => {
    renderWith(<PoolsPage />, { network: 'regtest' });
    expect(await screen.findByText('410 PH/s')).toBeTruthy();
    expect(
      screen.getByText('Who mined the last 144 blocks, read from each coinbase. Pool list from drivechain.dev.'),
    ).toBeTruthy();
    expect(poolRows().map((r) => r.textContent?.includes('BIP300 Pool'))).toEqual([true, false]);

    fireEvent.click(screen.getAllByRole('tab')[2]);
    expect((await screen.findAllByText(/1000 blocks/)).length).toBeGreaterThan(0);
  });

  it('sets a catalog pool as the target with Mine Here', async () => {
    const calls = renderWith(<PoolsPage />, { network: 'ecash', running: true });
    await waitFor(() => expect(poolRows()).toHaveLength(2));
    fireEvent.click(within(poolRows()[0]).getByRole('button'));
    const panel = await screen.findByRole('region', { name: 'BIP300 Pool' });
    calls.failNext = true;
    fireEvent.click(await within(panel).findByRole('button', { name: 'Mine Here' }));
    expect(await within(panel).findByText('Could not change where the work goes: wallet is locked')).toBeTruthy();
    fireEvent.click(within(panel).getByRole('button', { name: 'Mine Here' }));
    await waitFor(() => expect(calls.targets.map((t) => [t.kind, t.poolId])).toEqual([[TargetKind.POOL, 'bip300']]));
    expect(await within(panel).findByRole('button', { name: 'Mining here' })).toBeTruthy();
    expect(within(poolRows()[0]).getByText(/^Mining here · /)).toBeTruthy();
  });

  it('opens the custom form for a pool that the catalog does not know', async () => {
    renderWith(<PoolsPage />, { network: 'ecash' });
    fireEvent.click(await screen.findByRole('button', { name: /Lone Miners/ }));
    const panel = await screen.findByRole('region', { name: 'Lone Miners' });
    fireEvent.click(await within(panel).findByRole('button', { name: 'Mine Here' }));
    expect(push).toHaveBeenCalledWith(`/mining?pool=${encodeURIComponent('stratum+tcp://lone.example:3333')}`);
  });

  it('needs a full node', async () => {
    renderWith(<PoolsPage />, { network: 'regtest', light: true });
    expect(await screen.findByText('Pools needs a full node.')).toBeTruthy();
  });
});
