'use client';

import { type ReactNode, useEffect, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field, FieldPair, Fields, Select } from '@/components/modern/field';
import { Icon } from '@/components/modern/icon';
import { OptionFields } from '@/components/modern/option-fields';
import { MenuButton, type MenuItem, Panel, ToolPage } from '@/components/modern/page';
import { Button, Card, CardError, Empty, FormError, Link, Note, PillTabs, Row, SkeletonRows, ValueRow } from '@/components/modern/parts';
import { GreyText, noValue, plural } from '@/components/modern/trade';
import { copyText, cx, Menu } from '@/components/ui';
import { useElementSize } from '@/lib/element-size';
import { notifications } from '@/lib/notifications';
import {
  addVoter,
  lostTo,
  readScenarioText,
  readSimDraft,
  removeDecision,
  removeVoter,
  type SimDecision,
  type SimDecisionDraft,
  type SimDecisionKind,
  type SimOutcome,
  type SimPeriod,
  type SimScenario,
  scenarioText,
  simAnswers,
  simDraftOf,
  simFills,
  simNoVote,
  simNumber,
  simOutcomeLabel,
  simParse,
  simParseInt,
  simPercent,
  simPresets,
  simShownWeight,
  simUnresolvedNote,
  simVoteLabel,
  simVoteOptions,
  simVoter,
  simYesShare,
  unitsOf,
  votecoinTotal,
  withDecision,
  withShownWeight,
  withVote,
  withVoter,
} from '@/lib/truthcoin-sim';
import { hasVotes, lastVotes, type SimNode, type SimState, simulator, useSimulator } from '@/lib/truthcoin-sim-store';

const nameWidth = 132;
const maxCellWidth = 116;
const minCellWidth = 80;
const cellGap = 8;

type SimPanel = { kind: 'voter'; index: number } | { kind: 'decision'; index: number | null } | { kind: 'periods' };

/** Edits a made-up voting period, and shows what the node resolves it to. */
export function VoteSimulator({ onBack }: { onBack: () => void }) {
  const { state, node } = useSimulator();
  const [notice, setNotice] = useState<string | null>(null);
  const [panel, setPanel] = useState<SimPanel | null>(null);

  useEffect(() => {
    if (simulator.getState().result === null) {
      void simulator.run();
    }
  }, []);

  const paste = async () => {
    try {
      const read = readScenarioText(await navigator.clipboard.readText());
      if ('scenario' in read) {
        simulator.load(read.scenario);
        setNotice(null);
      } else {
        setNotice(read.problem);
      }
    } catch (err) {
      setNotice(`Could not read the clipboard: ${err instanceof Error ? err.message : String(err)}`);
    }
  };

  const copy = async () => {
    try {
      await copyText(scenarioText(state.scenario));
      notifications.add({ title: 'Scenario copied to clipboard', content: '', kind: 'success' });
    } catch (err) {
      setNotice(`Could not copy: ${err instanceof Error ? err.message : String(err)}`);
    }
  };

  const menu: MenuItem[] = [
    { label: 'Load Period', onSelect: () => setPanel({ kind: 'periods' }) },
    { label: 'Copy Scenario', onSelect: () => void copy() },
    { label: 'Paste Scenario', onSelect: () => void paste() },
    { label: 'Start Over', onSelect: () => simulator.startOver() },
  ];

  const addNewVoter = () => {
    const { scenario } = state;
    simulator.edit(addVoter(scenario, simVoter(`Voter ${scenario.voters.length + 1}`, 10)));
    setPanel({ kind: 'voter', index: scenario.voters.length });
  };

  const close = () => setPanel(null);
  let side: ReactNode;
  if (panel?.kind === 'voter') {
    side = <VoterPanel key={`voter-${panel.index}`} state={state} index={panel.index} onClose={close} />;
  } else if (panel?.kind === 'decision') {
    side = <DecisionPanel key={`decision-${panel.index}`} state={state} index={panel.index} onClose={close} />;
  } else if (panel?.kind === 'periods') {
    side = <PeriodPanel node={node} onLoaded={setNotice} onClose={close} />;
  }

  const period = Math.max(1, state.rounds.length);
  const resolved = state.result?.scores.length === state.scenario.voters.length;
  const note = simUnresolvedNote(state.scenario, state.result);
  return (
    <ToolPage title="Vote Simulator" onBack={onBack} actions={<MenuButton icon="menu" label="More Actions" items={menu} />} panel={side}>
      {state.unsupported ? (
        <Card>
          <Empty>This node cannot simulate votes. Update the Truthcoin node.</Empty>
        </Card>
      ) : (
        <>
          <Card title={`Period ${period}`} trailing={<FillLinks state={state} />}>
            <div className="flex flex-col">
              <GreyText>Click a cell to change a vote. Nothing is sent to the chain.</GreyText>
              <CardError error={notice} />
              <CardError error={state.error} />
              <Matrix
                state={state}
                onVoter={(index) => setPanel({ kind: 'voter', index })}
                onDecision={(index) => setPanel({ kind: 'decision', index })}
              />
              {note && <GreyText>{note}</GreyText>}
              <div className="h-2" />
              <Row icon="plus" title="Add Voter" onClick={addNewVoter} />
              <Row icon="plus" title="Add Decision" onClick={() => setPanel({ kind: 'decision', index: null })} />
              <Note>Submit keeps the new reputation for the next period.</Note>
              <div className="h-2" />
              <FieldPair>
                {state.history.length > 0 && <Button label={`Back to Period ${period - 1}`} secondary onClick={() => simulator.back()} />}
                <Button label={`Submit Period ${period}`} onClick={resolved && hasVotes(state) ? () => simulator.nextPeriod() : null} />
              </FieldPair>
            </div>
          </Card>
          {state.rounds.length > 1 && (
            <Card title="Reputation at the Start of Each Period">
              <SimRounds scenario={state.scenario} rounds={state.rounds} />
            </Card>
          )}
        </>
      )}
    </ToolPage>
  );
}

/** The links that fill the period with votes. */
function FillLinks({ state }: { state: SimState }) {
  const names = state.scenario.voters.map((v) => v.name);
  const last = lastVotes(state);
  return (
    <div className="flex items-center gap-4">
      <Menu
        items={simPresets.map((preset) => ({ label: preset.name, onSelect: () => simulator.load(preset.scenario(names)) }))}
        trigger={(toggle) => <Link label="Presets" onClick={toggle} />}
      />
      <Menu
        items={[
          ...(last ? [{ label: 'Same as Last Period', onSelect: () => simulator.fill(last) }] : []),
          ...simFills.map((fill) => ({
            label: fill.name,
            onSelect: () => simulator.fill(fill.rows(state.scenario.voters.length, Math.random)),
          })),
          { label: 'Clear Votes', onSelect: () => simulator.clearVotes() },
        ]}
        trigger={(toggle) => <Link label="Fill" onClick={toggle} />}
      />
    </div>
  );
}

/** A row for each voter, a column for each decision, and the outcome below. */
function Matrix({
  state,
  onVoter,
  onDecision,
}: {
  state: SimState;
  onVoter: (index: number) => void;
  onDecision: (index: number) => void;
}) {
  const [ref, size] = useElementSize<HTMLDivElement>();
  const { scenario, result } = state;
  const columns = scenario.decisions.length + 1;
  const cellWidth = Math.min(Math.max((size.width - nameWidth - columns * cellGap) / columns, minCellWidth), maxCellWidth);
  const units = unitsOf(scenario);
  const outcomes = result && result.decisions.length === scenario.decisions.length ? result.decisions : null;
  const scores = result && result.scores.length === scenario.voters.length ? result.scores : null;
  const means = outcomes?.some((o) => o.weightedMean !== null) === true;

  const row = (key: string, name: ReactNode, cells: ReactNode[], end?: ReactNode) => (
    <div key={key} className="flex items-center py-1" style={{ gap: cellGap }}>
      <div className="shrink-0" style={{ width: nameWidth }}>
        {name}
      </div>
      {cells.map((cell, j) => (
        // biome-ignore lint/suspicious/noArrayIndexKey: a column has no id; its place is its identity.
        <div key={j} className="shrink-0" style={{ width: cellWidth }}>
          {cell}
        </div>
      ))}
      <div className="shrink-0" style={{ width: cellWidth }}>
        {end}
      </div>
    </div>
  );
  const value = (text: string, bold = false) => (
    <div className={cx('truncate text-center text-[14px] leading-[1.25]', bold ? 'font-medium' : 'text-ink-2')}>{text}</div>
  );

  return (
    <div ref={ref} className="overflow-x-auto">
      <div className="flex w-max flex-col">
        {row(
          'head',
          <span className="text-[14px] leading-[1.25] text-ink-2">Voter</span>,
          scenario.decisions.map((decision, j) => (
            // biome-ignore lint/suspicious/noArrayIndexKey: two decisions may hold the same question.
            <TapCell key={j} label={decision.question} onClick={() => onDecision(j)}>
              <span className="line-clamp-2 text-center text-[14px] leading-[1.25] font-medium">{decision.question}</span>
            </TapCell>
          )),
          <div className="truncate text-right text-[14px] leading-[1.25] text-ink-2">Reputation</div>,
        )}
        {scenario.voters.map((voter, i) =>
          row(
            `voter-${i}`,
            <TapCell label={voter.name} onClick={() => onVoter(i)}>
              <span className="flex w-full items-center">
                <span className="min-w-0 flex-1 truncate text-left text-[16px] leading-[1.25]">{voter.name}</span>
                <Icon name="chevronRight" size={12} className="shrink-0 text-ink-2" />
              </span>
            </TapCell>,
            scenario.decisions.map((decision, j) => (
              <VoteCell
                // biome-ignore lint/suspicious/noArrayIndexKey: two decisions may hold the same question.
                key={j}
                label={`Vote of ${voter.name} on ${decision.question}`}
                decision={decision}
                value={scenario.votes[i][j]}
                outcome={outcomes?.[j] ?? null}
                onChange={(next) => simulator.edit(withVote(scenario, i, j, next))}
                onType={() => onVoter(i)}
              />
            )),
            <Reputation score={scores?.[i] ?? [units[i], units[i]]} />,
          ),
        )}
        {row(
          'outcome',
          <span className="text-[16px] leading-[1.25] font-medium">Outcome</span>,
          scenario.decisions.map((decision, j) => value(outcomes ? simOutcomeLabel(decision, outcomes[j]) : noValue, true)),
          result && (
            <div
              title="Share of reputation that voted the outcome, averaged over the decisions."
              className="truncate text-right text-[13px] leading-[1.25] text-ink-2"
            >
              {`Certainty ${(result.certainty * 100).toFixed(1)}%`}
            </div>
          ),
        )}
        {means &&
          outcomes &&
          row(
            'means',
            <span className="text-[14px] leading-[1.25] text-ink-2">Yes Share</span>,
            scenario.decisions.map((decision, j) => value(simYesShare(decision, outcomes[j]))),
          )}
      </div>
    </div>
  );
}

/** The reputation after the period, over how far it moved. */
function Reputation({ score }: { score: [number, number] }) {
  const [before, after] = score;
  const change = after - before;
  return (
    <div className="flex flex-col items-end">
      <span className="text-[14px] leading-[1.25]">{simPercent(after)}</span>
      <span
        className={cx('text-[13px] leading-[1.25]', change > 0 ? 'text-positive' : change < 0 ? 'text-negative' : 'text-ink-2')}
      >{`${change > 0 ? '+' : ''}${simPercent(change)}`}</span>
    </div>
  );
}

function TapCell({ label, onClick, children }: { label: string; onClick: () => void; children: ReactNode }) {
  return (
    <button
      type="button"
      title={label}
      aria-label={label}
      onClick={onClick}
      className="flex h-10 w-full items-center justify-center rounded-[10px] select-none hover:bg-ink/[0.03]"
    >
      {children}
    </button>
  );
}

/** The vote of one voter on one decision. A vote against the outcome is red. */
function VoteCell({
  label,
  decision,
  value,
  outcome,
  onChange,
  onType,
}: {
  label: string;
  decision: SimDecision;
  value: number | null;
  outcome: SimOutcome | null;
  onChange: (value: number | null) => void;
  /** Opens the field that a number needs. */
  onType: () => void;
}) {
  const lost = value !== null && outcome !== null && lostTo(decision, value, outcome);
  const cell = (onClick: () => void) => (
    <button
      type="button"
      aria-label={label}
      onClick={onClick}
      className={cx(
        'flex h-10 w-full items-center justify-center rounded-[10px] bg-canvas px-2 text-[14px] leading-[1.25] select-none hover:brightness-95 dark:hover:brightness-125',
        value !== null && 'font-medium',
        lost ? 'text-negative' : value === null ? 'text-ink-2' : 'text-ink',
      )}
    >
      <span className="truncate">{simVoteLabel(decision, value)}</span>
    </button>
  );
  if (decision.kind === 'binary') {
    return cell(() => onChange(simAnswers[(simAnswers.indexOf(value) + 1) % simAnswers.length]));
  }
  if (decision.kind === 'scaled') {
    return cell(onType);
  }
  return (
    <Menu
      align="left"
      items={simVoteOptions(decision).map((o) => ({ label: o.label, onSelect: () => onChange(o.value === simNoVote ? null : o.value) }))}
      trigger={(toggle) => cell(toggle)}
    />
  );
}

const sameNumber = (a: string, b: string) => simParse(a) === simParse(b);

/** A field that follows the text it gets. */
function SimField({
  label,
  text,
  number = false,
  onChange,
}: {
  label: string;
  text: string;
  number?: boolean;
  onChange: (text: string) => void;
}) {
  const [value, setValue] = useState(text);
  const [given, setGiven] = useState(text);
  if (text !== given) {
    setGiven(text);
    if (number ? !sameNumber(text, value) : text !== value) {
      setValue(text);
    }
  }
  return (
    <Field
      label={label}
      value={value}
      inputMode={number ? 'decimal' : undefined}
      onChange={(next) => {
        setValue(next);
        onChange(next);
      }}
    />
  );
}

/** The name, the reputation, the reveal block and the votes of one voter. */
function VoterPanel({ state, index, onClose }: { state: SimState; index: number; onClose: () => void }) {
  const { scenario } = state;
  if (index >= scenario.voters.length) {
    return (
      <Panel title="Voter" onClose={onClose}>
        <Empty>This voter is no longer in the period.</Empty>
      </Panel>
    );
  }
  const voter = scenario.voters[index];
  const current = () => simulator.getState().scenario;
  const scores = state.result?.firstScores;
  return (
    <Panel
      title={voter.name}
      onClose={onClose}
      footer={
        <div className="flex flex-col">
          <div className="@min-[820px]:hidden">
            <FormError error={state.error} />
          </div>
          {scenario.voters.length > 1 && (
            <Button
              label="Remove Voter"
              secondary
              onClick={() => {
                simulator.edit(removeVoter(current(), index));
                onClose();
              }}
            />
          )}
        </div>
      }
    >
      <Fields>
        <SimField
          label="Name"
          text={voter.name}
          onChange={(name) => simulator.edit(withVoter(current(), index, { ...current().voters[index], name }))}
        />
        <FieldPair>
          <SimField
            label="Reputation %"
            text={simNumber(Number.parseFloat(simShownWeight(scenario, voter).toFixed(2)))}
            number
            onChange={(text) => {
              const weight = simParse(text);
              if (weight !== null && weight > 0) {
                simulator.edit(withShownWeight(current(), index, weight));
              }
            }}
          />
          <SimField
            label="Reveal Block"
            text={`${voter.revealHeight}`}
            number
            onChange={(text) => {
              const height = simParseInt(text);
              if (height !== null && height >= 0) {
                simulator.edit(withVoter(current(), index, { ...current().voters[index], revealHeight: height }));
              }
            }}
          />
        </FieldPair>
        {scenario.decisions.map((decision, j) => {
          const vote = scenario.votes[index][j];
          return decision.kind === 'scaled' ? (
            <SimField
              key={`${j}-${decision.question}`}
              label={`${decision.question} (${simNumber(decision.min)} to ${simNumber(decision.max)})`}
              text={vote === null ? '' : simNumber(vote)}
              number
              onChange={(text) => simulator.edit(withVote(current(), index, j, simParse(text)))}
            />
          ) : (
            <Select
              key={`${j}-${decision.question}`}
              label={decision.question}
              options={simVoteOptions(decision)}
              selected={vote ?? simNoVote}
              onChange={(next) => simulator.edit(withVote(current(), index, j, next === simNoVote ? null : next))}
            />
          );
        })}
      </Fields>
      {scores && scores.length === scenario.voters.length && (
        <>
          <div className="h-2" />
          <ValueRow label="Score" value={scores[index].toFixed(3)} />
          <GreyText>Where the voter sits on the main axis of disagreement. Voters far apart voted against each other.</GreyText>
        </>
      )}
    </Panel>
  );
}

const kindTabs: { id: SimDecisionKind; label: string }[] = [
  { id: 'binary', label: 'Binary' },
  { id: 'scaled', label: 'Scaled' },
  { id: 'category', label: 'Categorical' },
];

/** Adds a decision, or edits the one at index. */
function DecisionPanel({ state, index, onClose }: { state: SimState; index: number | null; onClose: () => void }) {
  const { scenario } = state;
  const [draft, setDraft] = useState<SimDecisionDraft>(() => simDraftOf(index === null ? null : (scenario.decisions[index] ?? null)));
  const [error, setError] = useState<string | null>(null);
  if (index !== null && index >= scenario.decisions.length) {
    return (
      <Panel title="Edit the Decision" onClose={onClose}>
        <Empty>This decision is no longer in the period.</Empty>
      </Panel>
    );
  }
  const change = (next: Partial<SimDecisionDraft>) => setDraft({ ...draft, ...next });
  const save = () => {
    const read = readSimDraft(draft);
    if ('error' in read) {
      setError(read.error);
      return;
    }
    setError(null);
    simulator.edit(withDecision(simulator.getState().scenario, read.decision, index));
    onClose();
  };
  const range: [string, 'min' | 'max' | 'increment'][] = [
    ['Minimum', 'min'],
    ['Maximum', 'max'],
    ['Step', 'increment'],
  ];
  const stack = (kind: SimDecisionKind, children: ReactNode) => (
    <div className={cx('col-start-1 row-start-1', draft.kind !== kind && 'invisible')} inert={draft.kind !== kind}>
      {children}
    </div>
  );
  return (
    <Panel
      title={index === null ? 'Add a Decision' : 'Edit the Decision'}
      onClose={onClose}
      footer={
        <div className="flex flex-col gap-2">
          <FormError error={error} />
          {index !== null && <Note>The votes on this decision are cleared.</Note>}
          <Button label="Save" onClick={save} />
          {index !== null && scenario.decisions.length > 1 && (
            <Button
              label="Remove Decision"
              secondary
              onClick={() => {
                simulator.edit(removeDecision(simulator.getState().scenario, index));
                onClose();
              }}
            />
          )}
        </div>
      }
    >
      <Field label="Question" value={draft.question} placeholder="What is decided" onChange={(question) => change({ question })} />
      <div className="h-3" />
      <PillTabs tabs={kindTabs} selected={draft.kind} onChange={(kind) => change({ kind })} />
      <div className="h-3" />
      <div className="grid">
        {stack('binary', null)}
        {stack(
          'scaled',
          <Fields>
            {range.map(([label, key]) => (
              <Field key={key} label={label} value={draft[key]} onChange={(text) => change({ [key]: text })} />
            ))}
          </Fields>,
        )}
        {stack(
          'category',
          <OptionFields
            labels={draft.options}
            onChange={(i, label) => change({ options: draft.options.map((old, k) => (k === i ? label : old)) })}
            onAdd={() => change({ options: [...draft.options, ''] })}
            onRemove={(i) => change({ options: draft.options.filter((_, k) => k !== i) })}
          />,
        )}
      </div>
    </Panel>
  );
}

/** Asks which voting period of the chain to load. */
function PeriodPanel({ node, onLoaded, onClose }: { node: SimNode; onLoaded: (problem: string | null) => void; onClose: () => void }) {
  const [periods, setPeriods] = useState<SimPeriod[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    let live = true;
    simulator.periods(node).then(
      (found) => live && setPeriods(found),
      (err: unknown) => live && setError(errorText(err)),
    );
    return () => {
      live = false;
    };
  }, [node]);
  const load = async (period: SimPeriod) => {
    onLoaded(await simulator.loadPeriod(node, period.id));
    onClose();
  };
  return (
    <Panel title="Load a Period" onClose={onClose}>
      <GreyText>Fills the scenario with the voters, decisions and revealed votes of a voting period.</GreyText>
      {error ? (
        <CardError error={error} />
      ) : periods === null ? (
        <SkeletonRows label="Reading the periods…" />
      ) : periods.length === 0 ? (
        <Empty>No period has decisions yet.</Empty>
      ) : (
        periods.map((period) => (
          <Row
            key={period.id}
            icon="calendar"
            title={`Period ${period.id}`}
            subtitle={`${period.status} · ${plural(period.decisions, 'decision')}`}
            onClick={() => void load(period)}
          />
        ))
      )}
    </Panel>
  );
}

const palette = ['#f7931e', '#2ab517', '#0d7fff', '#9f6ef0', '#ff0000'];

/** Reputation of each voter at the start of each round. */
function SimRounds({ scenario, rounds }: { scenario: SimScenario; rounds: number[][] }) {
  const [ref, size] = useElementSize<HTMLDivElement>();
  const colorOf = (i: number) => palette[i % palette.length];
  const left = 44;
  const width = Math.max(0, size.width - left - 12);
  const height = 160 - 20 - 8;
  const top = Math.max(1, ...rounds.flat());
  const count = scenario.voters.length;
  const xOf = (r: number) => (width * r) / (rounds.length - 1);
  const last = rounds[rounds.length - 1];
  return (
    <div className="flex flex-col gap-2">
      <div ref={ref} className="h-40 w-full">
        {size.width > 0 && (
          <svg role="img" aria-label="Reputation chart" width={size.width} height={160} className="overflow-visible">
            <g transform={`translate(${left} 8)`} className="text-[12px]">
              {[0, 0.5, 1].map((share) => {
                const y = height * (1 - share);
                return (
                  <g key={share}>
                    <line x1={0} y1={y} x2={width} y2={y} stroke="var(--color-sunken)" />
                    <text x={-8} y={y} textAnchor="end" dominantBaseline="middle" fill="var(--color-ink-2)">
                      {`${Math.round(((top * share) / votecoinTotal) * 100)}%`}
                    </text>
                  </g>
                );
              })}
              {rounds.map((_, r) => (
                // biome-ignore lint/suspicious/noArrayIndexKey: a round has no id; its place is its identity.
                <text key={r} x={xOf(r)} y={height + 6} textAnchor="middle" dominantBaseline="hanging" fill="var(--color-ink-2)">
                  {r + 1}
                </text>
              ))}
              {scenario.voters.map((voter, i) => {
                const points = rounds.flatMap((round, r) =>
                  i < round.length ? [[xOf(r), height * (1 - round[i] / top) + (i - (count - 1) / 2) * 4]] : [],
                );
                return (
                  <g key={`${i}-${voter.name}`} fill={colorOf(i)}>
                    <path
                      d={points.map(([x, y], k) => `${k === 0 ? 'M' : 'L'}${x} ${y}`).join(' ')}
                      fill="none"
                      stroke={colorOf(i)}
                      strokeWidth={2}
                    />
                    {points.map(([x, y], k) => (
                      // biome-ignore lint/suspicious/noArrayIndexKey: a point has no id; its place is its identity.
                      <circle key={k} cx={x} cy={y} r={3} />
                    ))}
                  </g>
                );
              })}
            </g>
          </svg>
        )}
      </div>
      <div className="flex flex-wrap gap-x-4">
        {scenario.voters.map((voter, i) => (
          <span key={`${i}-${voter.name}`} style={{ color: colorOf(i) }} className="text-[12px] leading-[1.25]">
            {i < last.length ? `${voter.name} ${simPercent(last[i])}` : voter.name}
          </span>
        ))}
      </div>
    </div>
  );
}
