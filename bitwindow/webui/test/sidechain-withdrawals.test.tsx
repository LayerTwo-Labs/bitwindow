import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ackCount, BundlesPanel } from '@/components/sidechain-withdrawals';
import { ValidatorService } from '@/gen/cusf/mainchain/v1/validator_pb';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { BinaryStatusMsgSchema } from '@/gen/orchestrator/v1/orchestrator_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import { bundleVerdict, judgedBundles } from '@/lib/sidechain-admin';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/sidechains',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const consensus = `${'00'.repeat(31)}ff`;
const m6id = `ff${'00'.repeat(31)}`;

function transports({ chains = true, record = 'null' } = {}) {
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
    service(ThunderService, {
      callRaw: (req) => {
        expect(req).toMatchObject({ method: 'get_withdrawal_bundle', paramsJson: JSON.stringify([consensus]) });
        return { resultJson: record };
      },
    });
  });
  return { bitwindowd, drivechaind };
}

function Explorer({ onAck, highlight }: { onAck: (slot: number) => void; highlight?: string }) {
  const [slot, setSlot] = useState<number | null>(9);
  return <BundlesPanel slot={slot} onSlot={setSlot} onClose={() => {}} onAck={onAck} highlight={highlight} />;
}

function ThunderRuns({ children }: { children: React.ReactNode }) {
  const queryClient = useQueryClient();
  useState(() =>
    queryClient.setQueryData(keys.binaries, [create(BinaryStatusMsgSchema, { name: 'thunder', slot: 9, connected: true })]),
  );
  return children;
}

function renderExplorer(ui: React.ReactNode, { chains = true, record = '' } = {}) {
  const { bitwindowd, drivechaind } = transports({ chains, record });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      {record ? <ThunderRuns>{ui}</ThunderRuns> : ui}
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

describe('bundleVerdict', () => {
  it('reads the answer of the node', () => {
    expect(bundleVerdict('null')).toBeNull();
    expect(bundleVerdict(JSON.stringify({ info: 'Unknown', status: 'Submitted' }))).toBe('attack');
    expect(bundleVerdict(JSON.stringify({ info: { Known: {} }, status: 'Submitted' }))).toBe('real');
    expect(bundleVerdict(JSON.stringify({ info: { Known: {} }, status: 'Failed' }))).toBe('abandoned');
    expect(() => bundleVerdict('[]')).toThrow('not an object');
  });

  it('lists the judged bundles in txid order, the most votes first', () => {
    const a = 'aa'.repeat(32);
    const b = `bb${'00'.repeat(31)}`;
    const verdicts = new Map([
      [a, 'attack' as const],
      [b, 'attack' as const],
    ]);
    expect(judgedBundles(verdicts, new Map([[b, 4], [a, 1]]), 'attack')).toEqual([`${'00'.repeat(31)}bb`, a]);
    expect(judgedBundles(verdicts, new Map(), 'abandoned')).toEqual([]);
  });
});

describe('BundlesPanel with a running node', () => {
  it('warns of a bundle that the node did not build', async () => {
    renderExplorer(<Explorer onAck={() => {}} />, { record: JSON.stringify({ info: 'Unknown', status: 'Submitted' }) });
    const card = await screen.findByRole('alert');
    expect(card.textContent).toContain('Attack: A Withdrawal Bundle This Chain Did Not Build');
    const list = screen.getByRole('list', { name: 'Withdrawal bundles' });
    expect(within(list).getAllByRole('button')[0].textContent).toMatch(/^Attack/);
    fireEvent.click(within(card).getByRole('button', { name: /›$/ }));
    const bundle = screen.getByRole('region', { name: 'Withdrawal Bundle' });
    expect(within(bundle).getByText('Attack')).toBeTruthy();
    expect(within(bundle).getByText(/It is an attack on the sidechain's coins/)).toBeTruthy();
  });

  it('shows no warning for a bundle that the node built', async () => {
    renderExplorer(<Explorer onAck={() => {}} />, { record: JSON.stringify({ info: { Known: {} }, status: 'Submitted' }) });
    const list = await screen.findByRole('list', { name: 'Withdrawal bundles' });
    await waitFor(() => expect(within(list).getAllByRole('button')[0].textContent).toMatch(/3 of 5/));
    expect(screen.queryByRole('alert')).toBeNull();
    expect(within(list).getAllByRole('button')[0].textContent).toMatch(/^Pending/);
  });
});
