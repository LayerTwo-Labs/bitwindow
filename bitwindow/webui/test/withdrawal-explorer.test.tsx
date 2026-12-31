import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ChainMorePage } from '@/components/chain-more';
import { BundlesPanel } from '@/components/sidechain-withdrawals';
import { WithdrawalExplorerPage } from '@/components/withdrawal-explorer';
import { ValidatorService } from '@/gen/cusf/mainchain/v1/validator_pb';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { ExplorerService, WithdrawalBundleSchema } from '@/gen/explorer/v1/explorer_pb';
import { BinaryStatusMsgSchema } from '@/gen/orchestrator/v1/orchestrator_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { chainWithdrawalsPath, navPlace } from '@/lib/nav';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import {
  bundleFigures,
  bundleStatusText,
  bundleVotes,
  candidateWithdrawals,
  currentBundle,
  myBundleWithdrawals,
  noBundledText,
  noCandidatesText,
  nodeLacksMethod,
  ownBundleHistory,
  ownBundleStatusLabel,
  parseWithdrawalView,
  shownBundleId,
  shownBundleTitle,
} from '@/lib/withdrawal-explorer';

const push = vi.fn();
const replace = vi.fn();
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push, replace, back: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=thunder&tab=withdrawals'),
}));

afterEach(() => {
  cleanup();
  push.mockReset();
  replace.mockReset();
});

const own = 'ab'.repeat(32);
const other = 'cd'.repeat(32);

const withdrawals = [
  { mainAddress: 'bc1qfirstaddressxxxxxxxxxx', valueSats: 50_000n, mainFeeSats: 2_000n, cumulativeWeight: 136 },
  { mainAddress: 'bc1qsecondaddressxxxxxxxxx', valueSats: 30_000n, mainFeeSats: 1_000n, cumulativeWeight: 272 },
];

const pendingBundle = (address: string) =>
  JSON.stringify({
    spend_utxos: [
      [
        { Regular: {} },
        { address, content: { Withdrawal: { main_address: 'bc1qsecondaddressxxxxxxxxx', value: 30_000, main_fee: 1_000 } } },
      ],
    ],
  });

function renderWith(ui: React.ReactNode, { nodeFails = false } = {}) {
  const calls = { m6ids: [] as string[] };
  const drivechaind = createRouterTransport(({ service }) => {
    service(ExplorerService, {
      getWithdrawals: (req) => {
        if (nodeFails) {
          throw new ConnectError('node down', Code.Unavailable);
        }
        calls.m6ids.push(req.m6id);
        if (req.m6id === '') {
          return {
            bundle: {
              present: true,
              m6id: own,
              heightCreated: 1_200,
              totalValueSats: 80_000n,
              totalMainFeesSats: 3_000n,
              totalWeight: 272,
              maxWeight: 200,
              withdrawals,
            },
          };
        }
        return { bundle: { present: true, m6id: req.m6id, heightCreated: 900, withdrawals: [withdrawals[0]] } };
      },
    });
    service(ValidatorService, {
      getWithdrawalBundleProposals: () => ({ proposals: [] }),
      getChainInfo: () => ({ bip300Constants: { withdrawalBundleInclusionThreshold: 5 } }),
    });
    service(ThunderService, {
      getPendingWithdrawalBundle: () => ({ bundleJson: pendingBundle('mine') }),
      callRaw: (req) => {
        if (req.method === 'get_wallet_addresses') {
          return { resultJson: JSON.stringify(['mine']) };
        }
        if (req.method === 'list_withdrawal_bundles') {
          return {
            resultJson: JSON.stringify([
              { m6id: other, height_created: 900, status: 'Confirmed', bundle: { spend_utxos: [] } },
            ]),
          };
        }
        throw new ConnectError(`unexpected ${req.method}`, Code.Unimplemented);
      },
    });
    service(WalletManagerService, { listWallets: () => ({ wallets: [], activeWalletId: '' }) });
  });
  const bitwindowd = createRouterTransport(({ service }) => {
    service(DrivechainService, {
      listSidechains: () => ({ sidechains: [{ slot: 9, title: 'thunder' }] }),
      listWithdrawals: () => ({ bundles: [] }),
    });
  });
  render(
    <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
      <ThunderRuns>{ui}</ThunderRuns>
    </RpcProvider>,
  );
  return calls;
}

function ThunderRuns({ children }: { children: React.ReactNode }) {
  const queryClient = useQueryClient();
  useState(() =>
    queryClient.setQueryData(keys.binaries, [
      create(BinaryStatusMsgSchema, { name: 'thunder', slot: 9, connected: true, running: true }),
      create(BinaryStatusMsgSchema, { name: 'truthcoin', slot: 13, connected: true, running: true }),
    ]),
  );
  return children;
}

const value = (label: string) => screen.getAllByText(label)[0].nextSibling?.textContent;
const list = (name: string) => screen.findByRole('list', { name });

describe('withdrawal explorer lib', () => {
  it('reads the view of the route', () => {
    expect(parseWithdrawalView('next')).toBe('next');
    expect(parseWithdrawalView(null)).toBe('bundle');
    expect(chainWithdrawalsPath('thunder')).toBe('/chain?name=thunder&tab=withdrawals');
    expect(chainWithdrawalsPath('thunder', 'next')).toBe('/chain?name=thunder&tab=withdrawals&view=next');
    expect(navPlace('/chain', 'thunder', 'withdrawals')).toEqual({ chain: 'thunder', drivechain: false, page: 'more' });
  });

  it('writes votes with and without a threshold', () => {
    expect(bundleVotes(1506, 6048)).toBe('1 506 of 6 048');
    expect(bundleVotes(3, 0)).toBe('3');
    expect(bundleVotes(null, 5)).toBe('—');
  });

  it('shows the selected bundle, else the own one, else one the node stands behind', () => {
    const bundle = create(WithdrawalBundleSchema, { present: true, m6id: own });
    expect(currentBundle(bundle, [other])).toBe(own);
    expect(currentBundle(undefined, [other])).toBe(other);
    expect(currentBundle(undefined, [])).toBeNull();
    expect(shownBundleId(null, own, [])).toBe(own);
    expect(shownBundleId(` ${other.toUpperCase()} `, own, [])).toBe(other);
    expect(shownBundleTitle(null, null)).toBe('No Bundle');
    expect(shownBundleTitle(own, null)).toBe('Current Bundle');
    expect(shownBundleTitle(own, own)).toBe('Selected Bundle');
  });

  it('words the mainchain status', () => {
    const base = { m6id: own, record: undefined, threshold: 5, current: null };
    expect(bundleStatusText({ ...base, votes: 3 })).toBe('3 of 5 ACKs');
    expect(bundleStatusText({ ...base, votes: null, current: own })).toBe('Pending proposal');
    expect(bundleStatusText({ ...base, votes: null })).toBe('—');
  });

  it('gives the figures of the bundle from its contents', () => {
    const contents = create(WithdrawalBundleSchema, {
      present: true,
      heightCreated: 1200,
      totalMainFeesSats: 3000n,
      totalWeight: 272,
      totalValueSats: 80_000n,
      withdrawals,
    });
    const figures = bundleFigures({ shown: own, record: undefined, contents, status: 'x', amount: (s) => `${s} sat` });
    expect(Object.fromEntries(figures)).toEqual({
      'Height Created': '1 200',
      Withdrawals: '2',
      'Mainchain Status': 'x',
      'Total Mainchain Fees': '3000 sat',
      'Total Transaction Size': '272 wBytes',
      'Total Withdrawal Amount': '80000 sat',
    });
    const none = bundleFigures({ shown: null, record: undefined, contents: undefined, status: '—', amount: String });
    expect(none.every(([, v]) => v === '—')).toBe(true);
  });

  it('says why no withdrawals show', () => {
    const base = { ownError: null, contents: undefined, contentsError: null };
    expect(noBundledText({ ...base, shown: null, ownKnown: false })).toBe('Reading the bundle from the node');
    expect(noBundledText({ ...base, shown: null, ownKnown: false, ownError: 'down' })).toBe('down');
    expect(noBundledText({ ...base, shown: null, ownKnown: true, ownError: 'down' })).toBe('None yet. Waiting for withdrawals.');
    expect(noBundledText({ ...base, shown: own, ownKnown: true })).toBe('Reading the withdrawals');
    expect(noBundledText({ ...base, shown: own, ownKnown: true, contentsError: 'x' })).toBe('No withdrawals in the bundle');
    expect(noCandidatesText({ read: false, mineOnly: false, present: false })).toBe('Reading the next bundle');
    expect(noCandidatesText({ read: true, mineOnly: true, present: true })).toBe('None of your withdrawals is in the next bundle');
    expect(noCandidatesText({ read: true, mineOnly: true, present: false })).toBe('Waiting for withdrawals.');
  });

  it('keeps only the withdrawals of this wallet', () => {
    const mine = myBundleWithdrawals(pendingBundle('mine'), new Set(['mine']));
    expect(mine).toEqual(['bc1qsecondaddressxxxxxxxxx:30000:1000']);
    expect(myBundleWithdrawals(pendingBundle('theirs'), new Set(['mine']))).toEqual([]);
    const next = create(WithdrawalBundleSchema, { present: true, withdrawals });
    expect(candidateWithdrawals(next, null)).toHaveLength(2);
    expect(candidateWithdrawals(next, mine).map((w) => w.mainAddress)).toEqual(['bc1qsecondaddressxxxxxxxxx']);
    expect(() => myBundleWithdrawals('{}', new Set())).toThrow('no spend_utxos');
  });

  it('reads the bundle list of the node', () => {
    const list = ownBundleHistory(
      JSON.stringify([
        {
          m6id: own,
          height_created: 7,
          status: 'Pending',
          bundle: { spend_utxos: [[{}, { content: { Withdrawal: { main_address: 'a', value: 5, main_fee: 1 } } }]] },
        },
      ]),
    );
    expect(list).toEqual([{ m6id: own, heightCreated: 7, status: 'Pending', count: 1, totalSats: 5n }]);
    expect(ownBundleStatusLabel('Pending')).toBe('Created');
    expect(ownBundleStatusLabel('Confirmed')).toBe('Spent');
    expect(ownBundleStatusLabel('SubmittedUnexpected')).toBe('Submitted Unexpectedly');
    expect(nodeLacksMethod('Method not found (-32601)')).toBe(true);
    expect(() => ownBundleHistory('{}')).toThrow('not a list');
  });
});

describe('WithdrawalExplorerPage', () => {
  it('shows the current bundle with its withdrawals', async () => {
    renderWith(<WithdrawalExplorerPage chain="thunder" view="bundle" />);
    expect(await screen.findAllByText('Current Bundle')).not.toHaveLength(0);
    await waitFor(() => expect(value('Height Created')).toBe('1 200'));
    expect(value('Withdrawals')).toBe('2');
    expect(value('Total Transaction Size')).toBe('272 wBytes');
    expect(within(await list('Withdrawals Bundled')).getAllByRole('button')).toHaveLength(2);
    expect(screen.getByRole('tab', { name: 'Bundle Explorer', selected: true })).toBeTruthy();
  });

  it('reads a bundle that the search names', async () => {
    const calls = renderWith(<WithdrawalExplorerPage chain="thunder" view="bundle" />);
    await screen.findAllByText('Current Bundle');
    fireEvent.click(screen.getByRole('button', { name: 'Search' }));
    const search = screen.getByPlaceholderText('Enter a withdrawal bundle hash and press enter');
    fireEvent.change(search, { target: { value: other } });
    fireEvent.keyDown(search, { key: 'Enter' });
    expect(await screen.findAllByText('Selected Bundle')).not.toHaveLength(0);
    await waitFor(() => expect(value('Height Created')).toBe('900'));
    expect(calls.m6ids).toContain(other);
  });

  it('lists the candidates with the bundle weight, and only mine with Mine Only', async () => {
    renderWith(<WithdrawalExplorerPage chain="thunder" view="next" />);
    const rows = await list('Candidate Withdrawals');
    const [light, heavy] = within(rows).getAllByRole('button');
    expect(light.textContent).toContain('136 / 200');
    expect(light.querySelector('.text-negative')).toBeNull();
    expect(heavy.textContent).toContain('272 / 200');
    expect(heavy.querySelector('.text-negative')).not.toBeNull();
    expect(screen.getByText(/Sorted by mainchain fee/)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'More actions' }));
    fireEvent.click(await screen.findByRole('menuitem', { name: 'Mine Only' }));
    await waitFor(() => expect(within(screen.getByRole('list', { name: 'Candidate Withdrawals' })).getAllByRole('button')).toHaveLength(1));
    expect(screen.getByText('272 / 200')).toBeTruthy();
    expect(screen.getByRole('button', { name: /Mine Only/ })).toBeTruthy();
  });

  it('switches the view through the route', async () => {
    renderWith(<WithdrawalExplorerPage chain="thunder" view="bundle" />);
    fireEvent.click(await screen.findByRole('tab', { name: 'Next Bundle' }));
    expect(replace).toHaveBeenCalledWith('/chain?name=thunder&tab=withdrawals&view=next');
  });

  it('shows the node error while it cannot read the bundle', async () => {
    renderWith(<WithdrawalExplorerPage chain="thunder" view="bundle" />, { nodeFails: true });
    expect(await screen.findByText('node down', {}, { timeout: 5000 })).toBeTruthy();
  });

  it('opens the bundle history of the node and shows a bundle from it', async () => {
    renderWith(<WithdrawalExplorerPage chain="thunder" view="bundle" />);
    fireEvent.click(await screen.findByRole('button', { name: 'More actions' }));
    fireEvent.click(await screen.findByRole('menuitem', { name: 'Bundle History' }));
    const panel = await screen.findByRole('region', { name: 'Sidechain Withdrawal History' });
    const row = await within(panel).findByRole('button', { name: /Sidechain block 900/ });
    expect(row.textContent).toContain('Spent');
    fireEvent.click(row);
    expect(await screen.findAllByText('Selected Bundle')).not.toHaveLength(0);
  });
});

describe('links to the explorer', () => {
  it('opens the next bundle from the bundles panel while the node runs', async () => {
    renderWith(<BundlesPanel slot={9} onSlot={() => {}} onClose={() => {}} onAck={() => {}} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Next Bundle' }));
    expect(push).toHaveBeenCalledWith('/chain?name=thunder&tab=withdrawals&view=next');
  });

  it('opens the explorer from the More page of the chain', () => {
    renderWith(<ChainMorePage name="thunder" />);
    fireEvent.click(screen.getByRole('button', { name: /Withdrawal Explorer/ }));
    expect(push).toHaveBeenCalledWith('/chain?name=thunder&tab=withdrawals');
  });
});
