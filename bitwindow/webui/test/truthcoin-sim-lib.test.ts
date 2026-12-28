import { describe, expect, it } from 'vitest';
import {
  addVoter,
  parseSimResult,
  readScenarioText,
  readSimDraft,
  type SimChainPeriod,
  type SimChainVote,
  type SimRequest,
  type SimResult,
  scenarioText,
  simCategory,
  simDefaultVoters,
  simDraftOf,
  simFills,
  simOutcomeLabel,
  simPresets,
  simScaled,
  simUnresolvedNote,
  simVoteLabel,
  simVoter,
  unitsOf,
  votecoinTotal,
  withDecision,
  withVote,
} from '@/lib/truthcoin-sim';
import { hasVotes, lastVotes, type SimNode, SimulatorStore } from '@/lib/truthcoin-sim-store';

/** An answer that moves 1000 units from the last voter to the first. */
function answer(request: SimRequest): SimResult {
  const n = request.voters.length;
  return {
    decisions: request.decisions.map(() => ({ outcome: 1, categoricalWinner: null, hadVotes: true, weightedMean: null, deadlocked: false })),
    scores: request.voters.map((v, i) => [v.reputation, v.reputation + (i === 0 ? 1000 : i === n - 1 ? -1000 : 0)]),
    firstLoading: [],
    certainty: 0.8,
    firstScores: [],
    catchTolerance: 0.2,
  };
}

type Fake = SimNode & {
  calls: SimRequest[];
  fail: string | null;
  periods: Map<number, SimChainPeriod>;
  holderList: { address: string; votecoin: number }[];
  voteRows: SimChainVote[];
  current: number;
};

function fakeNode(): Fake {
  const node: Fake = {
    calls: [],
    fail: null,
    periods: new Map(),
    holderList: [],
    voteRows: [],
    current: 0,
    simulate: async (request) => {
      node.calls.push(request);
      if (node.fail) {
        throw new Error(node.fail);
      }
      return answer(request);
    },
    currentPeriod: async () => node.current,
    period: async (id) => node.periods.get(id) ?? null,
    holders: async () => node.holderList,
    votes: async () => node.voteRows,
  };
  return node;
}

function store(debounce = 0) {
  const sim = new SimulatorStore(debounce);
  const node = fakeNode();
  sim.attach(node);
  return { sim, node };
}

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

describe('truthcoin-sim', () => {
  it('splits weights into units that sum to all Votecoin', () => {
    const scenario = simPresets[0].scenario(simDefaultVoters);
    const units = unitsOf(scenario);
    expect(units.reduce((a, b) => a + b, 0)).toBe(votecoinTotal);
    expect(units.every((u) => u >= 1)).toBe(true);
    const exact = { ...scenario, voters: [simVoter('a', 600_000), simVoter('b', 400_000)], votes: [[], []] };
    expect(unitsOf(exact)).toEqual([600_000, 400_000]);
  });

  it('fits every preset to the voters present', () => {
    for (const preset of simPresets) {
      const scenario = preset.scenario(['a', 'b', 'c', 'd', 'e']);
      expect(scenario.voters).toHaveLength(5);
      expect(scenario.votes.every((row) => row.length === scenario.decisions.length)).toBe(true);
    }
    const liars = simPresets.find((p) => p.name === '51% Liars')?.scenario(['a', 'b', 'c', 'd', 'e']);
    expect(liars?.votes.filter((row) => row[0] === 0)).toHaveLength(2);
    const late = simPresets.find((p) => p.name === 'Late Revealers')?.scenario(['a', 'b', 'c', 'd']);
    expect(late?.voters.map((v) => v.revealHeight)).toEqual([1, 5, 1, 5]);
  });

  it('copies and pastes a scenario', () => {
    const scenario = withDecision(simPresets[0].scenario(simDefaultVoters), simScaled('Price', 0, 10, 0.5), null);
    const read = readScenarioText(scenarioText(scenario));
    expect(read).toEqual({ scenario });
    expect(readScenarioText('[1]')).toEqual({ problem: 'The clipboard holds no scenario' });
    expect(readScenarioText('{"voters":[{"name":"a"}],"decisions":[],"votes":[]}')).toEqual({
      problem: 'The clipboard holds no scenario: Votes need one row per voter and one value per decision',
    });
    expect(readScenarioText('{"voters":"x"}')).toEqual({ problem: 'The clipboard holds no scenario: Not a scenario' });
    const broken = readScenarioText('nope');
    expect('problem' in broken && broken.problem.startsWith('The clipboard holds no scenario: ')).toBe(true);
  });

  it('reads the answer of vote_simulate', () => {
    const result = parseSimResult(
      JSON.stringify({
        decisions: [{ outcome: 1.0, categorical_winner: null, had_votes: true, weighted_mean: 0.7, deadlocked: true }],
        score_changes: [{ old_score: 600000, new_score: 731250 }],
        first_loading: [0.0],
        certainty: 0.805,
        voter_traces: [{ first_score: -0.08 }],
        catch_tolerance: 0.2,
      }),
    );
    expect(result.decisions[0]).toEqual({ outcome: 1, categoricalWinner: null, hadVotes: true, weightedMean: 0.7, deadlocked: true });
    expect(result.scores).toEqual([[600000, 731250]]);
    expect(result.firstScores).toEqual([-0.08]);
    expect(() => parseSimResult('{"decisions":[{}]}')).toThrow('vote_simulate sent no outcome');
  });

  it('labels votes and outcomes', () => {
    const category = simCategory('c', ['x', 'y']);
    expect(simVoteLabel(category, 2)).toBe('Inconclusive');
    expect(simVoteLabel(category, null)).toBe('–');
    const outcome = { outcome: 0, categoricalWinner: 1, hadVotes: true, weightedMean: null, deadlocked: false };
    expect(simOutcomeLabel(category, outcome)).toBe('y');
    expect(simOutcomeLabel(category, { ...outcome, categoricalWinner: 2 })).toBe('Inconcl.');
    expect(simOutcomeLabel(category, { ...outcome, hadVotes: false })).toBe('No votes');
  });

  it('says why a decision is unresolved', () => {
    const scenario = simPresets[0].scenario(simDefaultVoters);
    const result = answer({ voters: [], decisions: scenario.decisions, votes: [] });
    expect(simUnresolvedNote(scenario, result)).toBeNull();
    result.decisions[0] = { ...result.decisions[0], outcome: 0.5 };
    expect(simUnresolvedNote(scenario, result)).toContain('40% to 60% of reputation votes Yes');
  });

  it('reads the decision form', () => {
    expect(readSimDraft({ ...simDraftOf(null), kind: 'scaled', min: '5', max: '1' })).toEqual({
      error: 'The range needs a minimum below its maximum and a step above 0',
    });
    expect(readSimDraft({ ...simDraftOf(null), kind: 'category', options: ['Paris, Texas', ''] })).toEqual({
      error: 'A categorical decision needs at least 2 options',
    });
    expect(readSimDraft({ ...simDraftOf(null), kind: 'category', options: [' Paris, Texas ', 'Amadeus'] })).toEqual({
      decision: simCategory('Decision', ['Paris, Texas', 'Amadeus']),
    });
  });
});

describe('SimulatorStore', () => {
  it('asks the node once for edits in a row', async () => {
    const { sim, node } = store(30);
    sim.edit(withVote(sim.getState().scenario, 0, 0, 0));
    sim.edit(withVote(sim.getState().scenario, 0, 1, 1));
    expect(node.calls).toHaveLength(0);
    await wait(120);
    expect(node.calls).toHaveLength(1);
    expect(node.calls[0].votes[0].slice(0, 2)).toEqual([0, 1]);
    expect(sim.getState().result?.certainty).toBe(0.8);
  });

  it('marks a node without the method as unsupported', async () => {
    const { sim, node } = store();
    node.fail = 'Method not found';
    await sim.run();
    expect(sim.getState().unsupported).toBe(true);
    expect(sim.getState().result).toBeNull();
    node.fail = 'votecoin total is 3 units';
    await sim.run();
    expect(sim.getState().unsupported).toBe(false);
    expect(sim.getState().error).toContain('votecoin total');
  });

  it('starts the next period from the new reputation with no votes, and goes back', async () => {
    const { sim } = store();
    await sim.run();
    const first = sim.getState().scenario;
    const before = unitsOf(first);
    sim.nextPeriod();
    const state = sim.getState();
    expect(state.rounds).toEqual([before, [before[0] + 1000, ...before.slice(1, -1), before[before.length - 1] - 1000]]);
    expect(unitsOf(state.scenario)).toEqual(state.rounds[1]);
    expect(hasVotes(state)).toBe(false);
    expect(lastVotes(state)).toEqual(first.votes);

    sim.back();
    expect(sim.getState().scenario).toBe(first);
    expect(sim.getState().rounds).toEqual([]);
    expect(sim.getState().history).toEqual([]);
  });

  it('casts a pattern on the decisions that take it and keeps reputation', () => {
    const { sim } = store(10_000);
    sim.edit(withDecision(sim.getState().scenario, simCategory('c', ['x', 'y']), 1));
    const units = unitsOf(sim.getState().scenario);
    sim.fill(sim.getState().scenario.voters.map(() => [0.5]));
    expect(unitsOf(sim.getState().scenario)).toEqual(units);
    for (const row of sim.getState().scenario.votes) {
      expect(row).toEqual([0.5, null, 0.5, 0.5]);
    }
    const disagree = simFills.find((f) => f.name === 'Last Voter Disagrees');
    sim.fill(disagree?.rows(4, Math.random) ?? []);
    const votes = sim.getState().scenario.votes;
    expect(votes[0]).toEqual(votes[1]);
    expect(votes[0]).not.toEqual(votes[3]);
    sim.clearVotes();
    expect(hasVotes(sim.getState())).toBe(false);
  });

  it('names a scaled vote outside its range without asking the node', async () => {
    const { sim, node } = store(10_000);
    sim.edit(withDecision(sim.getState().scenario, simScaled('Price', 0, 100), 0));
    await sim.run();
    const calls = node.calls.length;
    sim.edit(withVote(sim.getState().scenario, 0, 0, 150));
    await sim.run();
    expect(sim.getState().error).toBe(`${sim.getState().scenario.voters[0].name}: "Price" takes 0 to 100`);
    expect(node.calls).toHaveLength(calls);
  });

  it('a new voter restarts the rounds', async () => {
    const { sim } = store(10_000);
    await sim.run();
    sim.nextPeriod();
    sim.edit(addVoter(sim.getState().scenario, simVoter('Voter 5', 10)));
    expect(sim.getState().rounds).toEqual([]);
    expect(unitsOf(sim.getState().scenario).reduce((a, b) => a + b, 0)).toBe(votecoinTotal);
  });

  it('fills the scenario from a period of the chain', async () => {
    const { sim, node } = store(10_000);
    node.periods.set(7, {
      id: 7,
      status: 'Resolved',
      decisions: [
        { id: '80070001', question: 'Second', standard: true, type: 'Binary' },
        { id: '80070000', question: 'First', standard: true, type: { Scaled: { min: 0, max: 10, increment: 1 } } },
        { id: '80070002', question: 'Other', standard: false, type: 'Binary' },
      ],
      scoreChanges: new Map([
        ['bbb', 400_000],
        ['aaa', 600_000],
      ]),
    });
    node.voteRows = [
      { voter: 'aaa', decisionId: '80070000', value: 4, height: 12 },
      { voter: 'bbb', decisionId: '80070001', value: 1, height: 15 },
    ];
    expect(await sim.loadPeriod(node, 7)).toBeNull();
    const { scenario } = sim.getState();
    expect(scenario.decisions.map((d) => d.question)).toEqual(['First', 'Second']);
    expect(scenario.decisions[0].kind).toBe('scaled');
    expect(unitsOf(scenario)).toEqual([600_000, 400_000]);
    expect(scenario.voters.map((v) => v.revealHeight)).toEqual([12, 15]);
    expect(scenario.votes).toEqual([
      [4, null],
      [null, 1],
    ]);
  });

  it('reads balances as percent for a period without consensus', async () => {
    const { sim, node } = store(10_000);
    node.periods.set(8, { id: 8, status: 'Active', decisions: [{ id: 'd', question: 'Only', standard: true, type: 'Binary' }], scoreChanges: null });
    node.holderList = [
      { address: 'aaa', votecoin: 300 },
      { address: 'bbb', votecoin: 100 },
    ];
    expect(await sim.loadPeriod(node, 8)).toBeNull();
    expect(sim.getState().scenario.voters.map((v) => v.weight)).toEqual([75, 25]);
    expect(unitsOf(sim.getState().scenario)).toEqual([750_000, 250_000]);
  });

  it('lists the periods that hold decisions, newest first', async () => {
    const { sim, node } = store();
    node.current = 3;
    const decision = { id: 'd', question: '', standard: true, type: 'Binary' };
    node.periods.set(1, { id: 1, status: 'Closed', decisions: [], scoreChanges: null });
    node.periods.set(2, { id: 2, status: 'Resolved', decisions: [decision, decision], scoreChanges: null });
    node.periods.set(3, { id: 3, status: 'Active', decisions: [decision], scoreChanges: null });
    expect(await sim.periods(node)).toEqual([
      { id: 3, status: 'Active', decisions: 1 },
      { id: 2, status: 'Resolved', decisions: 2 },
    ]);
  });

  it('keeps the scenario when a period is missing', async () => {
    const { sim, node } = store();
    const before = sim.getState().scenario;
    expect(await sim.loadPeriod(node, 99)).toContain('not found');
    expect(sim.getState().scenario).toBe(before);
  });
});
