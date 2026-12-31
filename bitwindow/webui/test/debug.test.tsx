import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { DebugWindowPage } from '@/components/debug-window';
import { BitcoinService, Peer_Network, PeerSchema } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { BinaryStatusMsgSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { dartTime } from '@/lib/debug';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/debug',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const peers = [
  create(PeerSchema, {
    id: 7,
    addr: '10.0.0.1:8333',
    network: Peer_Network.IPV4,
    subver: '/Satoshi:29.0.0/',
    inbound: true,
    bytesReceived: 2048n,
    bytesSent: 512n,
    pingTime: { seconds: 0n, nanos: 42_000_000 },
  }),
];

const binaries = [
  create(BinaryStatusMsgSchema, {
    name: 'bitcoind',
    displayName: 'Bitcoin Core',
    connected: true,
    port: 18443,
    downloaded: true,
    sha256: 'ab'.repeat(32),
    version: '28.0',
  }),
  create(BinaryStatusMsgSchema, { name: 'enforcer', displayName: 'Enforcer', initializing: true, port: 50051 }),
];

function transports(failStats = false) {
  const calls = { stats: 0, peers: 0 };
  const drivechaind = createRouterTransport(({ service }) => {
    service(WalletManagerService, { getNodeMode: () => ({ mode: NodeMode.FULL }) });
    service(BitcoinService, {
      getPeerInfo: () => {
        calls.peers++;
        return { peers };
      },
      getNetworkInfo: () => ({ version: 280000, subversion: '/Satoshi:28.0.0/', protocolVersion: 70016, networkActive: true }),
    });
    service(BitcoinConfService, { getBitcoinConfig: () => ({ detectedDataDir: '/data/core', rpcPort: 18444 }) });
    service(OrchestratorService, {
      getMainchainBlockchainInfo: () => ({ chain: 'regtest', blocks: 321, headers: 321, difficulty: 4.5, verificationProgress: 1 }),
      getCoreMempoolInfo: () => ({ size: 3n, usage: 900n, totalFee: 0.0001, minRelayTxFee: 0.00001 }),
    });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(BitwindowdService, {
      getNetworkStats: () => {
        calls.stats++;
        if (failStats) {
          throw new ConnectError('bitcoind is down', Code.Unavailable);
        }
        return {
          peerCount: 2,
          connectionsIn: 1,
          connectionsOut: 1,
          blockHeight: 321n,
          avgBlockTime: 600,
          difficulty: 4.5,
          totalBytesReceived: 3145728n,
          totalBytesSent: 2048n,
          networkVersion: 70016,
          bitcoindBandwidth: { processName: 'bitcoind', pid: 4242, connectionCount: 3 },
        };
      },
    });
  });
  return { drivechaind, bitwindowd, calls };
}

function Seed({ children }: { children: ReactNode }) {
  const queryClient = useQueryClient();
  useState(() => queryClient.setQueryData(keys.binaries, binaries));
  return children;
}

function renderPage(t = transports()) {
  render(
    <RpcProvider transport={t.drivechaind} bitwindowdTransport={t.bitwindowd}>
      <Seed>
        <DebugWindowPage />
      </Seed>
    </RpcProvider>,
  );
  return t;
}

/** The value at the right of a label. */
function value(label: string, scope: HTMLElement = document.body): string {
  const labels = within(scope)
    .getAllByText(label, { exact: true })
    .filter((el) => el.tagName === 'SPAN' && el.nextElementSibling !== null);
  expect(labels).toHaveLength(1);
  return labels[0].nextElementSibling?.textContent ?? '';
}

const tab = (name: string) => fireEvent.click(screen.getByRole('tab', { name }));

describe('DebugWindowPage', () => {
  it('shows the node information in cards first', async () => {
    renderPage();
    await waitFor(() => expect(value('Chain')).toBe('regtest'));
    expect(screen.getByRole('heading', { name: 'General Info' })).toBeTruthy();
    expect(value('Client Version')).toBe('280000');
    expect(value('Datadir')).toBe('/data/core');
    expect(value('Network Activity')).toBe('Enabled');
    expect(value('Transaction Count')).toBe('3');
  });

  it('lists the processes with their state', async () => {
    renderPage();
    tab('Processes');
    const list = await screen.findByRole('list', { name: 'Processes' });
    await within(list).findByText('bitcoind · Port 18444');
    const [core, enforcer] = within(list).getAllByRole('listitem');
    expect(core.textContent).toBe('Bitcoin Corebitcoind · Port 18444Connected');
    expect(enforcer.textContent).toContain('Initializing');
  });

  it('refreshes the network stats and shows a failed read', async () => {
    const t = renderPage();
    tab('Network');
    await screen.findByRole('heading', { name: 'Bitcoind Process (PID 4242)' });
    expect(value('Total Bytes Received')).toBe('3145728 bytes');
    const before = t.calls.stats;
    fireEvent.click(screen.getByRole('button', { name: 'Refresh' }));
    await waitFor(() => expect(t.calls.stats).toBe(before + 1));
  });

  it('says why the network stats did not load', async () => {
    renderPage(transports(true));
    tab('Network');
    expect((await screen.findByRole('alert')).textContent).toBe('Failed to load network statistics. Bitcoind is down.');
  });

  it('opens the panel of a peer', async () => {
    renderPage();
    tab('Peers');
    const row = await screen.findByRole('button', { name: /10\.0\.0\.1:8333/ });
    expect(row.textContent).toBe('10.0.0.1:8333/Satoshi:29.0.0/ · Inbound42 ms');
    fireEvent.click(row);
    const panel = screen.getByRole('region', { name: 'Peer 7' });
    expect(value('Connection', panel)).toBe('Inbound');
    expect(value('Received', panel)).toBe('2.00 KB');
    expect(value('Transport Protocol', panel)).toBeTruthy();
    expect(within(panel).queryByText('Bytes Sent')).toBeNull();
    fireEvent.click(within(panel).getByRole('button', { name: 'Close' }));
    expect(screen.queryByRole('region', { name: 'Peer 7' })).toBeNull();
  });

  it('shows the hash of a binary in its panel', () => {
    renderPage();
    tab('Binaries');
    const list = screen.getByRole('list', { name: 'Binary Hashes' });
    fireEvent.click(within(list).getByRole('button', { name: /Bitcoin Core/ }));
    const panel = screen.getByRole('region', { name: 'Bitcoin Core' });
    expect(value('SHA256 Hash', panel)).toBe('ab'.repeat(32));
    expect(within(panel).getByRole('button', { name: 'Copy Hash' })).toBeTruthy();
    expect(within(list).getAllByRole('listitem')[1].textContent).toBe('EnforcerNot downloaded');
  });

  it('shows the console', () => {
    renderPage();
    tab('Console');
    expect(screen.getByRole('textbox', { name: 'Command' })).toBeTruthy();
  });
});

describe('dartTime', () => {
  it('prints a local time as the Flutter debug window does', () => {
    expect(dartTime(new Date(2026, 11, 28, 9, 5, 4, 7))).toBe('2026-12-28 09:05:04.007');
  });
});
