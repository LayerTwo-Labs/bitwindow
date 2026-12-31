import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ImportKeyPanel } from '@/components/truthcoin-import-key';
import { Voting } from '@/components/truthcoin-voting';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';
import { RpcProvider } from '@/lib/rpc';

const push = vi.fn();
vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=truthcoin&tab=voting'),
}));

beforeEach(() => localStorage.clear());
afterEach(cleanup);

let failNext = false;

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
  const guard = () => {
    if (failNext) {
      failNext = false;
      throw new ConnectError('wallet is locked', Code.FailedPrecondition);
    }
  };
  const read = (name: string) => {
    calls.reads.push(name);
  };
  const transport = createRouterTransport(({ service }) => {
    service(OrchestratorService, {
      getBallotAutoReveal: () => {
        read('autoReveal');
        return { enabled: false };
      },
    });
    service(TruthcoinService, {
      slotStatus: () => ({ statusJson: JSON.stringify({ is_testing_mode: true, blocks_per_period: 26, current_period: 4 }) }),
      votePeriod: (req) => {
        read('period');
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
      voteSubmit: (req) => {
        guard();
        calls.submits.push({ votes: JSON.parse(req.votesJson), voter: req.voter });
        return { txid: 'a'.repeat(64) };
      },
      voteReveal: (req) => {
        guard();
        calls.reveals.push({ period: req.votingPeriod, voter: req.voter });
        return { txid: 'b'.repeat(64) };
      },
      importPrivateKey: (req) => {
        guard();
        calls.imports.push(req.privateKey);
        return { address: 'tc1imported' };
      },
      refreshWallet: () => {
        guard();
        calls.refreshes++;
        return {};
      },
    });
  });
  render(
    <RpcProvider transport={transport}>
      {page === 'voting' ? <Voting /> : <ImportKeyPanel onClose={() => {}} />}
    </RpcProvider>,
  );
  return calls;
}

async function confirm(title: string, fail = false) {
  const panel = await screen.findByRole('region', { name: title });
  failNext = fail;
  fireEvent.click(within(panel).getByRole('button', { name: /^Confirm/ }));
  return panel;
}

/** Opens the answer panel of the decision and picks the answer. */
async function answer(question: string, label: string) {
  fireEvent.click(await screen.findByRole('button', { name: new RegExp(question.replace('?', '\\?')) }));
  const panel = await screen.findByRole('region', { name: 'Your Answer' });
  fireEvent.click(within(panel).getByRole('button', { name: label }));
  return panel;
}

describe('Voting', () => {
  it('opens the vote simulator from Other Actions', async () => {
    renderVoting();
    const actions = await screen.findByText('Other Actions');
    fireEvent.click(within(actions.closest('section') ?? document.body).getByRole('button', { name: 'Vote Simulator' }));
    expect(push).toHaveBeenCalledWith('/chain?name=truthcoin&tab=simulator');
  });

  it('seals a ballot that answers every decision, as the picked voter', async () => {
    const calls = renderVoting();
    expect(await screen.findByText('Decisions in Period 4')).toBeTruthy();
    const panel = await answer('Will it rain?', 'Yes');
    fireEvent.click(within(panel).getByRole('button', { name: 'Back' }));
    const ballot = await screen.findByRole('region', { name: 'Your Ballot' });
    const submit = within(ballot).getByRole('button', { name: 'Submit Ballot' }) as HTMLButtonElement;
    expect(submit.disabled).toBe(true);
    fireEvent.click(within(ballot).getByRole('button', { name: 'Rest Inconclusive' }));
    expect(submit.disabled).toBe(false);
    fireEvent.click(submit);

    const confirmPanel = await confirm('Submit Ballot', true);
    expect(await within(confirmPanel).findByText('Wallet is locked')).toBeTruthy();
    await confirm('Submit Ballot');
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Submit Ballot' })).toBeNull());
    expect(calls.submits).toEqual([
      {
        votes: [
          { decision_id: 'd1', vote_value: 1 },
          { decision_id: 'd2', vote_value: null },
        ],
        voter: 'tc1big',
      },
    ]);
    expect((await screen.findAllByText('Ballot sealed')).length).toBeGreaterThan(0);
    expect(JSON.parse(localStorage.getItem('truthcoin-sealed-ballots') ?? '[]')).toEqual(['4:tc1big']);
    expect(calls.reads.length).toBeGreaterThan(0);
  });

  it('takes a second tap on the picked answer away', async () => {
    renderVoting();
    const panel = await answer('Will it rain?', 'No');
    expect(screen.getByText('1 of 2 answered')).toBeTruthy();
    fireEvent.click(within(panel).getByRole('button', { name: 'No' }));
    expect(screen.getByText('0 of 2 answered')).toBeTruthy();
  });

  it('reveals the sealed ballot of the closed period', async () => {
    localStorage.setItem('truthcoin-sealed-ballots', JSON.stringify(['3:tc1big']));
    const calls = renderVoting();
    fireEvent.click(await screen.findByRole('button', { name: /^Reveal Your Ballot/ }));
    const panel = await screen.findByRole('region', { name: 'Reveal Your Ballot' });
    expect(within(panel).getByText('The reveal window lasts 2 blocks. An unrevealed ballot is lost.')).toBeTruthy();
    fireEvent.click(within(panel).getByRole('button', { name: 'Reveal Ballot' }));
    await waitFor(() => expect(calls.reveals).toEqual([{ period: 3, voter: 'tc1big' }]));
    expect(await screen.findByRole('region', { name: 'Ballot Revealed' })).toBeTruthy();
    expect(localStorage.getItem('truthcoin-sealed-ballots')).toBe('[]');
  });

  it('reveals a ballot that another device sealed', async () => {
    const calls = renderVoting();
    fireEvent.click(await screen.findByRole('button', { name: /^Reveal Your Ballot/ }));
    const panel = await screen.findByRole('region', { name: 'Reveal Your Ballot' });
    expect(within(panel).getByText('Period 3 has closed. If this address sealed a ballot on another device, reveal it now.')).toBeTruthy();
    fireEvent.click(within(panel).getByRole('button', { name: 'Reveal Ballot' }));
    await waitFor(() => expect(calls.reveals).toEqual([{ period: 3, voter: 'tc1big' }]));
    expect(await screen.findByRole('region', { name: 'Ballot Revealed' })).toBeTruthy();
  });

  it('imports a private key and refreshes the wallet', async () => {
    const calls = renderVoting('import');
    const panel = await screen.findByRole('region', { name: 'Import Private Key' });
    fireEvent.change(within(panel).getByLabelText('Private Key'), { target: { value: 'ab' } });
    expect(within(panel).getByText('A key is 64 characters long. This one is 2.')).toBeTruthy();
    fireEvent.change(within(panel).getByLabelText('Private Key'), { target: { value: ` ${'c'.repeat(64)} ` } });
    fireEvent.click(within(panel).getByRole('button', { name: 'Import Key' }));
    expect(await screen.findByText('Key Imported')).toBeTruthy();
    expect(calls.imports).toEqual(['c'.repeat(64)]);
    expect(calls.refreshes).toBe(1);
  });
});
