import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { DebugWindowPage } from '@/components/debug-window';
import { NetworkStatisticsPage, NetworkStatsCard, PeerCount, PeersCard } from '@/components/network';
import { BitcoinService, Peer_Network, PeerSchema } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BinaryStatusMsgSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/network',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const stats = {
  networkHashrate: 2.5e9,
  difficulty: 4.5,
  peerCount: 2,
  totalBytesReceived: 3n * 1024n * 1024n,
  totalBytesSent: 2048n,
  blockHeight: 321n,
  avgBlockTime: 600,
  networkVersion: 70016,
  subversion: '/Satoshi:28.0.0/',
  connectionsIn: 1,
  connectionsOut: 1,
  bitcoindBandwidth: { processName: 'bitcoind', pid: 4242, connectionCount: 3 },
};

const peers = [
  create(PeerSchema, { id: 1, addr: '10.0.0.2:8333', network: Peer_Network.IPV4, subver: '/A/', bytesReceived: 5000n }),
  create(PeerSchema, {
    id: 7,
    addr: '10.0.0.1:8333',
    network: Peer_Network.IPV4,
    subver: '/B/',
    inbound: true,
    bytesReceived: 100n,
  }),
];

function transports(mode = NodeMode.FULL, failStats = false) {
  const calls = { stats: 0, peers: 0, info: 0 };
  const drivechaind = createRouterTransport(({ service }) => {
    service(WalletManagerService, { getNodeMode: () => ({ mode }) });
    service(BitcoinService, {
      getPeerInfo: () => {
        calls.peers++;
        return { peers };
      },
      getNetworkInfo: () => {
        calls.info++;
        return {
          version: 280000,
          subversion: '/Satoshi:28.0.0/',
          protocolVersion: 70016,
          connections: 2,
          networkActive: true,
        };
      },
    });
    service(OrchestratorService, {
      getMainchainBlockchainInfo: () => ({
        chain: 'regtest',
        blocks: 321,
        headers: 321,
        difficulty: 4.5,
        verificationProgress: 1,
      }),
      getCoreMempoolInfo: () => ({ size: 3n, usage: 900n, totalFee: 0.0001, minRelayTxFee: 0.00001 }),
      getDatadirNetwork: () => ({ selectedId: 'regtest', selectedName: 'Regtest' }),
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      getNetworkStats: () => {
        calls.stats++;
        if (failStats) {
          throw new ConnectError('bitcoind is down', Code.Unavailable);
        }
        return stats;
      },
    });
  });
  return { drivechaind, bitwindowd, calls };
}

const binaries = [
  create(BinaryStatusMsgSchema, {
    name: 'bitcoind',
    displayName: 'Bitcoin Core',
    connected: true,
    port: 18443,
    pid: 11,
    downloaded: true,
    sha256: 'ab'.repeat(32),
    version: '28.0',
  }),
  create(BinaryStatusMsgSchema, { name: 'enforcer', displayName: 'Enforcer', initializing: true, port: 50051 }),
];

function Seed({ children }: { children: ReactNode }) {
  const queryClient = useQueryClient();
  useState(() => queryClient.setQueryData(keys.binaries, binaries));
  return children;
}

function renderWith(ui: ReactNode, t: ReturnType<typeof transports>) {
  render(
    <RpcProvider transport={t.drivechaind} bitwindowdTransport={t.bitwindowd}>
      <Seed>{ui}</Seed>
    </RpcProvider>,
  );
}

function line(label: string, scope: HTMLElement = document.body) {
  return within(scope).getByText(label, { exact: true }).parentElement as HTMLElement;
}

describe('NetworkStatisticsPage', () => {
  it('shows the bandwidth, chain, network and process cards', async () => {
    renderWith(<NetworkStatisticsPage />, transports());
    await screen.findByText('Blockchain');
    expect(line('Block Height').textContent).toContain('321');
    expect(line('Average Block Time').textContent).toContain('10m');
    expect(line('Difficulty').textContent).toBe('Difficulty5');
    expect(line('Network Hashrate').textContent).toContain('2.50 GH/s');
    expect(line('Peers').textContent).toContain('1 out, 1 in');
    expect(line('Subversion').textContent).toContain('/Satoshi:28.0.0/');
    expect(line('Received').textContent).toContain('3.00 MB');
    expect(line('Sent').textContent).toContain('2.00 KB');
    expect(line('Bitcoin Core').textContent).toContain('PID 4242 · 3 connections');
    expect(screen.queryByText('Enforcer')).toBeNull();
    expect(screen.getByText('Auto-refreshing every 5s')).toBeTruthy();
  });

  it('shows the read error with a Retry button', async () => {
    const t = transports(NodeMode.FULL, true);
    renderWith(<NetworkStatisticsPage />, t);
    expect(await screen.findByText('Error loading network statistics. Bitcoind is down')).toBeTruthy();
    const before = t.calls.stats;
    fireEvent.click(screen.getByRole('button', { name: 'Retry' }));
    await waitFor(() => expect(t.calls.stats).toBeGreaterThan(before));
  });

  it('reads nothing in light mode', async () => {
    const t = transports(NodeMode.LIGHT);
    renderWith(<NetworkStatisticsPage />, t);
    await screen.findByText('Error loading network statistics. Network stats need full mode, which runs a local Bitcoin node');
    expect(t.calls.stats).toBe(0);
  });
});

describe('homepage widgets', () => {
  it('shows the connection summary', async () => {
    renderWith(<NetworkStatsCard />, transports());
    await screen.findByText('1 in / 1 out');
    expect(screen.getByText('3.0 MB total')).toBeTruthy();
    expect(screen.getByText('3 conn')).toBeTruthy();
    expect(screen.getByText('PID 4242')).toBeTruthy();
  });

  it('sorts the peers by address and by a click on a header', async () => {
    renderWith(<PeersCard />, transports());
    const table = await screen.findByRole('table', { name: 'Connected peers' });
    await within(table).findByText('10.0.0.1:8333');
    const addresses = () =>
      within(table)
        .getAllByTitle(/^10\.0\.0/)
        .map((e) => e.textContent);
    expect(addresses()).toEqual(['10.0.0.1:8333', '10.0.0.2:8333']);
    expect(screen.getByText('2 peers connected')).toBeTruthy();
    fireEvent.click(within(table).getByRole('columnheader', { name: 'Received' }));
    fireEvent.click(within(table).getByRole('columnheader', { name: /Received/ }));
    expect(addresses()).toEqual(['10.0.0.2:8333', '10.0.0.1:8333']);
  });
});

describe('PeerCount', () => {
  it('lists the peers on a click', async () => {
    renderWith(<PeerCount />, transports());
    const button = await screen.findByRole('button', { name: '2 peers' });
    fireEvent.click(button);
    const list = await screen.findByRole('dialog', { name: 'Peers' });
    await within(list).findByText('Peer id=7 addr=10.0.0.1:8333');
  });

  it('shows no count in light mode', async () => {
    const t = transports(NodeMode.LIGHT);
    renderWith(<PeerCount />, t);
    await waitFor(() => expect(screen.queryByRole('button')).toBeNull());
    expect(t.calls.info).toBe(0);
  });
});

describe('DebugWindowPage', () => {
  it('shows the node information first', async () => {
    renderWith(<DebugWindowPage />, transports());
    await waitFor(() => expect(line('Chain').textContent).toContain('regtest'));
    expect(line('Client version').textContent).toContain('280000');
    expect(line('Network Activity').textContent).toContain('Enabled');
    expect(line('Transaction Count').textContent).toContain('3');
  });

  it('lists the processes with their status', async () => {
    renderWith(<DebugWindowPage />, transports());
    fireEvent.click(screen.getByRole('tab', { name: 'Processes' }));
    const table = screen.getByRole('table', { name: 'Processes' });
    expect(within(table).getByRole('row', { name: /Bitcoin Core/ }).textContent).toContain('Connected');
    expect(within(table).getByRole('row', { name: /Enforcer/ }).textContent).toContain('Initializing');
  });

  it('refreshes the network stats', async () => {
    const t = transports();
    renderWith(<DebugWindowPage />, t);
    fireEvent.click(screen.getByRole('tab', { name: 'Network' }));
    await screen.findByText('Bitcoind Process (PID 4242)');
    expect(line('Total Bytes Received').textContent).toContain('3145728 bytes');
    const before = t.calls.stats;
    fireEvent.click(screen.getByRole('button', { name: 'Refresh' }));
    await waitFor(() => expect(t.calls.stats).toBe(before + 1));
  });

  it('opens the details of a peer', async () => {
    renderWith(<DebugWindowPage />, transports());
    fireEvent.click(screen.getByRole('tab', { name: 'Peers' }));
    const table = await screen.findByRole('table', { name: 'Peers' });
    fireEvent.click(await within(table).findByRole('row', { name: /10\.0\.0\.1:8333/ }));
    const panel = (await screen.findByRole('heading', { name: 'Peer Details' })).parentElement
      ?.parentElement as HTMLElement;
    expect(line('Address', panel).textContent).toContain('10.0.0.1:8333');
    expect(line('Inbound', panel).textContent).toContain('true');
    fireEvent.click(screen.getByRole('button', { name: 'Close' }));
    expect(screen.queryByRole('heading', { name: 'Peer Details' })).toBeNull();
  });

  it('shows the hash of each binary', async () => {
    renderWith(<DebugWindowPage />, transports());
    fireEvent.click(screen.getByRole('tab', { name: 'Binaries' }));
    const table = screen.getByRole('table', { name: 'Binary hashes' });
    const core = within(table).getByRole('row', { name: /Bitcoin Core/ });
    expect(core.textContent).toContain('Downloaded');
    expect(within(core).getByRole('button', { name: 'ab'.repeat(32) })).toBeTruthy();
    expect(within(table).getByRole('row', { name: /Enforcer/ }).textContent).toContain('Not downloaded');
  });
});
