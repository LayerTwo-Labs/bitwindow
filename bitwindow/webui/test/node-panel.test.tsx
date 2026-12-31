import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { NodePanel } from '@/components/node-panel';
import { BitcoinService } from '@/gen/bitcoin/bitcoind/v1alpha/bitcoin_pb';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import {
  BinaryStatusMsgSchema,
  ChainSyncSchema,
  GetSyncStatusResponseSchema,
  OrchestratorService,
} from '@/gen/orchestrator/v1/orchestrator_pb';
import { NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(() => {
  cleanup();
  push.mockReset();
});

const binaries = [
  create(BinaryStatusMsgSchema, { name: 'bitcoind', displayName: 'Bitcoin Core', connected: true, chainLayer: 1, downloaded: true }),
  create(BinaryStatusMsgSchema, { name: 'enforcer', displayName: 'Enforcer', initializing: true, chainLayer: 1, downloaded: true }),
  create(BinaryStatusMsgSchema, { name: 'drivechaind', displayName: 'Drivechaind', connected: true, chainLayer: 1 }),
  create(BinaryStatusMsgSchema, { name: 'thunder', displayName: 'Thunder', connected: true, chainLayer: 2, downloaded: true }),
];

const sync = create(GetSyncStatusResponseSchema, {
  mainchain: create(ChainSyncSchema, { blocks: 122, headers: 122, time: BigInt(Math.floor(Date.now() / 1000) - 240) }),
  enforcer: create(ChainSyncSchema, { blocks: 0, headers: 0 }),
});

function Seed({ children }: { children: ReactNode }) {
  const queryClient = useQueryClient();
  useState(() => {
    queryClient.setQueryData(keys.binaries, binaries);
    queryClient.setQueryData(keys.sync, sync);
  });
  return children;
}

function renderPanel(onClose = vi.fn()) {
  const calls = { stop: [] as string[] };
  const drivechaind = createRouterTransport(({ service }) => {
    service(OrchestratorService, {
      getDatadirNetwork: () => ({ selectedId: 'regtest', selectedName: 'Regtest' }),
      stopBinary: (req) => {
        calls.stop.push(req.name);
        return {};
      },
    });
    service(WalletManagerService, { getNodeMode: () => ({ mode: NodeMode.FULL }) });
    service(BitcoinService, { getNetworkInfo: () => ({ connections: 8 }) });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(BitwindowdService, { getSyncInfo: () => ({ tipBlockHeight: 122n, headerHeight: 122n }) });
  });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <Seed>
        <NodePanel onClose={onClose} />
      </Seed>
    </RpcProvider>,
  );
  return calls;
}

const row = (panel: HTMLElement, title: string) => within(panel).getByRole('button', { name: new RegExp(`^${title}`) });

describe('NodePanel', () => {
  it('lists the network, the programs, the connection and the actions', async () => {
    const onClose = vi.fn();
    renderPanel(onClose);
    const panel = screen.getByRole('region', { name: 'Node' });
    expect(row(panel, 'Bitcoin Core').textContent).toContain('Synced · block 122');
    expect(row(panel, 'Enforcer').textContent).toContain('Starting');
    await waitFor(() => expect(row(panel, 'BitWindow').textContent).toContain('Connected'));
    expect(row(panel, 'Thunder').textContent).toContain('Running');
    expect(await within(panel).findByText('8 connected')).toBeTruthy();
    expect(within(panel).getByText('4 minutes ago')).toBeTruthy();
    expect(await within(panel).findByText('Full node')).toBeTruthy();

    fireEvent.click(row(panel, 'Reset'));
    expect(onClose).toHaveBeenCalled();
    expect(push).toHaveBeenCalledWith('/settings?section=reset');
  });

  it('opens a program with its status, its actions and Stop', async () => {
    const calls = renderPanel();
    fireEvent.click(row(screen.getByRole('region', { name: 'Node' }), 'Bitcoin Core'));
    const panel = await screen.findByRole('region', { name: 'Bitcoin Core' });
    expect(within(panel).getByText('Synced')).toBeTruthy();
    expect(within(panel).getByText('Block 122')).toBeTruthy();
    expect(row(panel, 'Edit bitcoin.conf')).toBeTruthy();
    fireEvent.click(within(panel).getByRole('button', { name: 'Stop' }));
    await waitFor(() => expect(calls.stop).toEqual(['bitcoind']));

    fireEvent.click(within(panel).getByRole('button', { name: 'Back' }));
    fireEvent.click(row(await screen.findByRole('region', { name: 'Node' }), 'BitWindow'));
    const bitwindow = await screen.findByRole('region', { name: 'BitWindow' });
    expect(within(bitwindow).getByText('Drivechaind')).toBeTruthy();
    expect(within(bitwindow).queryByRole('button', { name: 'Stop' })).toBeNull();
  });
});
