import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ImportKeyDialog } from '@/components/truthcoin-import-key';
import { Voting } from '@/components/truthcoin-voting';
import { encodeWalletPassword, walletPasswordHeader } from '@/components/wallet-password';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=truthcoin&tab=voting'),
}));

beforeEach(() => localStorage.clear());
afterEach(cleanup);

const goodPassword = encodeWalletPassword('kitpass');

const decisions = [
  { decision_id_hex: 'd1', header: 'Will it rain?', decision_type: 'Binary' },
  { decision_id_hex: 'd2', header: 'Which color?', decision_type: { Category: { options: ['Red', 'Green'] } } },
];

const periods: Record<number, unknown> = {
  3: { period_id: 3, status: 'Closed', end_time: 30, stats: {}, decisions },
  4: { period_id: 4, status: 'Active', end_time: 50, stats: { total_voters: 2, active_voters: 1, participation_rate: 0.5 }, decisions },
};

type Calls = { submits: unknown[]; reveals: unknown[]; imports: unknown[]; refreshes: number; reads: string[] };

function renderVoting(page: 'voting' | 'import' = 'voting') {
  const calls: Calls = { submits: [], reveals: [], imports: [], refreshes: 0, reads: [] };
  const guard = (header: string | null) => {
    if (header !== goodPassword) {
      throw new ConnectError('wrong wallet password', Code.PermissionDenied);
    }
  };
  const read = (name: string, header: string | null) => {
    calls.reads.push(name);
    expect(header).toBeNull();
  };
  const transport = createRouterTransport(({ service }) => {
    service(OrchestratorService, {
      getBallotAutoReveal: (_req, ctx) => {
        read('autoReveal', ctx.requestHeader.get(walletPasswordHeader));
        return { enabled: false };
      },
    });
    service(TruthcoinService, {
      slotStatus: () => ({ statusJson: JSON.stringify({ is_testing_mode: true, blocks_per_period: 26, current_period: 4 }) }),
      votePeriod: (req, ctx) => {
        read('period', ctx.requestHeader.get(walletPasswordHeader));
        const p = periods[req.periodId ?? -1];
        return { periodJson: p ? JSON.stringify(p) : '' };
      },
      voterAddresses: () => ({
        votersJson: JSON.stringify([
          { address: 'tc1big', votecoin_balance: 600_000, total_votes: 0, is_active: true },
          { address: 'tc1small', votecoin_balance: 1000, total_votes: 0, is_active: true },
        ]),
      }),
      voteVoter: (req) => ({ voterJson: JSON.stringify({ address: req.address, votecoin_balance: 600_000, total_votes: 3, periods_active: 1 }) }),
      getVoterAddress: () => ({ address: 'tc1big' }),
      slotList: () => ({ slotsJson: '[]' }),
      getWalletAddresses: () => ({ addresses: ['tc1big', 'tc1small'] }),
      voteList: () => ({ votesJson: '[]' }),
      voteSubmit: (req, ctx) => {
        guard(ctx.requestHeader.get(walletPasswordHeader));
        calls.submits.push({ votes: JSON.parse(req.votesJson), voter: req.voter });
        return { txid: 'a'.repeat(64) };
      },
      voteReveal: (req, ctx) => {
        guard(ctx.requestHeader.get(walletPasswordHeader));
        calls.reveals.push({ period: req.votingPeriod, voter: req.voter });
        return { txid: 'b'.repeat(64) };
      },
      importPrivateKey: (req, ctx) => {
        guard(ctx.requestHeader.get(walletPasswordHeader));
        calls.imports.push(req.privateKey);
        return { address: 'tc1imported' };
      },
      refreshWallet: (_req, ctx) => {
        guard(ctx.requestHeader.get(walletPasswordHeader));
        calls.refreshes++;
        return {};
      },
    });
  });
  render(
    <RpcProvider transport={transport}>
      {page === 'voting' ? <Voting /> : <ImportKeyDialog onClose={() => {}} />}
    </RpcProvider>,
  );
  return calls;
}

async function confirm(password: string) {
  const dialog = await screen.findByRole('dialog');
  fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: password } });
  fireEvent.click(within(dialog).getByRole('button', { name: /^Confirm/ }));
  return dialog;
}

describe('Voting', () => {
  it('seals a ballot that answers every decision, as the picked voter', async () => {
    const calls = renderVoting();
    expect(await screen.findByText('Decisions in period 4')).toBeTruthy();
    const submit = screen.getByRole('button', { name: 'Submit ballot' }) as HTMLButtonElement;
    fireEvent.click(within(screen.getByRole('tablist', { name: 'Answer to Will it rain?' })).getByRole('tab', { name: 'Yes' }));
    expect(submit.disabled).toBe(true);
    fireEvent.click(screen.getByRole('button', { name: 'Rest inconclusive' }));
    expect(submit.disabled).toBe(false);
    fireEvent.click(submit);

    const dialog = await confirm('nope');
    expect(await within(dialog).findByText('wrong wallet password')).toBeTruthy();
    await confirm('kitpass');
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(calls.submits).toEqual([
      {
        votes: [
          { decision_id: 'd1', vote_value: 1 },
          { decision_id: 'd2', vote_value: null },
        ],
        voter: 'tc1big',
      },
    ]);
    expect(await screen.findByText('Ballot sealed')).toBeTruthy();
    expect(JSON.parse(localStorage.getItem('truthcoin-sealed-ballots') ?? '[]')).toEqual(['4:tc1big']);
    expect(calls.reads.length).toBeGreaterThan(0);
  });

  it('takes a second tap on the picked answer away', async () => {
    renderVoting();
    const answers = await screen.findByRole('tablist', { name: 'Answer to Will it rain?' });
    fireEvent.click(within(answers).getByRole('tab', { name: 'No' }));
    expect(screen.getByText('1 of 2 answered')).toBeTruthy();
    fireEvent.click(within(answers).getByRole('tab', { name: 'No' }));
    expect(screen.getByText('0 of 2 answered')).toBeTruthy();
  });

  it('reveals the sealed ballot of the closed period', async () => {
    localStorage.setItem('truthcoin-sealed-ballots', JSON.stringify(['3:tc1big']));
    const calls = renderVoting();
    expect(await screen.findByText('Reveal your ballot')).toBeTruthy();
    expect(screen.getByText('The reveal window lasts 2 blocks. An unrevealed ballot is lost.')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Reveal ballot' }));
    await confirm('kitpass');
    await waitFor(() => expect(calls.reveals).toEqual([{ period: 3, voter: 'tc1big' }]));
    expect(await screen.findByText('Ballot revealed')).toBeTruthy();
    expect(localStorage.getItem('truthcoin-sealed-ballots')).toBe('[]');
  });

  it('reveals a ballot that another device sealed', async () => {
    const calls = renderVoting();
    expect(await screen.findByText('Period 3 has closed. If this address sealed a ballot on another device, reveal it now.')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Reveal ballot' }));
    await confirm('kitpass');
    await waitFor(() => expect(calls.reveals).toEqual([{ period: 3, voter: 'tc1big' }]));
    expect(await screen.findByText('Ballot revealed')).toBeTruthy();
  });

  it('imports a private key with the password and refreshes the wallet', async () => {
    const calls = renderVoting('import');
    const dialog = await screen.findByRole('dialog');
    fireEvent.change(within(dialog).getByLabelText('Private key'), { target: { value: 'ab' } });
    expect(within(dialog).getByText('A key is 64 characters long. This one is 2.')).toBeTruthy();
    fireEvent.change(within(dialog).getByLabelText('Private key'), { target: { value: ` ${'c'.repeat(64)} ` } });
    fireEvent.change(within(dialog).getByLabelText('Wallet password'), { target: { value: 'kitpass' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Import key' }));
    expect(await screen.findByText('Key imported')).toBeTruthy();
    expect(screen.getByText('tc1imported')).toBeTruthy();
    expect(calls.imports).toEqual(['c'.repeat(64)]);
    expect(calls.refreshes).toBe(1);
  });
});
