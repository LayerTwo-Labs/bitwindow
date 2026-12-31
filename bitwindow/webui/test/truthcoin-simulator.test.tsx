import { Code, ConnectError, createRouterTransport } from '@connectrpc/connect';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/chain',
  useSearchParams: () => new URLSearchParams('name=truthcoin&tab=simulator'),
}));

type Request = { voters: { reputation: number }[]; decisions: unknown[]; votes: (number | null)[][] };
type Reply = (request: Request) => unknown;

/** An answer that moves 1000 units from the last voter to the first. */
const answer: Reply = (request) => ({
  decisions: request.decisions.map(() => ({ outcome: 1, categorical_winner: null, had_votes: true })),
  score_changes: request.voters.map((v, i) => ({
    old_score: v.reputation,
    new_score: v.reputation + (i === 0 ? 1000 : i === request.voters.length - 1 ? -1000 : 0),
  })),
  first_loading: [],
  certainty: 0.8,
});

const periods: Record<number, unknown> = {
  40: {
    period_id: 40,
    status: 'Resolved',
    decisions: [
      { decision_id_hex: 'a1', header: 'Rain?', is_standard: true, decision_type: 'Binary' },
      { decision_id_hex: 'a2', header: 'Price', is_standard: true, decision_type: { Scaled: { min: 0, max: 10, increment: 1 } } },
    ],
    consensus: { score_changes: { tc1aaaaaaaaaaaa: { old_score: 1_000_000, new_score: 1_000_000 } } },
  },
};

let reply: Reply = answer;
let failWith: string | null = null;

beforeEach(() => {
  reply = answer;
  failWith = null;
  vi.resetModules();
});
afterEach(cleanup);

async function open() {
  const calls: Request[] = [];
  const transport = createRouterTransport(({ service }) => {
    service(TruthcoinService, {
      callRaw: (req) => {
        const request = (JSON.parse(req.paramsJson) as Request[])[0];
        calls.push(request);
        if (failWith) {
          throw new ConnectError(failWith, Code.Unknown);
        }
        return { resultJson: JSON.stringify(reply(request)) };
      },
      slotStatus: () => ({ statusJson: JSON.stringify({ current_period: 41 }) }),
      votePeriod: (req) => ({ periodJson: JSON.stringify(periods[req.periodId ?? -1] ?? null) }),
      voteVoters: () => ({ votersJson: '[]' }),
      voteList: () => ({
        votesJson: JSON.stringify([{ voter_address: 'tc1aaaaaaaaaaaa', decision_id: 'a2', vote_value: 4, block_height: 9 }]),
      }),
    });
  });
  const { VoteSimulator } = await import('@/components/truthcoin-simulator');
  const { simulator } = await import('@/lib/truthcoin-sim-store');
  const { RpcProvider } = await import('@/lib/rpc');
  const onBack = vi.fn();
  render(
    <RpcProvider transport={transport}>
      <VoteSimulator onBack={onBack} />
    </RpcProvider>,
  );
  return { calls, simulator, onBack };
}

const pick = async (link: string, item: string) => {
  fireEvent.click(screen.getByRole('button', { name: link }));
  fireEvent.click(await screen.findByRole('menuitem', { name: item }));
};

describe('VoteSimulator', () => {
  it('shows the outcomes and reputation that the node answers', async () => {
    const { calls, onBack } = await open();
    expect(await screen.findByText('Certainty 80.0%')).toBeTruthy();
    expect(calls).toHaveLength(1);
    expect(screen.getByText('Outcome')).toBeTruthy();
    expect(screen.getByText('+0.10%')).toBeTruthy();
    expect(screen.getByText('-0.10%')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(onBack).toHaveBeenCalled();
  });

  it('steps a binary vote with a click and asks again', async () => {
    const { calls, simulator } = await open();
    await screen.findByText('Certainty 80.0%');
    const cell = screen.getByRole('button', { name: 'Vote of Alice on Did it rain in Paris?' });
    expect(simulator.getState().scenario.votes[0][0]).toBe(1);
    fireEvent.click(cell);
    expect(simulator.getState().scenario.votes[0][0]).toBe(0);
    await waitFor(() => expect(calls).toHaveLength(2));
    expect(calls[1].votes[0][0]).toBe(0);
    fireEvent.click(cell);
    expect(simulator.getState().scenario.votes[0][0]).toBe(0.5);
    fireEvent.click(cell);
    expect(simulator.getState().scenario.votes[0][0]).toBeNull();
  });

  it('adds a categorical decision with a comma in an option', async () => {
    const { simulator } = await open();
    fireEvent.click(screen.getByRole('button', { name: 'Add Decision' }));
    const panel = await screen.findByRole('region', { name: 'Add a Decision' });
    fireEvent.click(within(panel).getByRole('tab', { name: 'Categorical' }));
    fireEvent.change(within(panel).getByPlaceholderText('Option 1'), { target: { value: 'Paris, Texas' } });
    fireEvent.change(within(panel).getByPlaceholderText('Option 2'), { target: { value: 'Amadeus' } });
    fireEvent.click(within(panel).getByRole('button', { name: 'Save' }));
    const last = simulator.getState().scenario.decisions.at(-1);
    expect(last).toEqual({ kind: 'category', question: 'Decision', options: ['Paris, Texas', 'Amadeus'] });
    expect(screen.queryByRole('region', { name: 'Add a Decision' })).toBeNull();
  });

  it('adds a voter with no votes and opens its panel', async () => {
    const { simulator } = await open();
    fireEvent.click(screen.getByRole('button', { name: 'Add Voter' }));
    const { scenario } = simulator.getState();
    expect(scenario.voters).toHaveLength(5);
    expect(scenario.votes[4].every((v) => v === null)).toBe(true);
    const panel = await screen.findByRole('region', { name: 'Voter 5' });
    fireEvent.change(within(panel).getByLabelText('Name'), { target: { value: 'Zoe' } });
    fireEvent.change(within(panel).getByLabelText('Reveal Block'), { target: { value: '7' } });
    expect(simulator.getState().scenario.voters[4]).toMatchObject({ name: 'Zoe', revealHeight: 7 });
    fireEvent.click(within(panel).getByRole('button', { name: 'Remove Voter' }));
    expect(simulator.getState().scenario.voters).toHaveLength(4);
  });

  it('submits a period, draws the rounds, and goes back', async () => {
    const { simulator } = await open();
    await screen.findByText('Certainty 80.0%');
    expect(screen.queryByText('Reputation at the Start of Each Period')).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Submit Period 1' }));
    expect(await screen.findByText('Reputation at the Start of Each Period')).toBeTruthy();
    expect(simulator.getState().rounds).toHaveLength(2);
    await pick('Fill', 'Same as Last Period');
    expect(simulator.getState().scenario.votes).toEqual(simulator.getState().history[0].votes);
    await screen.findByText('Certainty 80.0%');
    fireEvent.click(await screen.findByRole('button', { name: 'Back to Period 1' }));
    expect(await screen.findByRole('button', { name: 'Submit Period 1' })).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Back to Period 1' })).toBeNull();
    expect(simulator.getState().rounds).toEqual([]);
  });

  it('blocks Submit after Clear Votes', async () => {
    const { simulator } = await open();
    await screen.findByText('Certainty 80.0%');
    await pick('Fill', 'Clear Votes');
    const submit = screen.getByRole('button', { name: 'Submit Period 1' }) as HTMLButtonElement;
    expect(submit.disabled).toBe(true);
    expect(simulator.getState().rounds).toEqual([]);
  });

  it('fits a preset to the voters present', async () => {
    const { simulator } = await open();
    fireEvent.click(screen.getByRole('button', { name: 'Add Voter' }));
    await pick('Presets', '51% Liars');
    const { scenario } = simulator.getState();
    expect(scenario.voters).toHaveLength(5);
    expect(scenario.votes.filter((row) => row[0] === 0)).toHaveLength(2);
  });

  it('says why a decision is unresolved', async () => {
    reply = (request) => {
      const base = answer(request) as { decisions: Record<string, unknown>[] };
      base.decisions[0] = { ...base.decisions[0], outcome: 0.5, weighted_mean: 0.54 };
      return { ...base, catch_tolerance: 0.2 };
    };
    await open();
    expect(await screen.findByText('54.0%')).toBeTruthy();
    expect(screen.getByText(/40% to 60% of reputation votes Yes/)).toBeTruthy();
  });

  it('loads a period of the chain', async () => {
    const { simulator } = await open();
    fireEvent.click(screen.getByRole('button', { name: 'More Actions' }));
    fireEvent.click(await screen.findByRole('menuitem', { name: 'Load Period' }));
    const panel = await screen.findByRole('region', { name: 'Load a Period' });
    fireEvent.click(await within(panel).findByRole('button', { name: /Period 40/ }));
    await waitFor(() => expect(simulator.getState().scenario.decisions).toHaveLength(2));
    expect(simulator.getState().scenario.voters).toEqual([{ name: 'tc1aaa…aaaa', weight: 1_000_000, revealHeight: 9 }]);
    expect(simulator.getState().scenario.votes).toEqual([[null, 4]]);
    await waitFor(() => expect(screen.queryByRole('region', { name: 'Load a Period' })).toBeNull());
  });

  it('shows one card on a node without vote_simulate', async () => {
    failWith = 'Method not found';
    await open();
    expect(await screen.findByText('This node cannot simulate votes. Update the Truthcoin node.')).toBeTruthy();
    expect(screen.queryByText('Outcome')).toBeNull();
  });

  it('keeps the scenario when the page mounts again', async () => {
    const { simulator } = await open();
    fireEvent.click(screen.getByRole('button', { name: 'Add Voter' }));
    cleanup();
    const { VoteSimulator } = await import('@/components/truthcoin-simulator');
    const { RpcProvider } = await import('@/lib/rpc');
    render(
      <RpcProvider transport={createRouterTransport(() => {})}>
        <VoteSimulator onBack={() => {}} />
      </RpcProvider>,
    );
    expect(simulator.getState().scenario.voters).toHaveLength(5);
    expect(screen.getByRole('button', { name: 'Voter 5' })).toBeTruthy();
  });
});
