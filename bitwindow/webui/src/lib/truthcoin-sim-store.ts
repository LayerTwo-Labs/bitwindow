'use client';

import { ConnectError } from '@connectrpc/connect';
import { useEffect, useMemo, useSyncExternalStore } from 'react';
import { parseSlotStatus, parseVoterAddresses, type VotecoinHolder } from '@/lib/truthcoin';
import { useTruthcoin } from '@/lib/truthcoin-queries';
import {
  hasDecisions,
  parseSimPeriod,
  parseSimResult,
  parseSimVotes,
  problemOf,
  requestOf,
  type SimChainPeriod,
  type SimChainVote,
  type SimPeriod,
  type SimRequest,
  type SimResult,
  type SimScenario,
  scenarioOfPeriod,
  simDefaultVoters,
  simPresets,
  takes,
} from '@/lib/truthcoin-sim';

/** The node calls of the simulator. */
export type SimNode = {
  simulate: (request: SimRequest) => Promise<SimResult>;
  currentPeriod: () => Promise<number>;
  period: (periodId: number) => Promise<SimChainPeriod | null>;
  holders: () => Promise<VotecoinHolder[]>;
  votes: (periodId: number) => Promise<SimChainVote[]>;
};

export type SimState = {
  scenario: SimScenario;
  result: SimResult | null;
  error: string | null;
  /** True when the node has no vote_simulate. */
  unsupported: boolean;
  /** Votecoin units of each voter at the start of each round so far. */
  rounds: number[][];
  /** The submitted periods, oldest first. */
  history: SimScenario[];
};

const periodsListed = 50;

const messageOf = (err: unknown) => ConnectError.from(err).rawMessage;

/** The votes of the period before this one, a row per voter. */
export const lastVotes = (state: SimState) => state.history.at(-1)?.votes ?? null;

/** True when at least one vote is cast. */
export const hasVotes = (state: SimState) => state.scenario.votes.some((row) => row.some((vote) => vote !== null));

/** Holds a made-up voting period and what the node resolves it to. */
export class SimulatorStore {
  private state: SimState = {
    scenario: simPresets[0].scenario(simDefaultVoters),
    result: null,
    error: null,
    unsupported: false,
    rounds: [],
    history: [],
  };
  private readonly listeners = new Set<() => void>();
  private node: SimNode | null = null;
  private timer: ReturnType<typeof setTimeout> | null = null;
  private asked = 0;

  /** debounceMs is how long an edit waits for the next one before the node gets the scenario. */
  constructor(private readonly debounceMs = 200) {}

  readonly subscribe = (listener: () => void) => {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  };

  readonly getState = () => this.state;

  attach(node: SimNode) {
    this.node = node;
  }

  private set(change: Partial<SimState>) {
    this.state = { ...this.state, ...change };
    for (const listener of this.listeners) {
      listener();
    }
  }

  private stopTimer() {
    if (this.timer !== null) {
      clearTimeout(this.timer);
      this.timer = null;
    }
  }

  /** Takes an edit of the scenario and resolves it after the debounce. */
  edit(next: SimScenario) {
    const restart = next.voters.length !== this.state.scenario.voters.length;
    this.set(restart ? { scenario: next, rounds: [], history: [] } : { scenario: next });
    this.stopTimer();
    this.timer = setTimeout(() => void this.run(), this.debounceMs);
  }

  /** Starts over from next. */
  load(next: SimScenario) {
    this.set({ rounds: [], history: [] });
    this.edit(next);
  }

  /** Asks the node to resolve the scenario. */
  async run() {
    this.stopTimer();
    const asked = ++this.asked;
    const problem = problemOf(this.state.scenario);
    if (problem !== null) {
      this.set({ error: problem, result: null });
      return;
    }
    const node = this.node;
    if (node === null) {
      return;
    }
    try {
      const result = await node.simulate(requestOf(this.state.scenario));
      if (asked === this.asked) {
        this.set({ result, error: null, unsupported: false });
      }
    } catch (err) {
      if (asked === this.asked) {
        const message = messageOf(err);
        this.set({ error: message, result: null, unsupported: message.toLowerCase().includes('method not found') });
      }
    }
  }

  /** Starts the next period: every voter keeps its new reputation and no vote is cast yet. */
  nextPeriod() {
    const { scenario, result } = this.state;
    const scores = result?.scores;
    if (!scores || scores.length !== scenario.voters.length) {
      return;
    }
    const rounds = [...(this.state.rounds.length === 0 ? [scores.map(([old]) => old)] : this.state.rounds), scores.map(([, next]) => next)];
    const kept = scenario.voters.flatMap((_, i) => (scores[i][1] > 0 ? [i] : []));
    const all = kept.length === scenario.voters.length;
    this.set({
      rounds: all ? rounds : [],
      history: all ? [...this.state.history, scenario] : [],
      scenario: {
        voters: kept.map((i) => ({ ...scenario.voters[i], weight: scores[i][1] })),
        decisions: scenario.decisions,
        votes: kept.map(() => scenario.decisions.map(() => null)),
      },
    });
    void this.run();
  }

  /** Returns to the period before this one, with the votes it was submitted with. */
  back() {
    const { history } = this.state;
    if (history.length === 0) {
      return;
    }
    const rounds = this.state.rounds.slice(0, -1);
    this.set({ scenario: history[history.length - 1], history: history.slice(0, -1), rounds: rounds.length < 2 ? [] : rounds });
    void this.run();
  }

  /** Starts over at period 1 with the default scenario for the voters present. */
  startOver() {
    this.load(simPresets[0].scenario(this.state.scenario.voters.map((v) => v.name)));
  }

  /** Removes every vote. */
  clearVotes() {
    const { scenario } = this.state;
    this.edit({ ...scenario, votes: scenario.voters.map(() => scenario.decisions.map(() => null)) });
  }

  /** Casts the votes of rows, a row per voter, on every decision that takes them. A short row repeats. */
  fill(rows: (number | null)[][]) {
    const { scenario } = this.state;
    if (rows.length !== scenario.voters.length) {
      return;
    }
    this.edit({
      ...scenario,
      votes: scenario.votes.map((row, i) =>
        scenario.decisions.map((decision, j) => {
          const vote = rows[i].length > 0 ? rows[i][j % rows[i].length] : null;
          return rows[i].length > 0 && takes(decision, vote) ? vote : row[j];
        }),
      ),
    });
  }

  /** The latest periods of the chain that hold decisions, newest first. */
  async periods(node: SimNode): Promise<SimPeriod[]> {
    const current = await node.currentPeriod();
    const ids: number[] = [];
    for (let id = current; id >= 1 && id > current - periodsListed; id--) {
      ids.push(id);
    }
    const found = await Promise.all(ids.map((id) => node.period(id)));
    return found.flatMap((period, i) => (hasDecisions(period) ? [{ id: ids[i], status: period.status, decisions: period.decisions.length }] : []));
  }

  /** Fills the scenario from a voting period of the chain. Returns what went wrong, or null. */
  async loadPeriod(node: SimNode, periodId: number): Promise<string | null> {
    try {
      const period = await node.period(periodId);
      const needHolders = period !== null && (period.scoreChanges === null || period.scoreChanges.size === 0);
      const holders = needHolders ? await node.holders() : null;
      const votes = period === null ? [] : await node.votes(periodId);
      const read = scenarioOfPeriod(periodId, period, holders, votes);
      if ('problem' in read) {
        return read.problem;
      }
      this.load(read.scenario);
      return null;
    } catch (err) {
      return messageOf(err);
    }
  }
}

/** The simulator of the app. It keeps the scenario while the user is on other pages. */
export const simulator = new SimulatorStore();

/** The node calls of the simulator, on the Truthcoin client. */
export function useSimNode(): SimNode {
  const client = useTruthcoin();
  return useMemo(
    () => ({
      simulate: async (request) =>
        parseSimResult((await client.callRaw({ method: 'vote_simulate', paramsJson: JSON.stringify([request]) })).resultJson),
      currentPeriod: async () => parseSlotStatus((await client.slotStatus({})).statusJson).currentPeriod,
      period: async (periodId) => parseSimPeriod((await client.votePeriod({ periodId })).periodJson),
      holders: async () => parseVoterAddresses((await client.voteVoters({})).votersJson),
      votes: async (periodId) => parseSimVotes((await client.voteList({ periodId })).votesJson),
    }),
    [client],
  );
}

/** The state of the store, with the Truthcoin node attached to it. */
export function useSimulator(store: SimulatorStore = simulator): { state: SimState; node: SimNode; store: SimulatorStore } {
  const node = useSimNode();
  useEffect(() => store.attach(node), [store, node]);
  const state = useSyncExternalStore(store.subscribe, store.getState, store.getState);
  return { state, node, store };
}
