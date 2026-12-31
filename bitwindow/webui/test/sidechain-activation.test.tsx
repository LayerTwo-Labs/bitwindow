import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { SidechainActivationPage } from '@/components/sidechain-proposals';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { notifications } from '@/lib/notifications';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/sidechains',
  useSearchParams: () => new URLSearchParams('view=activation'),
}));

afterEach(cleanup);

const ctip = 'ab'.repeat(32);

function renderPage(propose: (req: { slot: number; title: string; version: number }) => { message: string }) {
  const bitwindowd = createRouterTransport(({ service }) => {
    service(DrivechainService, {
      listSidechainProposals: () => ({
        proposals: [
          { slot: 3, title: 'Old', voteCount: 4, activationThreshold: 6, proposalAge: 2, proposalHeight: 120, dataHash: 'cd' },
          { slot: 9, title: 'Thunder 2', voteCount: 1, proposalAge: 1_200, proposalHeight: 130, dataHash: 'ef' },
        ],
      }),
      listSidechains: () => ({
        sidechains: [
          { slot: 9, title: 'Thunder', chaintipTxid: ctip },
          { slot: 2, title: 'BitNames', chaintipTxid: '' },
        ],
      }),
      proposeSidechain: (req) => propose(req),
    });
  });
  const wrap = (ui: ReactNode) => (
    <RpcProvider transport={createRouterTransport(() => {})} bitwindowdTransport={bitwindowd}>
      {ui}
    </RpcProvider>
  );
  render(wrap(<SidechainActivationPage />));
}

const rows = (name: string) =>
  within(screen.getByRole('list', { name }))
    .getAllByRole('listitem')
    .map((li) => li.textContent);

describe('SidechainActivationPage', () => {
  it('lists the proposals and the active sidechains, sorted by slot', async () => {
    renderPage(() => ({ message: '' }));
    await screen.findByRole('list', { name: 'Pending Sidechain Proposals' });
    expect(rows('Pending Sidechain Proposals')).toEqual([
      'Old4 of 6Slot 3 · 2 blocksvotes',
      'Thunder 21Slot 9 · Replacement · 1 200 blocksvotes',
    ]);
    await screen.findByRole('list', { name: 'Active Sidechains' });
    expect(rows('Active Sidechains')).toEqual(['BitNamesSlot 2 · CTIP N/AActive', `ThunderSlot 9 · CTIP abab…ababActive`]);
  });

  it('sorts a list from its menu', async () => {
    renderPage(() => ({ message: '' }));
    await screen.findByRole('list', { name: 'Active Sidechains' });
    fireEvent.click(screen.getAllByRole('button', { name: 'Sort' })[1]);
    fireEvent.click(screen.getByRole('menuitem', { name: /Sort by # ↑/ }));
    expect(rows('Active Sidechains')[0]).toMatch(/^Thunder/);
  });

  it('opens an active sidechain with its chaintip', async () => {
    renderPage(() => ({ message: '' }));
    await screen.findByRole('list', { name: 'Active Sidechains' });
    fireEvent.click(screen.getByRole('button', { name: /^Thunder ?Slot 9/ }));
    const panel = screen.getByRole('region', { name: 'Thunder' });
    expect(within(panel).getByText('CTIP TxID')).toBeTruthy();
    expect(within(panel).getByRole('button', { name: 'Show Chaintip Transaction' })).toBeTruthy();
  });

  it('opens a proposal with its votes', async () => {
    renderPage(() => ({ message: '' }));
    fireEvent.click(await screen.findByRole('button', { name: /^Old ?4 of 6 ?Slot 3/ }));
    const panel = screen.getByRole('region', { name: 'Old' });
    expect(within(panel).getByText('4 of 6')).toBeTruthy();
    expect(within(panel).getByText('Replacement').nextSibling?.textContent).toBe('No');
  });

  it('proposes a sidechain after a failed try', async () => {
    const proposed: { slot: number; title: string; version: number }[] = [];
    let fail = true;
    const toast = vi.spyOn(notifications, 'add');
    renderPage((req) => {
      if (fail) {
        fail = false;
        throw new ConnectError('wallet is locked', Code.FailedPrecondition);
      }
      proposed.push({ slot: req.slot, title: req.title, version: req.version });
      return { message: `Sidechain ${req.slot} proposal saved.` };
    });
    await screen.findByRole('list', { name: 'Pending Sidechain Proposals' });
    fireEvent.click(screen.getByRole('button', { name: 'Propose New Sidechain' }));
    const panel = screen.getByRole('region', { name: 'Propose New Sidechain' });
    fireEvent.click(within(panel).getByRole('button', { name: 'Propose Sidechain' }));
    expect(within(panel).getByText('Slot number is required')).toBeTruthy();
    expect(within(panel).getByText('Title is required')).toBeTruthy();

    fireEvent.change(within(panel).getByLabelText('Slot'), { target: { value: '3' } });
    expect(within(panel).getByText('Slot 3 already has a pending proposal')).toBeTruthy();
    fireEvent.change(within(panel).getByLabelText('Slot'), { target: { value: '10' } });
    fireEvent.change(within(panel).getByLabelText('Title'), { target: { value: 'Photon' } });
    fireEvent.change(within(panel).getByLabelText('Version'), { target: { value: '2' } });

    fireEvent.click(within(panel).getByRole('button', { name: 'Propose Sidechain' }));
    expect(await within(panel).findByText('Failed to propose sidechain: wallet is locked')).toBeTruthy();
    expect(proposed).toEqual([]);

    fireEvent.click(within(panel).getByRole('button', { name: 'Propose Sidechain' }));
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Propose New Sidechain' })).toBeNull());
    expect(proposed).toEqual([{ slot: 10, title: 'Photon', version: 2 }]);
    expect(toast).toHaveBeenCalledWith({ title: 'Sidechain 10 proposal saved.', content: '', kind: 'success' });
  });

  it('shows the Optional help and goes back to the form', async () => {
    renderPage(() => ({ message: '' }));
    fireEvent.click(screen.getByRole('button', { name: 'Propose New Sidechain' }));
    fireEvent.click(screen.getByRole('button', { name: 'Read More' }));
    const help = screen.getByRole('region', { name: 'Optional' });
    expect(within(help).getByText(/These fields are optional but highly recommended/)).toBeTruthy();
    fireEvent.click(within(help).getByRole('button', { name: 'Back' }));
    expect(screen.getByRole('region', { name: 'Propose New Sidechain' })).toBeTruthy();
  });
});
