'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { useQueryClient } from '@tanstack/react-query';
import { useCallback, useEffect, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field, FieldRow, Select } from '@/components/modern/field';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import {
  Button,
  Card,
  CardError,
  ChoiceRow,
  Empty,
  FactRow,
  FormError,
  Note,
  RoundButton,
  Row,
  SkeletonRows,
  SwitchRow,
  ValueRow,
} from '@/components/modern/parts';
import { TradeConfirm, CountField, GreyText, plural } from '@/components/modern/trade';
import { useNotifyTx } from '@/components/notifications';
import { useTruthcoinOpen } from '@/components/truthcoin-parts';
import { copyText, Menu } from '@/components/ui';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { truthcoinFeatureInMode } from '@/lib/mode';
import { useNow } from '@/lib/network-queries';
import { notifications } from '@/lib/notifications';
import { usePhone } from '@/lib/phone';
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

const votingHelp = 'Votecoin holders answer the decisions of each period. Answers that match the consensus earn Votecoin.';
const answerHelp = 'Answer what really happened. Pick Inconclusive when a question has no clear answer.';
const noVoteWeight = 'This address holds no Votecoin, so its ballot has no weight.';
const noVotecoin = 'This wallet holds no Votecoin.';
const sendVotecoinHelp = 'Sending Votecoin gives away that share of your vote weight.';

/** The answers of one period. A null answer is Inconclusive. */
type Answers = { periodId: number | null; values: Map<string, number | null> };

type VotingPanel =
  | { kind: 'ballot' }
  | { kind: 'answer'; id: string }
  | { kind: 'submit' }
  | { kind: 'reveal' }
  | { kind: 'past'; periodId: number }
  | { kind: 'send' };

/** Such as "3f9a1b2c…c210". */
const short = (address: string) => (address.length <= 16 ? address : `${address.slice(0, 8)}…${address.slice(-4)}`);

/** How a voter answers the decision. */
function answerKind(decision: Decision): string {
  return decision.kind === 'scaled' ? 'number' : decision.kind === 'category' ? 'choice' : 'yes or no';
}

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

/** The Voting page: the decisions of the period, the past ones, and the ballot beside them. */
export function Voting() {
  const openPage = useTruthcoinOpen();
  const queryClient = useQueryClient();
  const client = useTruthcoin();
  const orchestrator = useClient(OrchestratorService);
  const phone = usePhone();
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
  const [panel, setPanel] = useState<VotingPanel | null>(() => (phone ? null : { kind: 'ballot' }));
  const [revealing, setRevealing] = useState(false);
  const [revealError, setRevealError] = useState<string | null>(null);
  const [autoRevealError, setAutoRevealError] = useState<string | null>(null);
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

  const refreshButton = <RoundButton icon="refreshCw" label="Refresh" onClick={refresh} />;
  if (slot.isPending || (period.isPending && slot.data !== undefined)) {
    return (
      <ToolPage title="Voting" onBack={() => openPage('more')} actions={refreshButton}>
        <Card>
          <SkeletonRows label="Voting data loads" />
        </Card>
      </ToolPage>
    );
  }

  const v = voter.data ?? null;
  const testing = slot.data?.isTestingMode === true;
  const closesIn = p ? closesInText(p, testing, tip, now) : null;
  const values = answers.periodId === p?.periodId ? answers.values : new Map<string, number | null>();
  const setValues = (change: (map: Map<string, number | null>) => void) => {
    const map = new Map(values);
    change(map);
    setAnswers({ periodId: p?.periodId ?? null, values: map });
  };
  const decisions = p?.decisions ?? [];
  const answered = decisions.filter((d) => values.has(d.id)).length;
  const isSealed = p !== null && !!voterAddress && sealed.has(ballotKey(p.periodId, voterAddress));
  const canReveal = revealBallot !== null && sealed.has(revealBallot);
  const revealed = revealBallot !== null && revealedHere.has(revealBallot);
  const revealTitle = revealed ? 'Ballot Revealed' : 'Reveal Your Ballot';
  const hashes = new Set((addresses.data ?? []).map(addressPubkeyHashHex).filter((h): h is string => h !== null));
  const yourDecisions = (slots.data ?? []).filter((s) => s.decision !== null && hashes.has(s.makerHash));
  const pageError = [slot.error, period.error, voter.error].find((e) => e);
  const answerOf = (d: Decision): string | null => {
    if (!values.has(d.id)) {
      return null;
    }
    const value = values.get(d.id);
    return value === null || value === undefined ? 'Inconclusive' : voteLabel(d, value);
  };
  const upcoming = decisions.length === 0 ? (next.data?.decisions ?? []) : [];
  const opensIn = closesIn?.replace('Closes', 'opens') ?? 'opens when this period ends';
  const nothingToAnswer =
    upcoming.length === 0
      ? 'Nothing to answer in this period.'
      : `Nothing to answer in this period. Voting on the ${plural(upcoming.length, 'decision')} of period ${next.data?.periodId} ${opensIn}.`;

  const reveal = async () => {
    if (!revealPeriod || !voterAddress) {
      return;
    }
    const done = () => {
      if (revealBallot) {
        updateSealed((set) => set.delete(revealBallot));
        setRevealedHere((set) => new Set(set).add(revealBallot));
      }
    };
    setRevealing(true);
    setRevealError(null);
    try {
      await client.voteReveal({ votingPeriod: revealPeriod.periodId, voter: voterAddress });
      done();
      notifications.add({ title: 'Ballot revealed', content: '', kind: 'success' });
    } catch (err) {
      if (ConnectError.from(err).code === Code.PermissionDenied) {
        setRevealError(errorText(err));
      } else {
        const problem = revealProblem(err, revealPeriod.periodId);
        if (problem.revealed) {
          done();
        }
        if (problem.nothingSealed && revealBallot) {
          updateSealed((set) => set.delete(revealBallot));
        }
        setRevealError(problem.message);
      }
    } finally {
      setRevealing(false);
    }
    await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
  };

  const setAutoRevealOn = async (enabled: boolean) => {
    setAutoRevealError(null);
    try {
      await orchestrator.setBallotAutoReveal({ enabled });
      await queryClient.invalidateQueries({ queryKey: truthcoinKey('autoReveal') });
    } catch (err) {
      setAutoRevealError(`Auto reveal did not change: ${errorText(err)}`);
    }
  };

  const submit = async () => {
    try {
      await client.voteSubmit({
        votesJson: JSON.stringify(
          decisions.filter((d) => values.has(d.id)).map((d) => ({ decision_id: d.id, vote_value: values.get(d.id) ?? null })),
        ),
        voter: (holders.data?.length ?? 0) > 1 ? (voterAddress ?? undefined) : undefined,
      });
    } catch (err) {
      if (errorText(err).toLowerCase().includes('already submitted') && p && voterAddress) {
        updateSealed((set) => set.add(ballotKey(p.periodId, voterAddress)));
        throw new Error('This address already sealed a ballot in this period. A period takes one ballot per address.');
      }
      throw err;
    }
    if (p && voterAddress) {
      updateSealed((set) => set.add(ballotKey(p.periodId, voterAddress)));
    }
    setAnswers({ periodId: p?.periodId ?? null, values: new Map() });
    notifications.add({
      title:
        autoReveal.data === true
          ? 'Ballot sealed. The app reveals it when the period ends.'
          : 'Ballot sealed. Reveal it by hand when the period ends.',
      content: '',
      kind: 'success',
    });
    setPanel({ kind: 'ballot' });
    await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
  };

  const closePanel = () => setPanel(null);
  let side: React.ReactNode;
  if (panel?.kind === 'ballot') {
    side = (
      <BallotPanel
        period={p}
        holders={holders.data ?? []}
        voterAddress={voterAddress ?? null}
        voterError={defaultVoter.error ? `Failed to read the voter address: ${errorText(defaultVoter.error)}` : null}
        holdersError={holders.error ? `Failed to read the Votecoin addresses: ${errorText(holders.error)}` : null}
        votecoin={v?.votecoin ?? 0}
        totalVotes={v?.totalVotes ?? 0}
        periodsActive={v?.periodsActive ?? 0}
        answered={answered}
        sealed={isSealed}
        autoReveal={autoReveal.data === true}
        autoRevealReadError={autoReveal.error ? `Failed to read auto reveal: ${errorText(autoReveal.error)}` : null}
        autoRevealError={autoRevealError}
        onAutoReveal={(on) => void setAutoRevealOn(on)}
        onPick={setPicked}
        onSubmit={() => setPanel({ kind: 'submit' })}
        onFillInconclusive={() =>
          setValues((map) => {
            for (const d of decisions) {
              if (!map.has(d.id)) {
                map.set(d.id, null);
              }
            }
          })
        }
        onClose={closePanel}
      />
    );
  } else if (panel?.kind === 'answer') {
    side = (
      <AnswerPanel
        decisions={decisions}
        first={panel.id}
        values={values}
        onAnswer={(id, answer) => setValues((map) => map.set(id, answer))}
        onClear={(id) => setValues((map) => map.delete(id))}
        onBallot={() => setPanel({ kind: 'ballot' })}
      />
    );
  } else if (panel?.kind === 'submit') {
    side = (
      <TradeConfirm
        title="Submit Ballot"
        action="Submit"
        note="Check your answers before you send the ballot to the chain."
        rows={decisions.flatMap((d) => {
          const answer = answerOf(d);
          return answer === null ? [] : [[d.question, answer] as [string, string]];
        })}
        run={submit}
        onBack={() => setPanel({ kind: 'ballot' })}
      />
    );
  } else if (panel?.kind === 'reveal') {
    side = (
      <Panel
        title={revealTitle}
        onClose={closePanel}
        footer={
          revealed || !revealPeriod ? undefined : (
            <>
              <FormError error={revealError} />
              {canReveal && (
                <div className="pb-2">
                  <Note>{`${revealWindowText(slot.data)} An unrevealed ballot is lost.`}</Note>
                </div>
              )}
              <Button label="Reveal Ballot" loading={revealing} onClick={() => void reveal()} />
            </>
          )
        }
      >
        <p className="text-[16px] leading-[1.25]">
          {!revealPeriod
            ? 'The reveal window is closed.'
            : revealed
              ? `Your answers for period ${revealPeriod.periodId} now count.`
              : !canReveal
                ? `Period ${revealPeriod.periodId} has closed. If this address sealed a ballot on another device, reveal it now.`
                : autoReveal.data === true
                  ? `Period ${revealPeriod.periodId} has closed. Your ballot is revealed for you shortly, or reveal it now.`
                  : `Period ${revealPeriod.periodId} has closed. A sealed ballot counts only after you reveal it.`}
        </p>
      </Panel>
    );
  } else if (panel?.kind === 'past') {
    const id = panel.periodId;
    const shown = (votes.data?.votes ?? []).filter((vote) => vote.periodId === id);
    side = (
      <Panel title={`Period ${id}`} onClose={closePanel}>
        <GreyText>Answers that you revealed, with the consensus after resolution.</GreyText>
        {shown.map((vote) => {
          const past = votes.data?.periods.get(vote.periodId) ?? null;
          const decision = past?.decisions.find((d) => d.id === vote.decisionId);
          const consensus = past?.consensus?.get(vote.decisionId);
          return (
            <div key={vote.decisionId} className="pt-3">
              <p className="line-clamp-4 text-[16px] leading-[1.25] font-medium">{decision?.question ?? ''}</p>
              <ValueRow label="Your Vote" value={voteLabel(decision, vote.value)} />
              <ValueRow label="Consensus" value={consensus === undefined ? 'not resolved yet' : voteLabel(decision, consensus)} />
            </div>
          );
        })}
      </Panel>
    );
  } else if (panel?.kind === 'send') {
    side = (
      <SendVotecoinPanel
        holders={holders.data ?? []}
        holdersError={holders.error ? `Failed to read the Votecoin addresses: ${errorText(holders.error)}` : null}
        onClose={closePanel}
      />
    );
  }

  const pastIds = [...new Set((votes.data?.votes ?? []).map((vote) => vote.periodId))].sort((a, b) => b - a);
  const pastSummary = (id: number) => {
    const list = (votes.data?.votes ?? []).filter((vote) => vote.periodId === id);
    const periodData = votes.data?.periods.get(id) ?? null;
    const resolved = list.filter((vote) => periodData?.consensus?.get(vote.decisionId) !== undefined);
    const agreed = resolved.filter((vote) => periodData?.consensus?.get(vote.decisionId) === vote.value).length;
    return [
      plural(list.length, 'answer'),
      resolved.length === 0 ? 'not resolved yet' : `${agreed} ${agreed === 1 ? 'agrees' : 'agree'} with the consensus`,
    ].join(' · ');
  };
  const decisionsError = [pageError ? errorText(pageError) : null].filter(Boolean).join('\n') || null;

  return (
    <ToolPage title="Voting" onBack={() => openPage('more')} actions={refreshButton} panel={side}>
      {revealPeriod && (
        <Card>
          <Row
            icon={revealed ? 'check' : 'eye'}
            accent={canReveal}
            title={revealTitle}
            subtitle={`Period ${revealPeriod.periodId}`}
            onClick={() => setPanel({ kind: 'reveal' })}
          />
        </Card>
      )}
      <ListCard
        title={p ? `Decisions in Period ${p.periodId}` : 'Decisions'}
        trailing={
          decisions.length === 0 || isSealed ? undefined : (
            <span className="text-[14px] text-ink-2">{`${answered} of ${decisions.length} answered`}</span>
          )
        }
        top={
          decisions.length > 0 ? undefined : (
            <>
              <p className="line-clamp-4 text-[16px] leading-[1.25]">{nothingToAnswer}</p>
              <GreyText>{votingHelp}</GreyText>
            </>
          )
        }
        error={decisionsError}
        empty=""
      >
        {[
          ...(decisions.length === 0
            ? upcoming.map((d) => <ValueRow key={d.id} label={d.question} value={answerKind(d)} />)
            : decisions.map((d) => {
                const answer = answerOf(d);
                const waits = answer === null && !isSealed;
                return (
                  <Row
                    key={d.id}
                    icon={waits ? 'badgeCheck' : 'check'}
                    accent={waits}
                    title={d.question}
                    titleLines={3}
                    subtitle={isSealed ? 'Ballot sealed' : waits ? 'Waits for your answer' : `Your answer: ${answer}`}
                    onClick={() => setPanel(isSealed ? { kind: 'ballot' } : { kind: 'answer', id: d.id })}
                  />
                );
              })),
          <Row
            key="ballot"
            icon="fileText"
            title="Your Ballot"
            subtitle={[...(closesIn ? [closesIn] : []), ...(testing ? ['Test node'] : [])].join(' · ')}
            onClick={() => setPanel({ kind: 'ballot' })}
          />,
        ]}
      </ListCard>
      <ListCard
        title="Past Decisions"
        error={votes.error ? `Failed to load your votes: ${errorText(votes.error)}` : null}
        empty={votes.error ? '' : 'You sent no vote yet'}
      >
        {pastIds.map((id) => (
          <Row key={id} icon="badgeCheck" title={`Period ${id}`} subtitle={pastSummary(id)} onClick={() => setPanel({ kind: 'past', periodId: id })} />
        ))}
      </ListCard>
      <ListCard
        title="Your Decisions"
        error={slots.error ? `Failed to load slots: ${errorText(slots.error)}` : null}
        empty={slots.error ? '' : 'You claimed no decision yet'}
      >
        {yourDecisions.map((s) => (
          <FactRow
            key={s.id}
            icon="fileText"
            title={slotLabel(s)}
            subtitle={`Voted in period ${s.periodIndex + 1} · ${slotStateNames[s.state]}`}
          />
        ))}
      </ListCard>
      <Card title="Other Actions">
        <Row icon="arrowUp" title="Send Votecoin" onClick={() => setPanel({ kind: 'send' })} />
        {truthcoinFeatureInMode('simulator') && <Row icon="scale" title="Vote Simulator" onClick={() => openPage('simulator')} />}
      </Card>
    </ToolPage>
  );
}

/** Who votes, how far the answers are, and the button that seals the ballot. */
function BallotPanel({
  period,
  holders,
  voterAddress,
  voterError,
  holdersError,
  votecoin,
  totalVotes,
  periodsActive,
  answered,
  sealed,
  autoReveal,
  autoRevealReadError,
  autoRevealError,
  onAutoReveal,
  onPick,
  onSubmit,
  onFillInconclusive,
  onClose,
}: {
  period: PeriodSummary | null;
  holders: VotecoinHolder[];
  voterAddress: string | null;
  voterError: string | null;
  holdersError: string | null;
  votecoin: number;
  totalVotes: number;
  periodsActive: number;
  answered: number;
  sealed: boolean;
  autoReveal: boolean;
  autoRevealReadError: string | null;
  autoRevealError: string | null;
  onAutoReveal: (on: boolean) => void;
  onPick: (address: string) => void;
  onSubmit: () => void;
  onFillInconclusive: () => void;
  onClose: () => void;
}) {
  const total = period?.decisions.length ?? 0;
  const left = total - answered;
  const canSubmit = !sealed && total > 0 && answered >= total;
  const ballotNote =
    total === 0
      ? 'Nothing to answer in this period.'
      : left > 0
        ? `A ballot answers every decision of the period. ${left} to go.`
        : 'The ballot stays sealed until the period ends. It counts once it is revealed.';
  const title = voterAddress ? `Vote as ${short(voterAddress)}` : 'No voter address yet';
  const weight = `${formatCount(holders.find((h) => h.address === voterAddress)?.votecoin ?? votecoin)} Votecoin`;
  return (
    <Panel
      title="Your Ballot"
      onClose={onClose}
      menu={voterAddress ? [{ label: 'Copy Voter Address', onSelect: () => void copyText(voterAddress) }] : undefined}
      footer={
        <div className="flex flex-col gap-2">
          {voterAddress && votecoin <= 0 && <FormError error={noVoteWeight} />}
          {sealed ? (
            <Note>
              {autoReveal
                ? 'This period has your ballot. It is revealed for you when the period ends.'
                : 'This period has your ballot. Come back when the period ends to reveal it, or it does not count.'}
            </Note>
          ) : (
            <>
              <Note>{left > 0 || total === 0 ? ballotNote : `${ballotNote} An unrevealed ballot is lost.`}</Note>
              <Button label="Submit Ballot" onClick={canSubmit ? onSubmit : null} />
              <Button label="Rest Inconclusive" secondary onClick={left > 0 && answered > 0 ? onFillInconclusive : null} />
            </>
          )}
        </div>
      }
    >
      {holders.length > 1 ? (
        <Menu
          align="left"
          items={holders.map((h) => ({ label: `${short(h.address)} · ${formatCount(h.votecoin)}`, onSelect: () => onPick(h.address) }))}
          trigger={(toggle) => <Row icon="atSign" title={title} subtitle={weight} onClick={toggle} />}
        />
      ) : (
        <FactRow icon="atSign" title={title} subtitle={weight} />
      )}
      <CardError error={voterError} />
      <CardError error={holdersError} />
      <ValueRow label="Reputation" value={votecoin > 0 ? reputationText(votecoin) : '0%'} />
      {period && <ValueRow label="Period" value={`${period.periodId} · ${period.status}`} />}
      <ValueRow
        label="Turnout"
        value={
          period
            ? `${(period.participationRate * 100).toFixed(1)}% · ${period.activeVoters} of ${period.totalVoters} voters`
            : 'no period data'
        }
      />
      <ValueRow label="Answers Counted" value={`${totalVotes} in ${plural(periodsActive, 'period')}`} />
      <ValueRow label="Answered" value={sealed ? 'Ballot sealed' : `${answered} of ${total}`} />
      <SwitchRow
        icon="eye"
        title="Auto Reveal"
        subtitle="Reveals the ballot when the period closes"
        value={autoReveal}
        onChange={onAutoReveal}
      />
      <CardError error={autoRevealReadError} />
      <CardError error={autoRevealError} />
    </Panel>
  );
}

/** The answers to one decision, with a button to the next one. */
function AnswerPanel({
  decisions,
  first,
  values,
  onAnswer,
  onClear,
  onBallot,
}: {
  decisions: Decision[];
  first: string;
  values: Map<string, number | null>;
  onAnswer: (id: string, answer: number | null) => void;
  onClear: (id: string) => void;
  onBallot: () => void;
}) {
  const [id, setId] = useState(first);
  const index = decisions.findIndex((d) => d.id === id);
  const next = [...decisions.slice(index + 1), ...decisions.slice(0, Math.max(index, 0))].find((d) => !values.has(d.id)) ?? null;
  const decision = index < 0 ? null : decisions[index];
  return (
    <Panel
      title="Your Answer"
      onClose={null}
      onBack={onBallot}
      footer={
        <div className="flex flex-col gap-2">
          <Note>{answerHelp}</Note>
          {next === null ? (
            <Button label="Your Ballot" onClick={onBallot} />
          ) : (
            <Button label="Next Decision" onClick={() => setId(next.id)} />
          )}
        </div>
      }
    >
      {decision === null ? (
        <Empty>This decision is not in the open period.</Empty>
      ) : (
        <>
          <p className="line-clamp-6 pb-2 text-[18px] leading-[1.25] font-medium">{decision.question}</p>
          <Answers
            key={decision.id}
            decision={decision}
            answered={values.has(decision.id)}
            value={values.get(decision.id) ?? null}
            onAnswer={(answer) => onAnswer(decision.id, answer)}
            onClear={() => onClear(decision.id)}
          />
        </>
      )}
    </Panel>
  );
}

function Answers({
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
  const [number, setNumber] = useState(answered && value !== null ? voteLabel(decision, value) : '');
  const pick = (answer: number | null) => {
    setNumber('');
    if (answered && answer === value) {
      onClear();
    } else {
      onAnswer(answer);
    }
  };
  const choice = (icon: 'circle' | 'check' | 'x' | 'circleHelp', label: string, answer: number | null) => (
    <ChoiceRow key={label} icon={icon} title={label} selected={answered && answer === value} onClick={() => pick(answer)} />
  );
  return (
    <div role="listbox" aria-label="Answers">
      {decision.kind === 'scaled' ? (
        <div className="py-2">
          <Field
            label="Number"
            placeholder="0"
            inputMode="decimal"
            value={number}
            onChange={(text) => {
              setNumber(text);
              const n = text.trim() === '' ? Number.NaN : Number(text);
              if (Number.isFinite(n)) {
                onAnswer(n);
              } else {
                onClear();
              }
            }}
          />
        </div>
      ) : decision.kind === 'category' ? (
        decision.options.map((label, i) => choice('circle', label, i))
      ) : (
        <>
          {choice('check', 'Yes', 1)}
          {choice('x', 'No', 0)}
        </>
      )}
      {choice('circleHelp', 'Inconclusive', null)}
    </div>
  );
}

/** Sends Votecoin from one wallet address to another holder. */
export function SendVotecoinPanel({
  holders,
  holdersError,
  onClose,
}: {
  holders: VotecoinHolder[];
  holdersError: string | null;
  onClose: () => void;
}) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const notifyTx = useNotifyTx();
  const [picked, setPicked] = useState<string | null>(null);
  const [dest, setDest] = useState('');
  const [amount, setAmount] = useState('');
  const [confirming, setConfirming] = useState(false);
  const sender = holders.find((h) => h.address === picked) ?? holders[0];
  const sendable = sender?.votecoin ?? 0;
  const total = holders.reduce((sum, h) => sum + h.votecoin, 0);
  const units = parseCount(amount);
  const to = dest.trim();
  const canSend = to !== '' && units > 0 && units <= sendable;

  if (confirming && sender) {
    return (
      <TradeConfirm
        title="Send Votecoin"
        action="Send"
        rows={[
          ['Amount', `${formatCount(units)} Votecoin`],
          ['To', to],
          ...(holders.length > 1 ? [['From', short(sender.address)] as [string, string]] : []),
          ['Vote Weight You Keep', `${formatCount(total - units)} Votecoin`],
        ]}
        run={async () => {
          const response = await client.transferVotecoin({
            dest: to,
            votecoinUnits: BigInt(units),
            sender: holders.length > 1 ? sender.address : undefined,
          });
          notifyTx('Votecoin sent', response.txid, 'success');
          await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
          onClose();
        }}
        onBack={() => setConfirming(false)}
      />
    );
  }
  return (
    <Panel
      title="Send Votecoin"
      onClose={onClose}
      footer={
        holders.length === 0 ? undefined : (
          <>
            <FormError error={units > sendable ? `The address holds ${formatCount(sendable)} Votecoin.` : null} />
            <div className="pb-2">
              <Note>{sendVotecoinHelp}</Note>
            </div>
            <Button label="Send Votecoin" onClick={canSend ? () => setConfirming(true) : null} />
          </>
        )
      }
    >
      {holdersError ? <CardError error={holdersError} /> : holders.length === 0 && <Empty>{noVotecoin}</Empty>}
      {holders.length > 0 && (
        <>
          <CountField
            value={amount}
            onChange={setAmount}
            unit="Votecoin"
            label="Amount"
            detail={`Balance ${formatCount(sendable)}`}
            onMax={() => setAmount(formatCount(sendable))}
          />
          <FieldRow icon="atSign" label="To Address" placeholder="Truthcoin address" value={dest} onChange={setDest} />
          {holders.length > 1 && (
            <Select
              label="From"
              options={holders.map((h) => ({ value: h.address, label: `${short(h.address)} · ${formatCount(h.votecoin)}` }))}
              selected={sender?.address ?? null}
              onChange={setPicked}
            />
          )}
        </>
      )}
    </Panel>
  );
}
