import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ackCount, BundlesPanel } from '@/components/sidechain-withdrawals';
import { ValidatorService } from '@/gen/cusf/mainchain/v1/validator_pb';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/sidechains',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const consensus = `${'00'.repeat(31)}ff`;
const m6id = `ff${'00'.repeat(31)}`;

function transports({ chains = true } = {}) {
  const bitwindowd = createRouterTransport(({ service }) => {
    service(DrivechainService, {
      listSidechains: () => ({
        sidechains: chains
          ? [
              { slot: 9, title: 'thunder' },
              { slot: 2, title: 'bitnames' },
            ]
          : [],
      }),
      listWithdrawals: (req) => ({
        bundles:
          req.sidechainId === 9
            ? [
                { m6id: 'ee'.repeat(32), sidechainId: 9, status: 'failed', blockHeight: 200 },
                { m6id: consensus, sidechainId: 9, status: 'pending', age: 2, maxAge: 10, blockHeight: 1304 },
              ]
            : [],
      }),
    });
  });
  const drivechaind = createRouterTransport(({ service }) => {
    service(ValidatorService, {
      getWithdrawalBundleProposals: () => ({ proposals: [{ m6id: { hex: m6id }, voteCount: 3 }] }),
      getChainInfo: () => ({ bip300Constants: { withdrawalBundleInclusionThreshold: 5 } }),
    });
  });
  return { bitwindowd, drivechaind };
}

function Explorer({ onAck, highlight }: { onAck: (slot: number) => void; highlight?: string }) {
  const [slot, setSlot] = useState<number | null>(9);
  return <BundlesPanel slot={slot} onSlot={setSlot} onClose={() => {}} onAck={onAck} highlight={highlight} />;
}

function renderExplorer(ui: React.ReactNode, { chains = true } = {}) {
  const { bitwindowd, drivechaind } = transports({ chains });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      {ui}
    </RpcProvider>,
  );
}

describe('ackCount', () => {
  it('groups the digits', () => {
    expect(ackCount(1506, 6048)).toBe('1 506 of 6 048');
  });

  it('is null without votes or threshold', () => {
    expect(ackCount(null, 5)).toBeNull();
    expect(ackCount(3, 0)).toBeNull();
  });
});

describe('BundlesPanel', () => {
  it('lists the bundles pending first, with their ACKs', async () => {
    const onAck = vi.fn();
    renderExplorer(<Explorer onAck={onAck} />);
    const panel = screen.getByRole('region', { name: 'Withdrawal Explorer' });
    const list = await within(panel).findByRole('list', { name: 'Withdrawal bundles' });
    const rows = within(list).getAllByRole('button');
    expect(rows[0].textContent).toContain('Pending');
    expect(rows[0].textContent).toContain('block 1 304');
    await waitFor(() => expect(rows[0].textContent).toMatch(/3 of 5.*ACKs$/));
    expect(rows[1].textContent).toContain('Failed');
    expect(rows[1].textContent).not.toContain('ACKs');
    expect(within(panel).getByText(/Without a node of the sidechain/)).toBeTruthy();
    fireEvent.click(within(panel).getByRole('button', { name: 'ACK Withdrawals' }));
    expect(onAck).toHaveBeenCalledWith(9);
  });

  it('opens a bundle and goes back', async () => {
    renderExplorer(<Explorer onAck={() => {}} />);
    const list = await screen.findByRole('list', { name: 'Withdrawal bundles' });
    fireEvent.click(within(list).getAllByRole('button')[0]);
    const bundle = screen.getByRole('region', { name: 'Withdrawal Bundle' });
    expect(within(bundle).getByText(m6id)).toBeTruthy();
    expect(within(bundle).getByText('Slot 9')).toBeTruthy();
    await waitFor(() => expect(within(bundle).getByText('3 of 5')).toBeTruthy());
    expect(within(bundle).getByText('Max Age').nextSibling?.textContent).toBe('10');
    fireEvent.click(within(bundle).getByRole('button', { name: 'Back' }));
    expect(screen.getByRole('region', { name: 'Withdrawal Explorer' })).toBeTruthy();
  });

  it('opens the highlighted bundle at once', async () => {
    renderExplorer(<Explorer onAck={() => {}} highlight={consensus} />);
    const bundle = screen.getByRole('region', { name: 'Withdrawal Bundle' });
    expect(await within(bundle).findByText('Pending')).toBeTruthy();
  });

  it('selects another chain from the chain row', async () => {
    renderExplorer(<Explorer onAck={() => {}} />);
    fireEvent.click(await screen.findByRole('button', { name: /Thunder.*Withdrawal bundles/ }));
    fireEvent.click(await screen.findByRole('menuitem', { name: 'BitNames' }));
    expect(await screen.findByText('No withdrawal bundles for BitNames yet.')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'ACK Withdrawals' })).toBeNull();
  });

  it('says when no sidechain is active', async () => {
    renderExplorer(<BundlesPanel slot={null} onSlot={() => {}} onClose={() => {}} onAck={() => {}} />, { chains: false });
    expect(await screen.findByText('No sidechains are active yet')).toBeTruthy();
  });
});
