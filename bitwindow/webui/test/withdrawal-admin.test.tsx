import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { WithdrawalAdminPage } from '@/components/withdrawal-admin';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { M4Service, VotePolicy } from '@/gen/m4/v1/m4_pb';
import { BinaryStatusMsgSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { shortId } from '@/lib/format';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import { txidOrder } from '@/lib/sidechain-admin';

const replace = vi.fn();
let search = 'slot=9';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace, back: vi.fn() }),
  usePathname: () => '/sidechains/withdrawal-admin',
  useSearchParams: () => new URLSearchParams(search),
}));

afterEach(() => {
  cleanup();
  replace.mockClear();
  search = 'slot=9';
});

const consensus = `${'00'.repeat(31)}ff`;
const m6id = `ff${'00'.repeat(31)}`;
let failNext = false;

function gate() {
  if (failNext) {
    failNext = false;
    throw new ConnectError('wallet is locked', Code.FailedPrecondition);
  }
}

function Seed({ children }: { children: ReactNode }) {
  const queryClient = useQueryClient();
  useState(() =>
    queryClient.setQueryData(keys.binaries, [
      create(BinaryStatusMsgSchema, { name: 'thunder', displayName: 'Thunder', chainLayer: 2, slot: 9 }),
    ]),
  );
  return children;
}

function renderAdmin({ network = 'regtest', bundles = 1 } = {}) {
  const changes: string[] = [];
  const drivechaind = createRouterTransport(({ service }) => {
    service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: network }) });
  });
  const pending = { m6id: consensus, sidechainId: 9, status: 'pending', age: 2, maxAge: 10, blocksLeft: 8, blockHeight: 300 };
  const paid = { m6id: m6id, sidechainId: 9, status: 'succeeded', blockHeight: 200 };
  const bitwindowd = createRouterTransport(({ service }) => {
    service(DrivechainService, {
      listSidechains: () => ({ sidechains: [{ slot: 9, title: 'Thunder' }, { slot: 40, title: 'Other' }] }),
      listWithdrawals: (req) => ({ bundles: req.sidechainId === 9 ? (bundles === 1 ? [pending] : [pending, paid]) : [] }),
    });
    service(M4Service, {
      getVotes: () => ({ policy: VotePolicy.UPVOTE_KNOWN, upvotes: [] }),
      getM4History: () => ({
        history: [
          {
            blockHash: 'h1',
            blockHeight: 1306,
            votes: [
              { sidechainSlot: 9, voteType: 'upvote', bundleHash: m6id },
              { sidechainSlot: 9, voteType: 'alarm', bundleHash: consensus },
              { sidechainSlot: 9, voteType: 'abstain' },
              { sidechainSlot: 40, voteType: 'upvote', bundleHash: consensus },
            ],
          },
          { blockHash: 'h2', blockHeight: 1305, votes: [] },
        ],
      }),
      setVotePolicy: (req) => {
        gate();
        changes.push(`policy ${req.policy}`);
        return {};
      },
      setBundleUpvote: (req) => {
        gate();
        changes.push(`upvote ${req.sidechainSlot} ${req.m6id}`);
        return {};
      },
    });
  });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <Seed>
        <WithdrawalAdminPage />
      </Seed>
    </RpcProvider>,
  );
  return changes;
}

const panel = (name: string) => screen.getByRole('region', { name });

describe('WithdrawalAdminPage', () => {
  it('lists the sidechains with their pending bundles and votes', async () => {
    search = '';
    renderAdmin();
    const list = await screen.findByRole('list', { name: 'Active Sidechains' });
    await waitFor(() => expect(within(list).getAllByRole('listitem')[0].textContent).toContain('1 bundle waits for votes'));
    const rows = within(list).getAllByRole('listitem').map((r) => r.textContent);
    expect(rows[0]).toContain('Thunder');
    expect(rows[0]).toContain('Upvote Own');
    expect(rows[1]).toContain('Other · Slot 40');
    expect(rows[1]).toContain('No withdrawal bundles pending');
  });

  it('opens the sidechain of the slot param with its one bundle, and upvotes it after a failed try', async () => {
    const changes = renderAdmin();
    await waitFor(() => expect(within(panel('Thunder')).getByText('Age')).toBeTruthy());
    const thunder = panel('Thunder');
    expect(within(thunder).getByText(shortId(txidOrder(consensus)))).toBeTruthy();
    expect(within(thunder).getByText('2 of 10 blocks')).toBeTruthy();
    expect(within(thunder).getByText('Upvote bundles from this node')).toBeTruthy();

    failNext = true;
    fireEvent.click(within(thunder).getByRole('button', { name: /^Upvote$/ }));
    expect(await within(thunder).findByText('Could not set the upvote: wallet is locked')).toBeTruthy();
    fireEvent.click(within(thunder).getByRole('button', { name: /^Upvote$/ }));
    await waitFor(() => expect(changes).toEqual([`upvote 9 ${consensus}`]));

    expect(within(thunder).getByRole('heading', { name: 'Vote History' })).toBeTruthy();
    expect(within(thunder).getByText('No votes for this sidechain')).toBeTruthy();
  });

  it('pushes a bundle from the list of more bundles', async () => {
    renderAdmin({ bundles: 2 });
    const thunder = await waitFor(() => panel('Thunder'));
    expect(await within(thunder).findByRole('heading', { name: 'Pending Withdrawals' })).toBeTruthy();
    fireEvent.click(within(thunder).getByRole('button', { name: /8 blocks left/ }));
    expect(within(panel('Thunder')).getByText('Blocks Left')).toBeTruthy();
    fireEvent.click(within(panel('Thunder')).getByRole('button', { name: 'Back' }));
    expect(within(panel('Thunder')).getByRole('heading', { name: 'Pending Withdrawals' })).toBeTruthy();
  });

  it('sets the default vote after a failed try', async () => {
    search = '';
    const changes = renderAdmin();
    fireEvent.click(await screen.findByRole('button', { name: 'Default Vote for All Sidechains' }));
    const policy = panel('Default Vote');
    await waitFor(() =>
      expect(within(policy).getByRole('option', { selected: true }).textContent).toContain('Upvote Bundles from This Node'),
    );
    failNext = true;
    fireEvent.click(within(policy).getByRole('button', { name: /Abstain/ }));
    expect(await within(policy).findByText('Could not set the default vote: wallet is locked')).toBeTruthy();
    fireEvent.click(within(policy).getByRole('button', { name: /Abstain/ }));
    await waitFor(() => expect(changes).toEqual([`policy ${VotePolicy.ABSTAIN}`]));
  });

  it('shows the votes of a block in a panel', async () => {
    search = '';
    renderAdmin();
    const history = await screen.findByRole('list', { name: 'Vote History' });
    const rows = within(history).getAllByRole('listitem');
    expect(rows[0].textContent).toContain('Block 1 306');
    expect(rows[0].textContent).toContain('Thunder, Other · Slot 40');
    expect(rows[0].textContent).toContain('4 votes');
    expect(rows[1].textContent).toContain('No withdrawal votes recorded');
    fireEvent.click(within(rows[0]).getByRole('button'));
    const block = panel('Block 1 306');
    expect(within(block).getByText(`Bundle ${shortId(m6id)}`)).toBeTruthy();
    expect(within(block).getByText('Alarm').className).toContain('text-negative');
    expect(within(block).getByText('Abstain')).toBeTruthy();
  });

  it('keeps the slot param in step with the open sidechain', async () => {
    search = '';
    renderAdmin();
    const list = await screen.findByRole('list', { name: 'Active Sidechains' });
    fireEvent.click(within(list).getAllByRole('button')[0]);
    expect(replace).toHaveBeenLastCalledWith('/sidechains/withdrawal-admin?slot=9');
    fireEvent.click(within(panel('Thunder')).getByRole('button', { name: 'Close' }));
    expect(replace).toHaveBeenLastCalledWith('/sidechains/withdrawal-admin');
  });

  it('explains M4 on a network with no sidechains', async () => {
    renderAdmin({ network: 'mainnet' });
    expect(await screen.findByText('Unlock M4 Features with BIP300')).toBeTruthy();
  });
});
