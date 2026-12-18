import { create } from '@bufbuild/protobuf';
import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { type ReactNode, useState } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ActivationDialog } from '@/components/sidechain-proposals';
import { SidechainActivity } from '@/components/sidechain-activity';
import { SidechainWithdrawals } from '@/components/sidechain-withdrawals';
import { SidechainsPage } from '@/components/sidechains';
import { Starters } from '@/components/starters';
import { walletPasswordHeader } from '@/components/wallet-password';
import { WithdrawalAdminPage } from '@/components/withdrawal-admin';
import { ValidatorService } from '@/gen/cusf/mainchain/v1/validator_pb';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { DrivechainService, ListSidechainsResponse_SidechainSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { ExplorerService } from '@/gen/explorer/v1/explorer_pb';
import { M4Service, VotePolicy } from '@/gen/m4/v1/m4_pb';
import { BinaryStatusMsgSchema, GetSyncStatusResponseSchema, OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { shortId } from '@/lib/format';
import { keys } from '@/lib/queries';
import { RpcProvider } from '@/lib/rpc';
import { notesAndBook } from './label-services';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/sidechains/withdrawal-admin',
  useSearchParams: () => new URLSearchParams('slot=9'),
}));

afterEach(cleanup);

const consensus = `${'00'.repeat(31)}ff`;
const m6id = `ff${'00'.repeat(31)}`;
const right = btoa('pw');

function checkPassword(header: string | null) {
  if (header === null) {
    throw new ConnectError('enter the wallet password', Code.PermissionDenied);
  }
  if (header !== right) {
    throw new ConnectError('wrong wallet password', Code.PermissionDenied);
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

async function enterPassword(password: string, button: string) {
  fireEvent.change(screen.getByLabelText('Wallet password'), { target: { value: password } });
  fireEvent.click(screen.getByRole('button', { name: button }));
}

describe('ActivationDialog', () => {
  it('proposes a sidechain only with the right password', async () => {
    const proposed: { slot: number; title: string; version: number }[] = [];
    const bitwindowd = createRouterTransport(({ service }) => {
      service(DrivechainService, {
        listSidechainProposals: () => ({
          proposals: [{ slot: 3, title: 'Old', voteCount: 4, proposalAge: 2, proposalHeight: 120, dataHash: 'ab' }],
        }),
        proposeSidechain: (req, ctx) => {
          checkPassword(ctx.requestHeader.get(walletPasswordHeader));
          proposed.push({ slot: req.slot, title: req.title, version: req.version });
          return { message: `Sidechain ${req.slot} proposal saved.` };
        },
      });
    });
    const active = [create(ListSidechainsResponse_SidechainSchema, { slot: 9, title: 'Thunder', chaintipTxid: '' })];
    renderWith(<ActivationDialog active={active} onClose={() => {}} />, { bitwindowd });

    const proposals = await screen.findByRole('table', { name: 'Pending sidechain proposals' });
    expect(await within(proposals).findByText('Old')).toBeTruthy();
    expect(within(screen.getByRole('table', { name: 'Active sidechains' })).getByText('N/A')).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Propose New Sidechain' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Propose Sidechain' }));
    expect(await screen.findByText('Slot number is required')).toBeTruthy();
    expect(screen.getByText('Title is required')).toBeTruthy();

    fireEvent.change(screen.getByLabelText('Slot #'), { target: { value: '3' } });
    expect(await screen.findByText('Slot 3 already has a pending proposal')).toBeTruthy();
    fireEvent.change(screen.getByLabelText('Slot #'), { target: { value: '10' } });
    fireEvent.change(screen.getByLabelText('Title'), { target: { value: 'Photon' } });
    fireEvent.change(screen.getByLabelText('Version'), { target: { value: '2' } });

    await enterPassword('bad', 'Propose Sidechain');
    expect(await screen.findByText('Failed to propose sidechain: wrong wallet password')).toBeTruthy();
    expect(proposed).toEqual([]);

    await enterPassword('pw', 'Propose Sidechain');
    expect(await screen.findByText('Sidechain 10 proposal saved.')).toBeTruthy();
    expect(proposed).toEqual([{ slot: 10, title: 'Photon', version: 2 }]);
    expect(screen.queryByRole('button', { name: 'Propose Sidechain' })).toBeNull();
  });
});

describe('SidechainWithdrawals', () => {
  it('shows the bundles with their votes', async () => {
    const bitwindowd = createRouterTransport(({ service }) => {
      service(DrivechainService, {
        listWithdrawals: () => ({
          bundles: [
            { m6id: consensus, sidechainId: 9, status: 'pending', age: 2, maxAge: 10, blockHeight: 304 },
            { m6id: 'ee'.repeat(32), sidechainId: 9, status: 'failed', blockHeight: 200 },
          ],
        }),
      });
    });
    const drivechaind = createRouterTransport(({ service }) => {
      service(ValidatorService, {
        getWithdrawalBundleProposals: () => ({ proposals: [{ m6id: { hex: m6id }, voteCount: 3 }] }),
        getChainInfo: () => ({ bip300Constants: { withdrawalBundleInclusionThreshold: 5 } }),
      });
    });
    const onAck = vi.fn();
    renderWith(<SidechainWithdrawals slot={9} name="Thunder" highlight={null} onAck={onAck} />, { drivechaind, bitwindowd });

    const table = await screen.findByRole('table', { name: /withdraw/i });
    const pending = await within(table).findByRole('row', { name: /Pending/ });
    await waitFor(() => expect(pending.textContent).toContain('3 / 5'));
    expect(pending.textContent).toContain(m6id.slice(0, 16));
    const failed = within(table).getByRole('row', { name: /Failed/ });
    expect(failed.textContent).toContain('200');
    const rows = within(table).getAllByRole('row');
    expect(rows.indexOf(pending)).toBeLessThan(rows.indexOf(failed));

    fireEvent.click(screen.getByRole('button', { name: 'ACK Withdrawals' }));
    expect(onAck).toHaveBeenCalled();
  });
});

describe('WithdrawalAdminPage', () => {
  function renderAdmin() {
    const changes: string[] = [];
    const drivechaind = createRouterTransport(({ service }) => {
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
    });
    const bitwindowd = createRouterTransport(({ service }) => {
      service(DrivechainService, {
        listSidechains: () => ({ sidechains: [{ slot: 9, title: 'Thunder' }] }),
        listWithdrawals: () => ({
          bundles: [{ m6id: consensus, sidechainId: 9, status: 'pending', age: 2, maxAge: 10, blocksLeft: 8 }],
        }),
      });
      service(M4Service, {
        getVotes: () => ({ policy: VotePolicy.UPVOTE_KNOWN, upvotes: [] }),
        getM4History: () => ({
          history: [
            {
              blockHash: 'h1',
              blockHeight: 306,
              votes: [
                { sidechainSlot: 9, voteType: 'upvote', bundleHash: m6id },
                { sidechainSlot: 9, voteType: 'alarm' },
                { sidechainSlot: 9, voteType: 'abstain' },
                { sidechainSlot: 10, voteType: 'upvote', bundleHash: consensus },
              ],
            },
          ],
        }),
        setVotePolicy: (req, ctx) => {
          checkPassword(ctx.requestHeader.get(walletPasswordHeader));
          changes.push(`policy ${req.policy}`);
          return {};
        },
        setBundleUpvote: (req, ctx) => {
          checkPassword(ctx.requestHeader.get(walletPasswordHeader));
          changes.push(`upvote ${req.sidechainSlot} ${req.m6id}`);
          return {};
        },
      });
    });
    renderWith(<WithdrawalAdminPage />, { drivechaind, bitwindowd });
    return changes;
  }

  it('sets the default vote with the right password', async () => {
    const changes = renderAdmin();
    const vote = await screen.findByRole('button', { name: 'Default vote' });
    await waitFor(() => expect(vote.textContent).toContain('Upvote bundles from this node'));
    fireEvent.click(vote);
    fireEvent.click(screen.getByRole('menuitem', { name: 'Abstain' }));

    await enterPassword('bad', 'Set');
    expect(await screen.findByText('Could not set the default vote: wrong wallet password')).toBeTruthy();
    await enterPassword('pw', 'Set');
    await waitFor(() => expect(changes).toEqual([`policy ${VotePolicy.ABSTAIN}`]));
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Set' })).toBeNull());
  });

  it('upvotes a bundle and shows the vote history', async () => {
    const changes = renderAdmin();
    const row = await screen.findByRole('row', { name: /PENDING/ });
    expect(row.textContent).toContain('Age: 2 / 10');
    expect(row.textContent).toContain('Blocks left: 8');

    fireEvent.click(within(row).getByRole('button', { name: 'Bundle menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Upvote' }));
    expect(screen.getByText(m6id)).toBeTruthy();
    await enterPassword('bad', 'Upvote');
    expect(await screen.findByText('Could not set the upvote: wrong wallet password')).toBeTruthy();
    await enterPassword('pw', 'Upvote');
    await waitFor(() => expect(changes).toEqual([`upvote 9 ${consensus}`]));

    fireEvent.click(screen.getByRole('button', { name: /Block #306/ }));
    expect(await screen.findByText('Upvote')).toBeTruthy();
  });

  it('shows the votes of the selected sidechain in their colors', async () => {
    renderAdmin();
    const block = await screen.findByRole('button', { name: /Block #306/ });
    expect(block.textContent).toContain('3 vote(s)');
    fireEvent.click(block);
    expect((await screen.findByText('Upvote')).className).toContain('text-positive');
    expect(screen.getByText('Alarm').className).toContain('text-negative');
    expect(screen.getByText('Abstain').className).toContain('text-ink-2');
    expect(screen.getAllByText(/^Bundle: /).map((e) => e.textContent)).toEqual([`Bundle: ${m6id.slice(0, 16)}...`]);
  });
});

describe('Starters', () => {
  it('shows the words only after the warning and the right password', async () => {
    const reads: (string | null)[] = [];
    const drivechaind = createRouterTransport(({ service }) => {
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
      service(WalletManagerService, {
        listWallets: () => ({ activeWalletId: 'w1', wallets: [{ id: 'w1', name: 'Main', isStarter: true }] }),
        async *watchWalletData(_req, ctx) {
          const header = ctx.requestHeader.get(walletPasswordHeader);
          reads.push(header);
          checkPassword(header);
          yield {
            wallets: [
              {
                id: 'w1',
                isStarter: true,
                masterMnemonic: 'master words',
                l1Mnemonic: 'l1 words',
                sidechains: [{ slot: 9, mnemonic: 'thunder words' }],
              },
            ],
          };
        },
      });
    });
    renderWith(<Starters />, { drivechaind });

    const table = await screen.findByRole('table', { name: 'Starters' });
    expect(await screen.findByText('Wallet: Main')).toBeTruthy();
    expect(screen.queryByText('thunder words')).toBeNull();

    fireEvent.click(within(table).getByRole('button', { name: 'Thunder menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Reveal' }));
    const reveal = screen.getByRole('button', { name: 'Reveal Seed Phrase' }) as HTMLButtonElement;
    expect(reveal.disabled).toBe(true);
    fireEvent.click(screen.getByLabelText('I understand that anyone with this seed phrase can steal my funds'));
    fireEvent.click(screen.getByLabelText('I have verified this is a secure, private environment'));
    expect(reveal.disabled).toBe(false);

    await enterPassword('bad', 'Reveal Seed Phrase');
    expect(await screen.findByText('wrong wallet password')).toBeTruthy();
    expect(screen.queryByText('thunder words')).toBeNull();

    await enterPassword('pw', 'Reveal Seed Phrase');
    expect(await within(table).findByText('thunder words')).toBeTruthy();
    expect(within(table).queryByText('master words')).toBeNull();
    expect(reads).toEqual([btoa('bad'), right]);

    fireEvent.click(within(table).getByRole('button', { name: 'Master menu' }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Reveal' }));
    fireEvent.click(screen.getByLabelText('I understand that anyone with this seed phrase can steal my funds'));
    fireEvent.click(screen.getByLabelText('I have verified this is a secure, private environment'));
    expect(screen.queryByLabelText('Wallet password')).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Reveal Seed Phrase' }));
    expect(await within(table).findByText('master words')).toBeTruthy();
    expect(reads).toHaveLength(2);
  });
});

describe('SidechainActivity', () => {
  it('lists a deposit, a withdrawal in a bundle and a paid one, and opens the bundle', async () => {
    const now = Math.floor(Date.now() / 1000);
    const drivechaind = createRouterTransport(({ service }) => {
      service(OrchestratorService, { getDatadirNetwork: () => ({ selectedId: 'regtest' }) });
      service(WalletManagerService, {
        listTransactions: () => ({
          transactions: [
            {
              txid: 'd'.repeat(64),
              category: 'send',
              address: 'bc1escrow',
              amountSats: -2_000n,
              fee: -0.000001,
              confirmations: 3,
              time: BigInt(now - 600),
              sidechainDeposit: { slot: 9, destination: 's9_dest' },
            },
          ],
        }),
        listReceiveAddresses: () => ({ addresses: [{ address: 'bc1own' }] }),
        listWallets: () => ({ wallets: [{ id: 'w' }], activeWalletId: 'w' }),
      });
      service(ValidatorService, {
        getSidechains: () => ({ sidechains: [{ sidechainNumber: 9 }] }),
        getWithdrawalBundleProposals: () => ({ proposals: [{ m6id: { hex: consensus }, voteCount: 3 }] }),
        getChainInfo: () => ({ bip300Constants: { withdrawalBundleInclusionThreshold: 5 } }),
      });
      service(ExplorerService, { getWithdrawals: () => ({ bundle: { present: true, m6id } }) });
      service(ThunderService, {
        getWalletUtxos: () => ({
          utxosJson: JSON.stringify([
            {
              outpoint: { Regular: { txid: 'w'.repeat(64), vout: 0 } },
              output: { content: { Withdrawal: { value: 500, main_fee: 10, main_address: 'bc1own' } } },
            },
          ]),
        }),
        getWalletStxos: () => ({
          stxosJson: JSON.stringify([
            [
              { Regular: { txid: 'p'.repeat(64), vout: 0 } },
              {
                output: { content: { Withdrawal: { value: 700, main_fee: 10, main_address: 'bc1far' } } },
                inpoint: { Withdrawal: { m6id: 'e'.repeat(64), vout: 0 } },
              },
            ],
          ]),
        }),
        getPendingWithdrawalBundle: () => ({
          bundleJson: JSON.stringify({ spend_utxos: [[{ Regular: { txid: 'w'.repeat(64), vout: 0 } }, {}]] }),
        }),
        listWalletTransactions: () => ({
          tipHeight: 20,
          transactions: [{ txid: 'd'.repeat(64), valueSats: 1_900n, confirmed: true, blockHeight: 17 }],
        }),
      });
    });
    const bitwindowd = createRouterTransport(({ service }) => {
      service(DrivechainService, {
        listWithdrawals: () => ({
          bundles: [
            { m6id: consensus, sidechainId: 9, status: 'pending', blockHeight: 304 },
            { m6id: 'e'.repeat(64), sidechainId: 9, status: 'succeeded', blockHeight: 300 },
          ],
        }),
      });
      service(BitwindowdService, notesAndBook());
    });
    const binaries = [create(BinaryStatusMsgSchema, { name: 'thunder', displayName: 'Thunder', chainLayer: 2, slot: 9, connected: true })];
    function SeedChains({ children }: { children: ReactNode }) {
      const queryClient = useQueryClient();
      useState(() => queryClient.setQueryData(keys.binaries, binaries));
      return children;
    }
    const onBundle = vi.fn();
    render(
      <RpcProvider transport={drivechaind} bitwindowdTransport={bitwindowd}>
        <SeedChains>
          <SidechainActivity active={[{ slot: 9, title: 'Thunder' }]} onBundle={onBundle} />
        </SeedChains>
      </RpcProvider>,
    );

    const table = await screen.findByRole('table', { name: 'Sidechain activity' });
    const deposit = await within(table).findByRole('row', { name: /Deposit to Thunder/ });
    expect(deposit.textContent).toContain('4 blocks');
    const out = await within(table).findByRole('row', { name: /Withdrawal to Bitcoin/ });
    await waitFor(() => expect(out.textContent).toContain('3 / 5 votes'));
    const paid = await within(table).findByRole('row', { name: /Paid out/ });
    expect(paid.textContent).toContain(`bundle ${shortId('e'.repeat(64))}`);

    fireEvent.change(screen.getByLabelText('Search activity'), { target: { value: 's9_dest' } });
    await waitFor(() => expect(within(table).queryByRole('row', { name: /Withdrawal to Bitcoin/ })).toBeNull());
    fireEvent.change(screen.getByLabelText('Search activity'), { target: { value: '' } });

    fireEvent.click(await within(table).findByRole('row', { name: /Withdrawal to Bitcoin/ }));
    expect(await screen.findByText('Votes: 3 of 5')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: shortId(m6id) }));
    expect(onBundle).toHaveBeenCalledWith(9, m6id);
  });
});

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
    expect(await screen.findByRole('button', { name: 'Add / Remove' })).toBeTruthy();
    act(() => setSync(10, 11));
    expect(screen.queryByText('The enforcer sync is not complete')).toBeNull();
    expect(screen.getByRole('button', { name: 'Add / Remove' })).toBeTruthy();
  });
});
