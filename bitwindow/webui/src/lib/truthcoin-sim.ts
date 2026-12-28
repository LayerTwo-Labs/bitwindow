import { type Json, list, num, obj, str } from '@/lib/truthcoin';

/** All Votecoin, in units. The reputations of a scenario sum to it. */
export const votecoinTotal = 1_000_000;

export type SimDecisionKind = 'binary' | 'scaled' | 'category';

/** A decision of a made-up voting period. */
export type SimDecision =
  | { kind: 'binary'; question: string }
  | { kind: 'scaled'; question: string; min: number; max: number; increment: number }
  | { kind: 'category'; question: string; options: string[] };

/** A voter of a made-up voting period. Weight is the vote weight next to the other voters, on any positive scale. */
export type SimVoter = { name: string; weight: number; revealHeight: number };

/** The voters, decisions and votes of a made-up voting period. Votes has one row per voter and one value per decision. */
export type SimScenario = { voters: SimVoter[]; decisions: SimDecision[]; votes: (number | null)[][] };

/** What vote_simulate resolved a decision to. */
export type SimOutcome = {
  outcome: number;
  categoricalWinner: number | null;
  hadVotes: boolean;
  /** Reputation-weighted mean of the votes from 0 to 1. Null for a category. */
  weightedMean: number | null;
  deadlocked: boolean;
};

/** The answer of vote_simulate. */
export type SimResult = {
  decisions: SimOutcome[];
  /** Votecoin units of each voter before and after. */
  scores: [number, number][];
  firstLoading: number[];
  certainty: number;
  /** Score of each voter on the main axis of disagreement. */
  firstScores: number[];
  /** Width of the band around 0.5 in which a binary decision stays unresolved. */
  catchTolerance: number;
};

/** The request of vote_simulate. */
export type SimRequest = {
  voters: { reputation: number; reveal_height: number }[];
  decisions: unknown[];
  votes: (number | null)[][];
};

export const simBinary = (question: string): SimDecision => ({ kind: 'binary', question });

export const simScaled = (question: string, min: number, max: number, increment = 1): SimDecision => ({
  kind: 'scaled',
  question,
  min,
  max,
  increment,
});

export const simCategory = (question: string, options: string[]): SimDecision => ({ kind: 'category', question, options });

export const simVoter = (name: string, weight: number, revealHeight = 1): SimVoter => ({ name, weight, revealHeight });

/** The vote that answers Inconclusive. */
export function inconclusiveOf(decision: SimDecision): number {
  switch (decision.kind) {
    case 'binary':
      return 0.5;
    case 'scaled':
      return (decision.min + decision.max) / 2;
    case 'category':
      return decision.options.length;
  }
}

/** The decision type as the node reads it. */
export function nodeTypeOf(decision: SimDecision): unknown {
  switch (decision.kind) {
    case 'binary':
      return 'Binary';
    case 'scaled':
      return { Scaled: { min: decision.min, max: decision.max, increment: decision.increment } };
    case 'category':
      return { Category: { options: decision.options } };
  }
}

/** Thrown when a JSON text holds no scenario. */
export class SimFormatError extends Error {}

function needNumber(value: unknown): number {
  if (typeof value !== 'number') {
    throw new SimFormatError('Not a scenario');
  }
  return value;
}

/** Reads the decision type that the node writes. */
export function decisionOfNodeType(question: string, type: unknown): SimDecision {
  const t = obj(type);
  if (t.Scaled && typeof t.Scaled === 'object' && !Array.isArray(t.Scaled)) {
    const scaled = t.Scaled as Json;
    return simScaled(
      question,
      needNumber(scaled.min),
      needNumber(scaled.max),
      scaled.increment === undefined || scaled.increment === null ? 1 : needNumber(scaled.increment),
    );
  }
  const options = obj(t.Category).options;
  if (Array.isArray(options)) {
    return simCategory(question, options.map(String));
  }
  return simBinary(question);
}

/** True when vote is an answer to the decision. */
export function takes(decision: SimDecision, vote: number | null): boolean {
  if (vote === null) {
    return false;
  }
  switch (decision.kind) {
    case 'binary':
      return vote === 0 || vote === 0.5 || vote === 1;
    case 'scaled':
      return vote >= decision.min && vote <= decision.max;
    case 'category':
      return Number.isInteger(vote) && vote >= 0 && vote <= inconclusiveOf(decision);
  }
}

/** True when vote differs from a resolved outcome. A binary decision at 0.5 has no side to lose. */
export function lostTo(decision: SimDecision, vote: number, outcome: SimOutcome): boolean {
  if (!outcome.hadVotes) {
    return false;
  }
  if (decision.kind === 'binary' && outcome.outcome === inconclusiveOf(decision)) {
    return false;
  }
  return vote !== outcome.outcome;
}

/** The value with no decimals that say nothing, as in "4" or "0.5". */
export function simNumber(value: number): string {
  return Number.isInteger(value) ? String(value) : String(Number.parseFloat(value.toFixed(4)));
}

/** Votecoin units of each voter. They sum to votecoinTotal, and every voter holds at least one. */
export function unitsOf(scenario: SimScenario): number[] {
  const { voters } = scenario;
  const total = voters.reduce((sum, v) => sum + v.weight, 0);
  if (voters.length === 0 || total <= 0) {
    return voters.map(() => 0);
  }
  if (total === votecoinTotal && voters.every((v) => v.weight >= 1 && Number.isInteger(v.weight))) {
    return voters.map((v) => v.weight);
  }
  const spare = votecoinTotal - voters.length;
  const exact = voters.map((v) => (v.weight / total) * spare);
  const units = exact.map((share) => 1 + Math.floor(share));
  let left = votecoinTotal - units.reduce((sum, u) => sum + u, 0);
  const byRemainder = voters
    .map((_, i) => i)
    .sort((a, b) => exact[b] - Math.floor(exact[b]) - (exact[a] - Math.floor(exact[a])));
  for (const i of byRemainder) {
    if (left-- <= 0) {
      break;
    }
    units[i]++;
  }
  return units;
}

/** The first scaled vote outside its range, in words. */
export function problemOf(scenario: SimScenario): string | null {
  for (const [i, row] of scenario.votes.entries()) {
    for (const [j, vote] of row.entries()) {
      const decision = scenario.decisions[j];
      if (vote === null || decision.kind !== 'scaled') {
        continue;
      }
      if (vote < decision.min || vote > decision.max) {
        return `${scenario.voters[i].name}: "${decision.question}" takes ${String(decision.min)} to ${String(decision.max)}`;
      }
    }
  }
  return null;
}

export function requestOf(scenario: SimScenario): SimRequest {
  const reputation = unitsOf(scenario);
  return {
    voters: scenario.voters.map((v, i) => ({ reputation: reputation[i], reveal_height: v.revealHeight })),
    decisions: scenario.decisions.map(nodeTypeOf),
    votes: scenario.votes,
  };
}

export function withVote(scenario: SimScenario, voter: number, decision: number, value: number | null): SimScenario {
  return {
    ...scenario,
    votes: scenario.votes.map((row, i) => (i === voter ? row.map((old, j) => (j === decision ? value : old)) : row)),
  };
}

export function withVoter(scenario: SimScenario, index: number, voter: SimVoter): SimScenario {
  return { ...scenario, voters: scenario.voters.map((old, i) => (i === index ? voter : old)) };
}

export function addVoter(scenario: SimScenario, voter: SimVoter): SimScenario {
  return {
    ...scenario,
    voters: [...scenario.voters, voter],
    votes: [...scenario.votes, scenario.decisions.map(() => null)],
  };
}

export function removeVoter(scenario: SimScenario, index: number): SimScenario {
  return {
    ...scenario,
    voters: scenario.voters.filter((_, i) => i !== index),
    votes: scenario.votes.filter((_, i) => i !== index),
  };
}

/** Puts the decision at index, or at the end. The votes on a replaced decision are dropped. */
export function withDecision(scenario: SimScenario, decision: SimDecision, index: number | null): SimScenario {
  return {
    voters: scenario.voters,
    decisions: index === null ? [...scenario.decisions, decision] : scenario.decisions.map((old, j) => (j === index ? decision : old)),
    votes: scenario.votes.map((row) => (index === null ? [...row, null] : row.map((old, j) => (j === index ? null : old)))),
  };
}

export function removeDecision(scenario: SimScenario, index: number): SimScenario {
  return {
    voters: scenario.voters,
    decisions: scenario.decisions.filter((_, j) => j !== index),
    votes: scenario.votes.map((row) => row.filter((_, j) => j !== index)),
  };
}

/** The scenario as the text of Copy Scenario. */
export function scenarioText(scenario: SimScenario): string {
  return JSON.stringify({
    voters: scenario.voters.map((v) => ({ name: v.name, weight: v.weight, reveal_height: v.revealHeight })),
    decisions: scenario.decisions.map((d) => ({ question: d.question, type: nodeTypeOf(d) })),
    votes: scenario.votes,
  });
}

function needList(value: unknown): unknown[] {
  if (!Array.isArray(value)) {
    throw new SimFormatError('Not a scenario');
  }
  return value;
}

function needObject(value: unknown): Json {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    throw new SimFormatError('Not a scenario');
  }
  return value as Json;
}

const orDefault = (value: unknown, fallback: number): number => (value === undefined || value === null ? fallback : needNumber(value));

/** Reads a scenario of scenarioText. Throws a SimFormatError when json is no scenario. */
export function parseScenario(json: Json): SimScenario {
  const scenario: SimScenario = {
    voters: needList(json.voters).map((raw) => {
      const v = needObject(raw);
      return simVoter(str(v.name), orDefault(v.weight, 1), Math.trunc(orDefault(v.reveal_height, 1)));
    }),
    decisions: needList(json.decisions).map((raw) => {
      const d = needObject(raw);
      return decisionOfNodeType(str(d.question), d.type);
    }),
    votes: needList(json.votes).map((row) => needList(row).map((vote) => (vote === null || vote === undefined ? null : needNumber(vote)))),
  };
  const square =
    scenario.votes.length === scenario.voters.length && scenario.votes.every((row) => row.length === scenario.decisions.length);
  if (!square) {
    throw new SimFormatError('Votes need one row per voter and one value per decision');
  }
  return scenario;
}

/** The scenario of a pasted text, or why the text holds none. */
export function readScenarioText(text: string): { scenario: SimScenario } | { problem: string } {
  let json: unknown;
  try {
    json = JSON.parse(text);
  } catch (err) {
    return { problem: `The clipboard holds no scenario: ${err instanceof Error ? err.message : String(err)}` };
  }
  if (!json || typeof json !== 'object' || Array.isArray(json)) {
    return { problem: 'The clipboard holds no scenario' };
  }
  try {
    return { scenario: parseScenario(json as Json) };
  } catch (err) {
    if (err instanceof SimFormatError) {
      return { problem: `The clipboard holds no scenario: ${err.message}` };
    }
    throw err;
  }
}

function requiredNumber(value: unknown, what: string): number {
  if (typeof value !== 'number') {
    throw new Error(`vote_simulate sent no ${what}`);
  }
  return value;
}

/** Reads the result JSON of vote_simulate. */
export function parseSimResult(json: string): SimResult {
  const r = obj(JSON.parse(json));
  return {
    decisions: list(r.decisions)
      .map(obj)
      .map((d) => ({
        outcome: requiredNumber(d.outcome, 'outcome'),
        categoricalWinner: typeof d.categorical_winner === 'number' ? Math.trunc(d.categorical_winner) : null,
        hadVotes: d.had_votes === true,
        weightedMean: typeof d.weighted_mean === 'number' ? d.weighted_mean : null,
        deadlocked: d.deadlocked === true,
      })),
    scores: list(r.score_changes)
      .map(obj)
      .map((c) => [Math.trunc(requiredNumber(c.old_score, 'old score')), Math.trunc(requiredNumber(c.new_score, 'new score'))]),
    firstLoading: list(r.first_loading).map((l) => requiredNumber(l, 'loading')),
    certainty: num(r.certainty),
    firstScores: list(r.voter_traces)
      .map(obj)
      .map((t) => requiredNumber(t.first_score, 'voter score')),
    catchTolerance: num(r.catch_tolerance, 0.2),
  };
}

/** A decision of a chain period, as vote_period writes it. */
export type SimChainDecision = { id: string; question: string; standard: boolean; type: unknown };

/** A voting period of the chain, as vote_period writes it. ScoreChanges has the starting reputation of each voter once the period resolved. */
export type SimChainPeriod = {
  id: number;
  status: string;
  decisions: SimChainDecision[];
  scoreChanges: Map<string, number> | null;
};

/** A revealed vote of vote_list. */
export type SimChainVote = { voter: string; decisionId: string; value: number; height: number };

/** A voting period of the chain that can be loaded. */
export type SimPeriod = { id: number; status: string; decisions: number };

/** Reads vote_period. Null when the node knows no such period. */
export function parseSimPeriod(json: string): SimChainPeriod | null {
  const raw: unknown = json ? JSON.parse(json) : null;
  if (raw === null) {
    return null;
  }
  const p = obj(raw);
  const changes = obj(p.consensus).score_changes;
  return {
    id: num(p.period_id),
    status: str(p.status),
    decisions: list(p.decisions)
      .map(obj)
      .map((d) => ({ id: str(d.decision_id_hex), question: str(d.header), standard: d.is_standard !== false, type: d.decision_type })),
    scoreChanges: changes
      ? new Map(
          Object.entries(obj(changes)).map(([address, change]) => [address, Math.trunc(requiredNumber(obj(change).old_score, 'old score'))]),
        )
      : null,
  };
}

/** Reads vote_list. */
export function parseSimVotes(json: string): SimChainVote[] {
  return (json ? list(JSON.parse(json)) : []).map(obj).map((v) => ({
    voter: str(v.voter_address),
    decisionId: str(v.decision_id),
    value: requiredNumber(v.vote_value, 'vote value'),
    height: Math.trunc(num(v.block_height, 1)),
  }));
}

const shortName = (address: string) => (address.length > 10 ? `${address.slice(0, 6)}…${address.slice(-4)}` : address);

const byText = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);

/**
 * The scenario of a chain period, or why there is none. Holders has the Votecoin of each address, for a period with
 * no score changes yet.
 */
export function scenarioOfPeriod(
  periodId: number,
  period: SimChainPeriod | null,
  holders: { address: string; votecoin: number }[] | null,
  votes: SimChainVote[],
): { scenario: SimScenario } | { problem: string } {
  if (period === null) {
    return { problem: `Period ${periodId} was not found` };
  }
  const summaries = period.decisions.filter((d) => d.standard).sort((a, b) => byText(a.id, b.id));
  if (summaries.length === 0) {
    return { problem: `Period ${periodId} has no decisions` };
  }
  const reputation =
    period.scoreChanges && period.scoreChanges.size > 0
      ? period.scoreChanges
      : new Map((holders ?? []).map((h) => [h.address, Math.trunc(h.votecoin)]));
  const addresses = [...reputation.entries()]
    .filter(([, units]) => units > 0)
    .map(([address]) => address)
    .sort(byText);
  if (addresses.length === 0) {
    return { problem: `Period ${periodId} has no voters` };
  }
  const held = addresses.reduce((sum, a) => sum + (reputation.get(a) ?? 0), 0);
  const weightOf = (address: string) => {
    const units = reputation.get(address) ?? 0;
    return held === votecoinTotal ? units : (units / held) * 100;
  };
  const rows: (number | null)[][] = addresses.map(() => summaries.map(() => null));
  const heights = new Map<number, number>();
  for (const vote of votes) {
    const i = addresses.indexOf(vote.voter);
    const j = summaries.findIndex((d) => d.id === vote.decisionId);
    if (i < 0 || j < 0) {
      continue;
    }
    rows[i][j] = vote.value;
    heights.set(i, vote.height);
  }
  return {
    scenario: {
      voters: addresses.map((address, i) => simVoter(shortName(address), weightOf(address), heights.get(i) ?? 1)),
      decisions: summaries.map((d) => decisionOfNodeType(d.question, d.type)),
      votes: rows,
    },
  };
}

/** True when the period lists at least one decision. */
export const hasDecisions = (period: SimChainPeriod | null): period is SimChainPeriod => period !== null && period.decisions.length > 0;

const yes = 1;
const no = 0;

const questions = ['Did it rain in Paris?', 'Did the bill pass?', 'Did the team win?', 'Did the launch slip?'];
const truth: (number | null)[] = [yes, no, yes, no];
const lie: (number | null)[] = [no, yes, no, yes];

function binaryScenario(voters: SimVoter[], votes: (number | null)[][]): SimScenario {
  return { voters, decisions: questions.map(simBinary), votes };
}

/** The last liars of names hold share percent of reputation and vote against the truth. */
function liarsScenario(names: string[], liars: number, share: number, late = false): SimScenario {
  const count = Math.min(Math.max(liars, 0), names.length - 1);
  const honest = names.length - count;
  return binaryScenario(
    names.map((name, i) =>
      simVoter(name, i < honest ? (count === 0 ? 100 : 100 - share) / honest : share / count, late && i % 2 === 1 ? 5 : 1),
    ),
    names.map((_, i) => (i < honest ? truth : lie)),
  );
}

const half = (names: string[]) => Math.max(1, Math.floor(names.length / 2));

/** A vote pattern: a row per voter that repeats over the decisions. Random gives a number from 0 to 1. */
export type SimFill = { name: string; rows: (voters: number, random: () => number) => (number | null)[][] };

export const simFills: SimFill[] = [
  { name: 'All Agree', rows: (voters) => Array.from({ length: voters }, () => truth) },
  { name: 'Last Voter Disagrees', rows: (voters) => Array.from({ length: voters }, (_, i) => (i === voters - 1 ? lie : truth)) },
  {
    name: 'Half Disagree',
    rows: (voters) => Array.from({ length: voters }, (_, i) => (i < Math.floor((voters + 1) / 2) ? truth : lie)),
  },
  {
    name: 'Random',
    rows: (voters, random) => Array.from({ length: voters }, () => Array.from({ length: 64 }, () => (random() < 0.5 ? yes : no))),
  },
];

/** The voters a new simulation starts with. */
export const simDefaultVoters = ['Alice', 'Bob', 'Carol', 'Marc'];

/** A scenario to start from, made for the voters it gets. */
export type SimPreset = { name: string; scenario: (names: string[]) => SimScenario };

export const simPresets: SimPreset[] = [
  { name: 'Honest Majority', scenario: (names) => liarsScenario(names, Math.max(1, Math.floor(names.length / 4)), 20) },
  { name: '51% Liars', scenario: (names) => liarsScenario(names, half(names), 51) },
  { name: 'Colluding Minority', scenario: (names) => liarsScenario(names, half(names), 35) },
  {
    name: 'Abstainers',
    scenario: (names) => {
      const voting = Math.floor((names.length + 1) / 2);
      return binaryScenario(
        names.map((name) => simVoter(name, 100 / names.length)),
        names.map((_, i) => (i < voting ? truth : (i - voting) % 2 === 0 ? [yes, null, null, null] : [null, null, null, null])),
      );
    },
  },
  {
    name: 'One Whale',
    scenario: (names) =>
      binaryScenario(
        names.map((name, i) => simVoter(name, i === 0 ? (names.length === 1 ? 100 : 60) : 40 / (names.length - 1))),
        names.map((_, i) => (i === 0 ? lie : truth)),
      ),
  },
  { name: 'Tied Vote', scenario: (names) => liarsScenario(names, half(names), 50) },
  { name: 'Late Revealers', scenario: (names) => liarsScenario(names, half(names), 40, true) },
];

/** The vote of a menu that casts no vote. */
export const simNoVote = -1;

/** The answers a click on a binary cell steps through. Null casts no vote. */
export const simAnswers: (number | null)[] = [1, 0, 0.5, null];

/** A share of all Votecoin, such as "12.50%". */
export function simPercent(units: number): string {
  return `${((units / votecoinTotal) * 100).toFixed(2)}%`;
}

/** The weight of the voter as the voter panel shows it. Reputation kept from a submitted period is in units, and shows as a percentage. */
export function simShownWeight(scenario: SimScenario, voter: SimVoter): number {
  return scenario.voters.reduce((sum, v) => sum + v.weight, 0) === votecoinTotal ? (voter.weight / votecoinTotal) * 100 : voter.weight;
}

/** The scenario with weight for the voter at index, in the numbers of simShownWeight. */
export function withShownWeight(scenario: SimScenario, index: number, weight: number): SimScenario {
  return {
    ...scenario,
    voters: scenario.voters.map((other, k) => ({ ...other, weight: k === index ? weight : simShownWeight(scenario, other) })),
  };
}

/** The answers of a menu to the decision: no vote, then 1, 0 and 0.5, or the options of a category and Inconclusive. */
export function simVoteOptions(decision: SimDecision): { value: number; label: string }[] {
  return [
    { value: simNoVote, label: '–' },
    ...(decision.kind === 'category'
      ? [
          ...decision.options.map((label, index) => ({ value: index, label })),
          { value: inconclusiveOf(decision), label: 'Inconclusive' },
        ]
      : simAnswers.flatMap((answer) => (answer === null ? [] : [{ value: answer, label: simNumber(answer) }]))),
  ];
}

/** The words of a vote on the decision. */
export function simVoteLabel(decision: SimDecision, vote: number | null): string {
  if (vote === null) {
    return '–';
  }
  if (decision.kind === 'category') {
    return simVoteOptions(decision).find((o) => o.value === vote)?.label ?? simNumber(vote);
  }
  return simNumber(vote);
}

/** The share of reputation behind Yes on a binary decision. */
export function simYesShare(decision: SimDecision, outcome: SimOutcome): string {
  if (decision.kind !== 'binary' || outcome.weightedMean === null || !outcome.hadVotes) {
    return '';
  }
  return `${(outcome.weightedMean * 100).toFixed(1)}%`;
}

/** Why a binary decision came out at 0.5, when one did. */
export function simUnresolvedNote(scenario: SimScenario, result: SimResult | null): string | null {
  if (result === null || result.decisions.length !== scenario.decisions.length) {
    return null;
  }
  const unresolved = result.decisions.some((o, j) => scenario.decisions[j].kind === 'binary' && o.hadVotes && o.outcome === 0.5);
  if (!unresolved) {
    return null;
  }
  const low = Math.round(50 - result.catchTolerance * 50);
  return `A Yes/No decision resolves to 0.5 while ${low}% to ${100 - low}% of reputation votes Yes. When the voters split both ways inside that range, the decision moves no reputation.`;
}

/** What a decision resolved to, in one word. */
export function simOutcomeLabel(decision: SimDecision, outcome: SimOutcome): string {
  if (!outcome.hadVotes) {
    return 'No votes';
  }
  if (decision.kind !== 'category') {
    return simNumber(outcome.outcome);
  }
  const winner = outcome.categoricalWinner;
  if (winner === null) {
    return 'Tied';
  }
  return winner < decision.options.length ? decision.options[winner] : 'Inconcl.';
}

/** The number of a text field, or null when the text is no number. */
export function simParse(text: string): number | null {
  const trimmed = text.trim();
  if (trimmed === '') {
    return null;
  }
  const value = Number(trimmed);
  return Number.isFinite(value) ? value : null;
}

/** The whole number of a text field, or null. */
export function simParseInt(text: string): number | null {
  return /^\s*[+-]?\d+\s*$/.test(text) ? Number.parseInt(text, 10) : null;
}

/** The form of a decision. */
export type SimDecisionDraft = { kind: SimDecisionKind; question: string; min: string; max: string; increment: string; options: string[] };

/** The form of a new decision, or of an edit of old. */
export function simDraftOf(old: SimDecision | null): SimDecisionDraft {
  const options = old?.kind === 'category' ? old.options : [];
  return {
    kind: old?.kind ?? 'binary',
    question: old?.question ?? '',
    min: simNumber(old?.kind === 'scaled' ? old.min : 0),
    max: simNumber(old?.kind === 'scaled' ? old.max : 100),
    increment: simNumber(old?.kind === 'scaled' ? old.increment : 1),
    options: [...options, ...Array.from({ length: Math.max(0, 2 - options.length) }, () => '')],
  };
}

/** The decision of a form, or why the form holds none. */
export function readSimDraft(draft: SimDecisionDraft): { decision: SimDecision } | { error: string } {
  const question = draft.question.trim() === '' ? 'Decision' : draft.question.trim();
  switch (draft.kind) {
    case 'binary':
      return { decision: simBinary(question) };
    case 'scaled': {
      const low = simParse(draft.min);
      const high = simParse(draft.max);
      const step = simParse(draft.increment);
      if (low === null || high === null || step === null || low >= high || step <= 0) {
        return { error: 'The range needs a minimum below its maximum and a step above 0' };
      }
      return { decision: simScaled(question, low, high, step) };
    }
    case 'category': {
      const labels = draft.options.map((o) => o.trim()).filter((o) => o !== '');
      if (labels.length < 2) {
        return { error: 'A categorical decision needs at least 2 options' };
      }
      return { decision: simCategory(question, labels) };
    }
  }
}
