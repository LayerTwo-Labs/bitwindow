'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { useCallback, useEffect, useState } from 'react';
import { DataTable } from '@/components/data-table';
import { WarningAlert } from '@/components/explorer-parts';
import { errorText } from '@/components/l1-overview';
import { Checkbox, Select } from '@/components/settings-ui';
import { ConfirmDialog, ListMessage, PageHead, Segments, SentNote, StatusPill } from '@/components/truthcoin-parts';
import { Button, Card, copyText, DetailGroup, DetailLine, FieldLabel, InlineError, MaxButton, StatusCell, TextInput } from '@/components/ui';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { shortAddress } from '@/lib/format';
import { useNow } from '@/lib/network-queries';
import { useClient } from '@/lib/rpc';
import {
  addressPubkeyHashHex,
  ballotKey,
  closesInText,
  type Decision,
  formatCount,
  type PeriodSummary,
  parseCount,
  readSealedBallots,
  reputationText,
  revealWindowText,
  type Slot,
  slotLabel,
  slotStateNames,
  type VotecoinHolder,
  voteLabel,
  writeSealedBallots,
} from '@/lib/truthcoin';
import {
  truthcoinKey,
  useAutoReveal,
  usePeriod,
  useRevealed,
  useSlotStatus,
  useSlots,
  useTruthcoin,
  useTruthcoinTip,
  useVotecoinHolders,
  useVoter,
  useVoterAddress,
  useVotesOf,
  useWalletAddresses,
} from '@/lib/truthcoin-queries';

type VotingTab = 'vote' | 'votes' | 'decisions';

/** A category with more options than this answers from a select. */
const maxOptionSegments = 3;

/** The answers of one period. A null answer is Inconclusive. */
type Answers = { periodId: number | null; values: Map<string, number | null> };

function useSealedBallots() {
  const [sealed, setSealed] = useState<Set<string>>(() => new Set());
  useEffect(() => setSealed(readSealedBallots()), []);
  const update = useCallback(
    (change: (next: Set<string>) => void) =>
      setSealed((current) => {
        const next = new Set(current);
        change(next);
        writeSealedBallots(next);
        return next;
      }),
    [],
  );
  return { sealed, update };
}

/** The voting dashboard: the period, the decisions to answer, the ballot, the reveal and the Votecoin send. */
export function Voting() {
  const queryClient = useQueryClient();
  const client = useTruthcoin();
  const holders = useVotecoinHolders();
  const defaultVoter = useVoterAddress(holders.data?.[0]?.address, holders.isSuccess || holders.isError);
  const [picked, setPicked] = useState<string | null>(null);
  const voterAddress = picked !== null && holders.data?.some((h) => h.address === picked) ? picked : defaultVoter.data;
  const voter = useVoter(voterAddress);
  const slot = useSlotStatus();
  const current = slot.data?.currentPeriod;
  const period = usePeriod(current);
  const last = usePeriod(current !== undefined && current > 0 ? current - 1 : undefined);
  const next = usePeriod(current !== undefined ? current + 1 : undefined);
  const slots = useSlots();
  const addresses = useWalletAddresses();
  const votes = useVotesOf(voterAddress);
  const autoReveal = useAutoReveal();
  const tip = useTruthcoinTip();
  const now = useNow(60_000);
  const { sealed, update: updateSealed } = useSealedBallots();
  const [revealedHere, setRevealedHere] = useState<Set<string>>(() => new Set());
  const [answers, setAnswers] = useState<Answers>({ periodId: null, values: new Map() });
  const [tab, setTab] = useState<VotingTab>('vote');
  const refresh = () => void queryClient.invalidateQueries({ queryKey: truthcoinKey() });

  const p = period.data ?? null;
  const lastPeriod = last.data ?? null;
  const revealPeriod = lastPeriod && lastPeriod.status.toLowerCase() === 'closed' && lastPeriod.decisions.length > 0 ? lastPeriod : null;
  const revealBallot = revealPeriod && voterAddress ? ballotKey(revealPeriod.periodId, voterAddress) : null;
  const revealedOnChain = useRevealed(voterAddress, revealPeriod?.periodId, revealBallot !== null && sealed.has(revealBallot));

  useEffect(() => {
    if (current === undefined) {
      return;
    }
    const stale = [...sealed].filter((b) => Number(b.split(':')[0]) < current - 1);
    const shown = revealBallot !== null && revealedOnChain.data === true && sealed.has(revealBallot);
    if (stale.length > 0 || shown) {
      updateSealed((set) => {
        for (const b of stale) {
          set.delete(b);
        }
        if (shown && revealBallot) {
          set.delete(revealBallot);
        }
      });
      if (shown && revealBallot) {
        setRevealedHere((set) => new Set(set).add(revealBallot));
      }
    }
  }, [current, sealed, revealBallot, revealedOnChain.data, updateSealed]);

  if (slot.isPending || (period.isPending && slot.data !== undefined)) {
    return <ListMessage message="Voting data loads" />;
  }
  const v = voter.data ?? null;
  const testing = slot.data?.isTestingMode === true;
  const closes = p ? closesInText(p, testing, tip, now) : null;
  const error = slot.error ?? period.error ?? voter.error ?? defaultVoter.error;
  const values = answers.periodId === p?.periodId ? answers.values : new Map<string, number | null>();
  const setValues = (change: (map: Map<string, number | null>) => void) => {
    const map = new Map(values);
    change(map);
    setAnswers({ periodId: p?.periodId ?? null, values: map });
  };
  const decisions = p?.decisions ?? [];
  const hashes = new Set((addresses.data ?? []).map(addressPubkeyHashHex).filter((h): h is string => h !== null));
  const yourDecisions = (slots.data ?? []).filter((s) => s.decision !== null && hashes.has(s.makerHash));
  const tabError =
    tab === 'votes' && votes.error
      ? `Failed to load your votes: ${errorText(votes.error)}`
      : tab === 'decisions' && slots.error
        ? `Failed to load slots: ${errorText(slots.error)}`
        : null;

  const content =
    tab === 'vote' ? (
      <DecisionsCard period={p} next={next.data ?? null} closes={closes} values={values} setValues={setValues} />
    ) : tab === 'votes' ? (
      <YourVotesCard votes={votes.data} />
    ) : (
      <YourDecisionsCard slots={yourDecisions} />
    );

  return (
    <>
      <PageHead
        title="Oracle voting"
        subtitle="Votecoin holders answer the decisions of each period. Answers that match the consensus earn Votecoin."
        extra={
          p && (
            <div className="flex flex-wrap items-center gap-2 pt-1">
              <StatusPill label={`Period ${p.periodId} · ${p.status}`} tone={p.status.toLowerCase() === 'active' ? 'success' : 'neutral'} />
              {closes && <span className="text-[12px] text-ink-2">{testing ? `${closes} · test node` : closes}</span>}
            </div>
          )
        }
        stats={[
          {
            label: 'Your Votecoin',
            value: v ? formatCount(v.votecoin) : '0',
            caption: v && v.votecoin > 0 ? 'registered voter' : 'not a registered voter',
          },
          { label: 'Reputation', value: v ? reputationText(v.votecoin) : '0%', caption: 'your share of all vote weight' },
          {
            label: 'Answers counted',
            value: `${v?.totalVotes ?? 0}`,
            caption: `in ${v?.periodsActive ?? 0} period${v?.periodsActive === 1 ? '' : 's'}`,
          },
          {
            label: 'Period turnout',
            value: p ? `${(p.participationRate * 100).toFixed(1)}%` : '0%',
            caption: p ? `${p.activeVoters} of ${p.totalVoters} voters` : 'no period data',
          },
        ]}
        menu={[{ label: 'Refresh', onSelect: refresh }]}
      />
      <InlineError>{error ? errorText(error) : null}</InlineError>
      <InlineError>{tabError}</InlineError>
      <div className="flex min-h-0 flex-col gap-3 lg:flex-1 lg:flex-row">
        <div className="flex min-w-0 flex-col gap-3 lg:flex-1">
          <Segments
            label="Voting view"
            value={tab}
            onChange={setTab}
            items={[
              { value: 'vote', label: decisions.length > 0 ? `Vote · ${decisions.length}` : 'Vote' },
              { value: 'votes', label: 'Your votes' },
              { value: 'decisions', label: 'Your decisions' },
            ]}
          />
          {content}
        </div>
        <div className="flex w-full shrink-0 flex-col gap-3 lg:w-[360px] lg:overflow-auto">
          {revealPeriod && voterAddress && (
            <RevealCard
              period={revealPeriod}
              voter={voterAddress}
              sealedHere={revealBallot !== null && sealed.has(revealBallot)}
              revealed={revealBallot !== null && revealedHere.has(revealBallot)}
              autoReveal={autoReveal.data === true}
              revealWindow={revealWindowText(slot.data)}
              onRevealed={() => {
                if (revealBallot) {
                  updateSealed((set) => set.delete(revealBallot));
                  setRevealedHere((set) => new Set(set).add(revealBallot));
                }
              }}
              onNothingSealed={() => revealBallot && updateSealed((set) => set.delete(revealBallot))}
            />
          )}
          <BallotCard
            period={p}
            closes={closes}
            holders={holders.data ?? []}
            voterAddress={voterAddress ?? null}
            voterError={defaultVoter.error ? `Failed to read the voter address: ${errorText(defaultVoter.error)}` : null}
            votecoin={v?.votecoin ?? 0}
            values={values}
            sealed={p !== null && !!voterAddress && sealed.has(ballotKey(p.periodId, voterAddress))}
            autoReveal={autoReveal}
            onPick={setPicked}
            onFillInconclusive={() =>
              setValues((map) => {
                for (const d of decisions) {
                  if (!map.has(d.id)) {
                    map.set(d.id, null);
                  }
                }
              })
            }
            onSealed={() => {
              if (p && voterAddress) {
                updateSealed((set) => set.add(ballotKey(p.periodId, voterAddress)));
              }
              setAnswers({ periodId: p?.periodId ?? null, values: new Map() });
            }}
            submit={async (options) =>
              (
                await client.voteSubmit(
                  {
                    votesJson: JSON.stringify(decisions.filter((d) => values.has(d.id)).map((d) => ({ decision_id: d.id, vote_value: values.get(d.id) ?? null }))),
                    voter: (holders.data?.length ?? 0) > 1 ? (voterAddress ?? undefined) : undefined,
                  },
                  options,
                )
              ).txid
            }
          />
          {holders.error ? (
            <Card className="flex flex-col gap-2 p-4">
              <h2 className="text-[15px] font-semibold">Send Votecoin</h2>
              <InlineError>{`Failed to read the Votecoin addresses: ${errorText(holders.error)}`}</InlineError>
            </Card>
          ) : (
            <SendVotecoinCard holders={holders.data ?? []} />
          )}
        </div>
      </div>
    </>
  );
}

function kindText(decision: Decision): string {
  return decision.kind === 'scaled' ? 'number' : decision.kind === 'category' ? 'choice' : 'yes or no';
}

function DecisionsCard({
  period,
  next,
  closes,
  values,
  setValues,
}: {
  period: PeriodSummary | null;
  next: PeriodSummary | null;
  closes: string | null;
  values: Map<string, number | null>;
  setValues: (change: (map: Map<string, number | null>) => void) => void;
}) {
  const decisions = period?.decisions ?? [];
  const upcoming = decisions.length === 0 ? (next?.decisions ?? []) : [];
  const opens = closes?.replace('closes', 'opens') ?? 'opens when this period ends';
  const subtitle =
    decisions.length > 0
      ? 'Answer what really happened. Pick Inconclusive when a question has no clear answer.'
      : upcoming.length === 0
        ? 'Nothing to answer in this period.'
        : `Nothing to answer in this period. Voting on the ${upcoming.length} decision${upcoming.length === 1 ? '' : 's'} of period ${next?.periodId} ${opens}.`;
  return (
    <Card className="flex min-h-0 flex-col gap-3 p-4 lg:flex-1 lg:overflow-auto">
      <div className="flex flex-wrap items-start gap-2">
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <h2 className="text-[15px] font-semibold">{period ? `Decisions in period ${period.periodId}` : 'Decisions'}</h2>
          <p className="text-[12px] text-ink-2">{subtitle}</p>
        </div>
        {decisions.length > 0 && <span className="text-[13px] text-ink-2">{`${values.size} of ${decisions.length} answered`}</span>}
      </div>
      {decisions.length === 0 ? (
        upcoming.length > 0 && (
          <DetailGroup>
            {upcoming.map((d) => (
              <DetailLine key={d.id} label={d.question} value={kindText(d)} />
            ))}
          </DetailGroup>
        )
      ) : (
        <div className="flex flex-col divide-y divide-line">
          {decisions.map((d) => (
            <DecisionRow
              key={d.id}
              decision={d}
              answered={values.has(d.id)}
              value={values.get(d.id) ?? null}
              onAnswer={(answer) => setValues((map) => map.set(d.id, answer))}
              onClear={() => setValues((map) => map.delete(d.id))}
            />
          ))}
        </div>
      )}
    </Card>
  );
}

/** The value that stands for Inconclusive in the answer segments. */
const inconclusive = -1;

/** A question with its answer control. A second tap on the picked answer takes it away. */
function DecisionRow({
  decision,
  answered,
  value,
  onAnswer,
  onClear,
}: {
  decision: Decision;
  answered: boolean;
  value: number | null;
  onAnswer: (answer: number | null) => void;
  onClear: () => void;
}) {
  const inconclusiveNow = answered && value === null;
  const pick = (answer: number | null) => (answered && answer === value ? onClear() : onAnswer(answer));
  const segmentValue = answered ? (value ?? inconclusive) : null;
  let control: React.ReactNode;
  if (decision.kind === 'scaled') {
    control = (
      <div className="flex items-center gap-2">
        <ScaledInput value={value} inconclusive={inconclusiveNow} onChange={(n) => (n === null ? onClear() : onAnswer(n))} />
        <Segments label="Inconclusive" value={inconclusiveNow ? 1 : null} onChange={() => pick(null)} items={[{ value: 1, label: 'Inconclusive' }]} />
      </div>
    );
  } else if (decision.kind === 'category' && decision.options.length > maxOptionSegments) {
    control = (
      <div className="w-full sm:w-[240px]">
        <select
          aria-label={`Answer to ${decision.question}`}
          value={segmentValue === null ? '' : `${segmentValue}`}
          onChange={(e) => {
            const answer = Number(e.target.value);
            onAnswer(answer === inconclusive ? null : answer);
          }}
          className="h-9 w-full rounded-control border border-line bg-surface px-2 text-[16px] text-ink sm:text-[13px]"
        >
          <option value="" disabled>
            Pick an answer
          </option>
          {decision.options.map((label, i) => (
            <option key={label} value={i}>
              {label}
            </option>
          ))}
          <option value={inconclusive}>Inconclusive</option>
        </select>
      </div>
    );
  } else {
    const items =
      decision.kind === 'category'
        ? decision.options.map((label, i) => ({ value: i, label }))
        : [
            { value: 1, label: 'Yes' },
            { value: 0, label: 'No' },
          ];
    control = (
      <Segments
        label={`Answer to ${decision.question}`}
        value={segmentValue}
        onChange={(answer: number) => pick(answer === inconclusive ? null : answer)}
        items={[...items, { value: inconclusive, label: 'Inconclusive' }]}
      />
    );
  }
  return (
    <div className="flex flex-col gap-2 py-2.5 sm:flex-row sm:items-center sm:gap-4">
      <span className="min-w-0 flex-1 text-[14px]">{decision.question}</span>
      {control}
    </div>
  );
}

function ScaledInput({ value, inconclusive, onChange }: { value: number | null; inconclusive: boolean; onChange: (value: number | null) => void }) {
  const [text, setText] = useState(value === null ? '' : value.toFixed(2));
  useEffect(() => {
    setText((current) => (value === (current.trim() === '' ? null : Number(current)) ? current : value === null ? '' : value.toFixed(2)));
  }, [value]);
  return (
    <TextInput
      aria-label="Number"
      inputMode="decimal"
      placeholder={inconclusive ? 'Inconclusive' : 'Number'}
      value={text}
      className="w-[140px]"
      onChange={(e) => {
        setText(e.target.value);
        const n = e.target.value.trim() === '' ? Number.NaN : Number(e.target.value);
        onChange(Number.isFinite(n) ? n : null);
      }}
    />
  );
}

function revealProblem(err: unknown, periodId: number): { revealed: boolean; nothingSealed: boolean; message: string | null } {
  const message = errorText(err);
  const lower = message.toLowerCase();
  if (lower.includes('already revealed')) {
    return { revealed: true, nothingSealed: false, message: null };
  }
  if (lower.includes('in mempool')) {
    return { revealed: false, nothingSealed: false, message: null };
  }
  if (lower.includes('sealed ballot')) {
    return { revealed: false, nothingSealed: true, message: `This wallet sealed no ballot in period ${periodId}.` };
  }
  return { revealed: false, nothingSealed: false, message: `The reveal failed: ${message}` };
}

/** Shown while the last period waits for its ballots to be opened. */
function RevealCard({
  period,
  voter,
  sealedHere,
  revealed,
  autoReveal,
  revealWindow,
  onRevealed,
  onNothingSealed,
}: {
  period: PeriodSummary;
  voter: string;
  sealedHere: boolean;
  revealed: boolean;
  autoReveal: boolean;
  revealWindow: string;
  onRevealed: () => void;
  onNothingSealed: () => void;
}) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const [confirming, setConfirming] = useState(false);
  const subtitle = revealed
    ? `Your answers for period ${period.periodId} now count.`
    : sealedHere && autoReveal
      ? `Period ${period.periodId} has closed. Your ballot is revealed for you shortly, or reveal it now.`
      : sealedHere
        ? `Period ${period.periodId} has closed. A sealed ballot counts only after you reveal it.`
        : `Period ${period.periodId} has closed. If this address sealed a ballot on another device, reveal it now.`;
  return (
    <Card className="flex flex-col gap-3 p-4">
      <div className="flex flex-col gap-0.5">
        <h2 className="text-[15px] font-semibold">{revealed ? 'Ballot revealed' : 'Reveal your ballot'}</h2>
        <p className="text-[12px] text-ink-2">{subtitle}</p>
      </div>
      {!revealed && (
        <Button className="w-full" onClick={() => setConfirming(true)}>
          Reveal ballot
        </Button>
      )}
      {!revealed && <p className="text-[12px] text-ink-2">{`${revealWindow} An unrevealed ballot is lost.`}</p>}
      {confirming && (
        <ConfirmDialog
          title="Reveal ballot"
          action="Reveal"
          rows={[
            ['Period', `${period.periodId}`],
            ['Voter', shortAddress(voter, 8, 4)],
          ]}
          onClose={() => setConfirming(false)}
          run={async (options) => {
            try {
              await client.voteReveal({ votingPeriod: period.periodId, voter }, options);
              onRevealed();
            } catch (err) {
              if (ConnectError.from(err).code === Code.PermissionDenied) {
                throw err;
              }
              const problem = revealProblem(err, period.periodId);
              if (problem.revealed) {
                onRevealed();
              }
              if (problem.nothingSealed) {
                onNothingSealed();
              }
              if (problem.message) {
                throw new Error(problem.message);
              }
            }
            await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
          }}
        />
      )}
    </Card>
  );
}

/** The side card that seals the ballot: who votes, how far the answers are, and the buttons. */
function BallotCard({
  period,
  closes,
  holders,
  voterAddress,
  voterError,
  votecoin,
  values,
  sealed,
  autoReveal,
  onPick,
  onFillInconclusive,
  onSealed,
  submit,
}: {
  period: PeriodSummary | null;
  closes: string | null;
  holders: VotecoinHolder[];
  voterAddress: string | null;
  voterError: string | null;
  votecoin: number;
  values: Map<string, number | null>;
  sealed: boolean;
  autoReveal: ReturnType<typeof useAutoReveal>;
  onPick: (address: string) => void;
  onFillInconclusive: () => void;
  onSealed: () => void;
  submit: (options: { headers?: Record<string, string> }) => Promise<string>;
}) {
  const queryClient = useQueryClient();
  const orchestrator = useClient(OrchestratorService);
  const [confirming, setConfirming] = useState(false);
  const [switching, setSwitching] = useState<boolean | null>(null);
  const [txid, setTxid] = useState<string | null>(null);
  const decisions = period?.decisions ?? [];
  const total = decisions.length;
  const answered = decisions.filter((d) => values.has(d.id)).length;
  const left = total - answered;
  const canSubmit = !sealed && total > 0 && answered >= total;
  const on = autoReveal.data === true;
  return (
    <Card className="flex flex-col gap-3 p-4">
      <div className="flex items-center gap-2">
        <h2 className="flex-1 text-[15px] font-semibold">Your ballot</h2>
        {voterAddress && (
          <Button variant="secondary" className="h-7 px-2 text-[12px]" onClick={() => void copyText(voterAddress)}>
            Copy voter address
          </Button>
        )}
      </div>
      <InlineError>{voterError}</InlineError>
      {holders.length > 1 && voterAddress && (
        <div className="flex flex-col gap-1">
          <span className="text-[12px] text-ink-2">Vote as</span>
          <Select
            label="Vote as"
            value={voterAddress}
            options={holders.map((h) => ({ value: h.address, label: `${shortAddress(h.address, 8, 4)} · ${formatCount(h.votecoin)}` }))}
            onChange={onPick}
          />
        </div>
      )}
      {total > 0 && (
        <div className="h-1 rounded-small bg-sunken">
          <div className="h-1 rounded-small bg-positive" style={{ width: `${sealed ? 100 : Math.min((answered / total) * 100, 100)}%` }} />
        </div>
      )}
      <DetailGroup>
        {period && <DetailLine label={`Period ${period.periodId}`} value={closes ?? period.status.toLowerCase()} />}
        <DetailLine label="Answered" value={`${answered} of ${total}`} />
        <DetailLine label="Vote weight" value={`${formatCount(votecoin)} Votecoin`} />
        {holders.length <= 1 && <DetailLine label="Voter address" value={voterAddress ? shortAddress(voterAddress, 8, 4) : 'none yet'} />}
      </DetailGroup>
      {voterAddress && votecoin <= 0 && <WarningAlert>This address holds no Votecoin, so its ballot has no weight.</WarningAlert>}
      {sealed && (
        <div role="status" className="rounded-control bg-positive/10 px-3 py-2 text-[13px]">
          <div className="font-semibold">Ballot sealed</div>
          <div className="text-ink-2">
            {on
              ? 'This period has your ballot. It is revealed for you when the period ends.'
              : 'This period has your ballot. Come back when the period ends to reveal it, or it does not count.'}
          </div>
        </div>
      )}
      {!sealed && left > 0 && answered > 0 && (
        <Button variant="secondary" className="w-full" onClick={onFillInconclusive}>
          Rest inconclusive
        </Button>
      )}
      {!sealed && (
        <Button className="w-full" disabled={!canSubmit} onClick={() => setConfirming(true)}>
          Submit ballot
        </Button>
      )}
      <SentNote text="Ballot sealed." txid={txid} />
      <Checkbox label="Auto reveal" checked={on} onChange={(value) => setSwitching(value)} />
      <InlineError>{autoReveal.error ? `Failed to read auto reveal: ${errorText(autoReveal.error)}` : null}</InlineError>
      <p className="text-[12px] text-ink-2">Reveals each sealed ballot of this wallet once its period closes.</p>
      {!sealed && (
        <p className="text-[12px] text-ink-2">
          {total === 0
            ? 'Nothing to answer in this period.'
            : left > 0
              ? `A ballot answers every decision of the period. ${left} to go.`
              : 'The ballot stays sealed until the period ends. It counts once it is revealed.'}
        </p>
      )}
      {confirming && (
        <ConfirmDialog
          title="Submit ballot"
          action="Submit"
          rows={decisions
            .filter((d) => values.has(d.id))
            .map((d) => {
              const value = values.get(d.id);
              return [d.question, value === null || value === undefined ? 'Inconclusive' : voteLabel(d, value)] as [string, string];
            })}
          onClose={() => setConfirming(false)}
          run={async (options) => {
            try {
              setTxid(await submit(options));
              onSealed();
            } catch (err) {
              if (errorText(err).toLowerCase().includes('already submitted')) {
                onSealed();
                throw new Error('This address already sealed a ballot in this period. A period takes one ballot per address.');
              }
              throw err;
            }
            await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
          }}
        />
      )}
      {switching !== null && (
        <ConfirmDialog
          title={switching ? 'Turn on auto reveal' : 'Turn off auto reveal'}
          action={switching ? 'Turn on' : 'Turn off'}
          rows={[]}
          onClose={() => setSwitching(null)}
          run={async (options) => {
            await orchestrator.setBallotAutoReveal({ enabled: switching }, options);
            await queryClient.invalidateQueries({ queryKey: truthcoinKey('autoReveal') });
          }}
        />
      )}
    </Card>
  );
}

function YourVotesCard({ votes }: { votes: ReturnType<typeof useVotesOf>['data'] }) {
  const rows = (votes?.votes ?? []).map((vote) => {
    const period = votes?.periods.get(vote.periodId) ?? null;
    const decision = period?.decisions.find((d) => d.id === vote.decisionId);
    const consensus = period?.consensus?.get(vote.decisionId);
    return {
      id: `${vote.decisionId}-${vote.periodId}`,
      question: decision?.question ?? '',
      yours: voteLabel(decision, vote.value),
      consensus: consensus === undefined ? 'not resolved yet' : voteLabel(decision, consensus),
      periodId: vote.periodId,
    };
  });
  return (
    <Card className="flex min-h-[320px] flex-col overflow-hidden lg:flex-1">
      <p className="px-4 pt-4 pb-2 text-[12px] text-ink-2">Answers that you revealed, with the consensus after resolution.</p>
      <DataTable
        label="Your votes"
        columns={[
          { key: 'question', label: 'Question', width: 'minmax(200px,2fr)', cell: (r) => <span className="truncate">{r.question}</span> },
          { key: 'yours', label: 'Your vote', width: 'minmax(100px,1fr)', cell: (r) => r.yours },
          { key: 'consensus', label: 'Consensus', width: 'minmax(120px,1fr)', cell: (r) => r.consensus },
          { key: 'period', label: 'Period', width: '90px', cell: (r) => `Period ${r.periodId}` },
        ]}
        rows={rows}
        rowId={(r) => r.id}
        empty="You sent no vote yet"
      />
    </Card>
  );
}

function YourDecisionsCard({ slots }: { slots: Slot[] }) {
  return (
    <Card className="flex min-h-[320px] flex-col overflow-hidden lg:flex-1">
      <p className="px-4 pt-4 pb-2 text-[12px] text-ink-2">Decisions that you claimed. Voters answer each one in the period after its own.</p>
      <DataTable
        label="Your decisions"
        columns={[
          { key: 'question', label: 'Question', width: 'minmax(200px,2fr)', cell: (s) => <span className="truncate">{slotLabel(s)}</span> },
          { key: 'period', label: 'Voted in', width: '110px', cell: (s) => `Period ${s.periodIndex + 1}` },
          {
            key: 'state',
            label: 'State',
            width: '110px',
            cell: (s) => <StatusCell tone={s.state === 'resolved' ? 'neutral' : 'success'} label={slotStateNames[s.state]} />,
          },
        ]}
        rows={slots}
        rowId={(s) => s.id}
        empty="You claimed no decision yet"
      />
    </Card>
  );
}

/** Sends Votecoin from one wallet address to another holder. */
export function SendVotecoinCard({ holders }: { holders: VotecoinHolder[] }) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const [picked, setPicked] = useState<string | null>(null);
  const [dest, setDest] = useState('');
  const [amount, setAmount] = useState('');
  const [confirming, setConfirming] = useState(false);
  const [txid, setTxid] = useState<string | null>(null);
  const sender = holders.find((h) => h.address === picked) ?? holders[0];
  const sendable = sender?.votecoin ?? 0;
  const total = holders.reduce((sum, h) => sum + h.votecoin, 0);
  const units = parseCount(amount);
  const to = dest.trim();
  const canSend = to !== '' && units > 0 && units <= sendable;

  if (holders.length === 0) {
    return (
      <Card className="flex flex-col gap-2 p-4">
        <h2 className="text-[15px] font-semibold">Send Votecoin</h2>
        <p className="text-[13px] text-ink-2">This wallet holds no Votecoin.</p>
      </Card>
    );
  }
  return (
    <Card className="flex flex-col gap-3 p-4">
      <div className="flex flex-col gap-0.5">
        <h2 className="text-[15px] font-semibold">Send Votecoin</h2>
        <p className="text-[12px] text-ink-2">Sending Votecoin gives away that share of your vote weight.</p>
      </div>
      {holders.length > 1 && (
        <div className="flex flex-col gap-1">
          <span className="text-[12px] text-ink-2">From</span>
          <Select
            label="From"
            value={sender.address}
            options={holders.map((h) => ({ value: h.address, label: `${shortAddress(h.address, 8, 4)} · ${formatCount(h.votecoin)}` }))}
            onChange={setPicked}
          />
        </div>
      )}
      <div>
        <FieldLabel htmlFor="votecoin-dest">To address</FieldLabel>
        <TextInput id="votecoin-dest" placeholder="Truthcoin address" autoComplete="off" value={dest} onChange={(e) => setDest(e.target.value)} />
      </div>
      <div>
        <FieldLabel htmlFor="votecoin-amount">Amount (Votecoin)</FieldLabel>
        <TextInput
          id="votecoin-amount"
          inputMode="numeric"
          placeholder="5000"
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
          trailing={<MaxButton onClick={() => setAmount(`${sendable}`)} />}
        />
      </div>
      <InlineError>{units > sendable ? `The address holds ${formatCount(sendable)} Votecoin.` : null}</InlineError>
      <Button className="w-full" disabled={!canSend} onClick={() => setConfirming(true)}>
        Send Votecoin
      </Button>
      <SentNote text="Votecoin sent." txid={txid} />
      {confirming && (
        <ConfirmDialog
          title="Send Votecoin"
          action="Send"
          rows={[
            ['Amount', `${formatCount(units)} Votecoin`],
            ['To', to],
            ...(holders.length > 1 ? [['From', shortAddress(sender.address, 8, 4)] as [string, string]] : []),
            ['Vote weight you keep', `${formatCount(total - units)} Votecoin`],
          ]}
          onClose={() => setConfirming(false)}
          run={async (options) => {
            const response = await client.transferVotecoin(
              { dest: to, votecoinUnits: BigInt(units), sender: holders.length > 1 ? sender.address : undefined },
              options,
            );
            setTxid(response.txid);
            setDest('');
            setAmount('');
            await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
          }}
        />
      )}
    </Card>
  );
}
