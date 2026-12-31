import { create, type MessageInitShape } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ChainMorePage } from '@/components/chain-more';
import { ExplorerService, GetWithdrawalsResponseSchema } from '@/gen/explorer/v1/explorer_pb';
import { type BinaryStatusMsg, BinaryStatusMsgSchema } from '@/gen/orchestrator/v1/orchestrator_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { bundleBanner, chainNodeState, chainNodeStep, formatTimeDifference, niceTimeOffset } from '@/lib/chain-more';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=thunder&tab=more'),
}));

afterEach(() => {
  cleanup();
  push.mockReset();
});

const thunder = (fields: MessageInitShape<typeof BinaryStatusMsgSchema>) =>
  create(BinaryStatusMsgSchema, { name: 'thunder', chainLayer: 2, slot: 9, downloaded: true, ...fields });

function Binaries({ binary, children }: { binary: BinaryStatusMsg; children: React.ReactNode }) {
  const queryClient = useQueryClient();
  useState(() => queryClient.setQueryData(keys.binaries, [binary]));
  return children;
}

function renderPage(binary: BinaryStatusMsg) {
  const transport = createRouterTransport(({ service }) => {
    service(ExplorerService, {
      listBlocks: () => ({ blocks: [{ height: 120, hash: 'ab'.repeat(32), blockTime: BigInt(Math.floor(Date.now() / 1000) - 30) }] }),
      getWithdrawals: () => ({ lastFailedHeight: 0 }),
    });
    service(ThunderService, { callRaw: () => ({ resultJson: JSON.stringify([{}, {}]) }) });
  });
  render(
    <RpcProvider transport={transport}>
      <Binaries binary={binary}>
        <ChainMorePage name="thunder" />
      </Binaries>
    </RpcProvider>,
  );
}

const rows = (group: string) =>
  [...(screen.getByRole('region', { name: group }).querySelector('.grid')?.children ?? [])].map((r) => r.textContent);

describe('chain More lib', () => {
  it('words counts and ages as the Qt wallet does', () => {
    expect(formatTimeDifference(1, 'block')).toBe('1 block');
    expect(formatTimeDifference(-2, 'peer')).toBe('0 peers');
    expect(niceTimeOffset(30_000)).toBe('30 seconds');
    expect(niceTimeOffset(90 * 60_000)).toBe('90 minutes');
    expect(niceTimeOffset(3 * 3600_000)).toBe('3 hours');
  });

  it('words the bundle of the chain', () => {
    const own = create(GetWithdrawalsResponseSchema, {});
    expect(bundleBanner({ own: undefined, current: null, blockCount: 10, unjudged: false })).toBeNull();
    expect(bundleBanner({ own, current: 'ab', blockCount: 10, unjudged: false })).toBe('Bundle: ab');
    expect(bundleBanner({ own, current: null, blockCount: 10, unjudged: true })).toBe('Bundle: Unknown');
    expect(bundleBanner({ own, current: null, blockCount: 10, unjudged: false })).toBe('Bundle: None yet. Waiting for withdrawals.');
    const failed = create(GetWithdrawalsResponseSchema, { lastFailedHeight: 9 });
    expect(bundleBanner({ own: failed, current: null, blockCount: 10, unjudged: false })).toBe('Bundle: None right now. Next in: 3 blocks.');
  });

  it('gives the node state and the next node step', () => {
    expect(chainNodeState(thunder({ connected: true }))).toBeNull();
    expect(chainNodeState(thunder({ initializing: true }))).toBe('Node starting');
    expect(chainNodeState(thunder({ startupError: 'no port' }))).toBe('Node failed to start: no port');
    expect(chainNodeState(thunder({}))).toBe('Node stopped');
    const status = { label: 'Not running', tone: 'neutral' as const };
    expect(chainNodeStep(thunder({}), 'Thunder', status, false, true)).toEqual({ label: 'Start Thunder', action: 'start' });
    expect(chainNodeStep(thunder({ downloaded: false }), 'Thunder', status, false, true)).toEqual({
      label: 'Download Thunder',
      action: 'download',
    });
    expect(chainNodeStep(thunder({}), 'Thunder', { label: 'Downloading', detail: '40%', tone: 'warning' }, true, true)).toEqual({
      label: 'Downloading 40%',
      action: null,
    });
    expect(chainNodeStep(thunder({}), 'Thunder', status, false, false)).toBeNull();
    expect(chainNodeStep(thunder({ connected: true }), 'Thunder', status, false, true)).toBeNull();
  });
});

describe('ChainMorePage', () => {
  it('lists the groups of a stopped chain and dims the rows that need the node', async () => {
    renderPage(thunder({}));
    expect(await screen.findByText('Node stopped')).toBeTruthy();
    expect(rows('Thunder')).toEqual(['Console']);
    expect(rows('Parent Chain')).toEqual(['Transfer', 'Withdrawal Explorer']);
    expect(rows('Node')).toEqual(['Start Thunder', 'Node Settings', 'Edit Configuration', 'View Logs', 'About Thunder']);
    expect(screen.queryByRole('button', { name: 'Console' })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Withdrawal Explorer' }));
    expect(push).toHaveBeenCalledWith('/chain?name=thunder&tab=withdrawals');
    fireEvent.click(screen.getByRole('button', { name: 'View Logs' }));
    expect(push).toHaveBeenCalledWith('/logs?name=thunder');
  });

  it('shows the bundle, blocks, peers and last block of a running chain, and offers Stop', async () => {
    renderPage(thunder({ connected: true, running: true }));
    const status = screen.getByLabelText('Chain status');
    expect(await within(status).findByText('Bundle: None yet. Waiting for withdrawals.')).toBeTruthy();
    expect(await within(status).findByText('120 blocks')).toBeTruthy();
    expect(await within(status).findByText('2 peers')).toBeTruthy();
    expect(await within(status).findByText(/^Last Block: \d+ seconds ago$/)).toBeTruthy();
    expect(rows('Node')[0]).toBe('Stop Thunder');
    fireEvent.click(screen.getByRole('button', { name: 'Console' }));
    expect(push).toHaveBeenCalledWith('/console');
  });

  it('opens About with the version, the slot and the source code', async () => {
    renderPage(thunder({ description: 'A fast sidechain.', version: '0.9', repoUrl: 'https://example.com/thunder' }));
    fireEvent.click(await screen.findByRole('button', { name: 'About Thunder' }));
    const panel = await screen.findByRole('region', { name: 'About Thunder' });
    expect(within(panel).getByText('A fast sidechain.')).toBeTruthy();
    expect(within(panel).getByText('0.9')).toBeTruthy();
    expect(within(panel).getByText('9')).toBeTruthy();
    expect(within(panel).getByText('View Source Code')).toBeTruthy();
  });
});
