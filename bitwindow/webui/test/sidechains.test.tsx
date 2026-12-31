import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { act, cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { drivechainRowPage, SidechainsPage } from '@/components/sidechains';
import { DrivechainEventKind, DrivechainService, ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { BinaryStatusMsgSchema, GetSyncStatusResponseSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/sidechains/withdrawal-admin',
  useSearchParams: () => new URLSearchParams('slot=9'),
}));

afterEach(cleanup);

const _consensus = `${'00'.repeat(31)}ff`;
const _m6id = `ff${'00'.repeat(31)}`;
// The next gated call fails one time.
let failNext = false;

function _gate() {
  if (failNext) {
    failNext = false;
    throw new ConnectError('wallet is locked', Code.FailedPrecondition);
  }
}

const binaries = [
  create(BinaryStatusMsgSchema, { name: 'bitcoind', displayName: 'Bitcoin Core', chainLayer: 1 }),
  create(BinaryStatusMsgSchema, { name: 'thunder', displayName: 'Thunder', chainLayer: 2, slot: 9 }),
];

function Seed({ children }: { children: ReactNode }) {
  const queryClient = useQueryClient();
  useState(() => queryClient.setQueryData(keys.binaries, binaries));
  return children;
}

function renderWith(ui: ReactNode, { drivechaind = createRouterTransport(() => {}), bitwindowd = createRouterTransport(() => {}) }) {
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <Seed>{ui}</Seed>
    </RpcProvider>,
  );
}

describe('SidechainsPage', () => {
  it('keeps the page open when a new block puts the enforcer one block behind', async () => {
    const drivechaind = createRouterTransport(({ service }) => {
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    });
    const bitwindowd = createRouterTransport(({ service }) => {
      service(DrivechainService, { listSidechains: () => ({ sidechains: [{ slot: 9, title: 'Thunder' }] }) });
    });
    const enforcer = create(BinaryStatusMsgSchema, { name: 'enforcer', connected: true });
    const sync = (blocks: number, headers: number) => create(GetSyncStatusResponseSchema, { enforcer: { blocks, headers } });
    let setSync: (blocks: number, headers: number) => void = () => {};
    function SeedSync({ children }: { children: ReactNode }) {
      const queryClient = useQueryClient();
      useState(() => {
        queryClient.setQueryData(keys.binaries, [enforcer]);
        queryClient.setQueryData(keys.sync, sync(5, 10));
      });
      setSync = (blocks, headers) => queryClient.setQueryData(keys.sync, sync(blocks, headers));
      return children;
    }
    render(
      <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
        <SeedSync>
          <SidechainsPage />
        </SeedSync>
      </RpcProvider>,
    );

    expect(await screen.findByText('The enforcer sync is not complete')).toBeTruthy();
    act(() => setSync(10, 10));
    expect((await screen.findAllByRole('heading', { name: 'Other Actions' })).length).toBeGreaterThan(0);
    act(() => setSync(10, 11));
    expect(screen.queryByText('The enforcer sync is not complete')).toBeNull();
    expect(screen.getAllByRole('heading', { name: 'Other Actions' }).length).toBeGreaterThan(0);
  });
});

describe('Drivechain page', () => {
  const twoEvents = [
    { kind: DrivechainEventKind.DEPOSIT, slot: 9, sidechainName: 'Thunder', blockHeight: 300, amountSatoshi: 40_000_000n, txid: 'ab'.repeat(32), blockHash: 'cd'.repeat(32) },
    { kind: DrivechainEventKind.BMM_BLOCK, slot: 2, sidechainName: 'BitNames', blockHeight: 299 },
  ];

  function renderPage(events = twoEvents) {
    const drivechaind = createRouterTransport(({ service }) => {
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    });
    const bitwindowd = createRouterTransport(({ service }) => {
      service(DrivechainService, {
        listSidechains: () => ({
          sidechains: [create(ListSidechainsResponse_SidechainSchema, { slot: 9, title: 'Thunder', balanceSatoshi: 150_000_000n, nversion: 1 })],
        }),
        listDrivechainActivity: () => ({ events }),
      });
    });
    renderWith(<SidechainsPage />, { drivechaind, bitwindowd });
  }

  it('lists the events of the chain filter and opens a receipt', async () => {
    renderPage();
    const list = await screen.findByRole('list', { name: 'Drivechain Activity' });
    expect(within(list).getAllByRole('listitem')).toHaveLength(1);
    fireEvent.click(within(list).getByRole('button', { name: /Deposit/ }));
    const panel = await screen.findByRole('complementary', { name: 'Panel' });
    expect(within(panel).getByRole('button', { name: 'View in Explorer' })).toBeTruthy();
  });

  it('draws one page of a long list at first', async () => {
    const many = Array.from({ length: 5000 }, (_, i) => ({
      kind: DrivechainEventKind.DEPOSIT,
      slot: 9,
      sidechainName: 'Thunder',
      blockHeight: 5000 - i,
      amountSatoshi: 1_000n,
      txid: i.toString(16).padStart(64, '0'),
      blockHash: 'cd'.repeat(32),
    }));
    renderPage(many);
    const list = await screen.findByRole('list', { name: 'Drivechain Activity' });
    expect(within(list).getAllByRole('listitem')).toHaveLength(drivechainRowPage);
    expect(drivechainRowPage).toBeLessThan(100);
  });

  it('dims the tools that need a backend the web app does not have', async () => {
    renderPage();
    await screen.findAllByRole('heading', { name: 'Other Actions' });
    const side = screen.getByRole('complementary', { name: 'Side' });
    expect(within(side).queryByRole('button', { name: /Fast Withdrawal/ })).toBeNull();
    expect(within(side).queryByRole('button', { name: /^BMM/ })).toBeNull();
    expect(within(side).getByRole('button', { name: /Withdrawal Explorer/ })).toBeTruthy();
  });

  it('opens the sidechain of the chain filter from All Sidechains', async () => {
    renderPage();
    await screen.findAllByRole('heading', { name: 'Other Actions' });
    fireEvent.click(within(screen.getByRole('complementary', { name: 'Side' })).getByRole('button', { name: /All Sidechains/ }));
    const panel = await screen.findByRole('region', { name: 'Thunder' });
    expect(await within(panel).findByText('Coins on eCash')).toBeTruthy();
    expect(within(panel).getByText('1.5000,0000 ECX')).toBeTruthy();
    fireEvent.click(within(panel).getByRole('button', { name: 'Back' }));
    expect(await screen.findByRole('region', { name: 'All Sidechains' })).toBeTruthy();
  });
});
