'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useSearchParams } from 'next/navigation';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import {
  Amount,
  BigValue,
  Card,
  CardError,
  ChoiceRow,
  Empty,
  FactRow,
  GroupTitle,
  IconCircle,
  RoundButton,
  Row,
  SkeletonRows,
  ValueRow,
} from '@/components/modern/parts';
import { useBundles, useBundleVotes, votesOf } from '@/components/sidechain-withdrawals';
import { copyText } from '@/components/ui';
import type { WithdrawalBundle } from '@/gen/drivechain/v1/drivechain_pb';
import { type M4HistoryEntry, M4Service, type M4Vote, type VotePolicy } from '@/gen/m4/v1/m4_pb';
import { useAppRouter } from '@/lib/app-router';
import { slotIconName } from '@/lib/chain-icons';
import { groupThousands, shortId } from '@/lib/format';
import { withdrawalAdminPath } from '@/lib/nav';
import { keys, useNetwork, useSlots } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { txidOrder } from '@/lib/sidechain-admin';
import { sidechainsOnNetwork } from '@/lib/sidechains';
import { useMoney } from '@/lib/unit';
import {
  bundleStatusLabel,
  bundleTotalSats,
  chainVoteText,
  defaultVoteText,
  isPendingBundle,
  pendingText,
  slotLabel,
  voteLook,
  votePolicyChoices,
} from '@/lib/withdrawal-admin';


function useVotes() {
  const m4 = useBitwindowdClient(M4Service);
  return useQuery({ queryKey: keys.votes, queryFn: () => m4.getVotes({}), refetchInterval: 10_000 });
}

function useM4History() {
  const m4 = useBitwindowdClient(M4Service);
  return useQuery({
    queryKey: keys.m4History,
    queryFn: async () => (await m4.getM4History({ limit: 10 })).history,
    refetchInterval: 10_000,
  });
}

type VoteChange = { kind: 'policy'; policy: VotePolicy } | { kind: 'upvote'; slot: number; m6id: string | undefined };

/** Sends one vote change. The error names the kind of change that failed. */
function useVoteChange() {
  const m4 = useBitwindowdClient(M4Service);
  const queryClient = useQueryClient();
  const [error, setError] = useState<{ kind: VoteChange['kind']; text: string } | null>(null);
  const run = async (change: VoteChange) => {
    setError(null);
    try {
      if (change.kind === 'policy') {
        await m4.setVotePolicy({ policy: change.policy });
      } else {
        await m4.setBundleUpvote({ sidechainSlot: change.slot, m6id: change.m6id });
      }
      await queryClient.invalidateQueries({ queryKey: keys.votes });
    } catch (err) {
      setError({
        kind: change.kind,
        text:
          change.kind === 'policy'
            ? `Could not set the default vote: ${errorText(err)}`
            : `Could not set the upvote: ${errorText(err)}`,
      });
    }
  };
  return { run, error };
}

type Votes = ReturnType<typeof useVotes>;
type Change = ReturnType<typeof useVoteChange>;

type Open =
  | { kind: 'policy' }
  | { kind: 'chain'; slot: number; bundle: string | null }
  | { kind: 'block'; entry: M4HistoryEntry };

/** Withdrawal Admin: the vote on the withdrawal bundles of each sidechain, and the votes of the last blocks. */
export function WithdrawalAdminPage() {
  const network = useNetwork();
  if (network.isPending) {
    return null;
  }
  if (!sidechainsOnNetwork(network.id)) {
    return <NotAvailable />;
  }
  return <WithdrawalAdmin />;
}

function NotAvailable() {
  return (
    <ToolPage title="Withdrawal Admin">
      <Card title="Unlock M4 Features with BIP300">
        <div className="flex flex-col gap-3 text-[14px] leading-[1.25]">
          <p className="text-ink-2">
            The Sidechain Withdrawal Admin (M4 Explorer) is only available on Drivechain-enabled networks (eCash and
            Signet). These networks implement BIP300, which enables trustless two-way pegged sidechains.
          </p>
          <h3 className="pt-2 text-[16px] font-medium">What is M4?</h3>
          <p className="text-ink-2">
            M4 is the mechanism for handling sidechain withdrawals in BIP300. As a miner or node operator, you can vote
            on withdrawal bundles and help secure the sidechain-to-mainchain peg.
          </p>
          <h3 className="pt-2 text-[16px] font-medium">How to Enable</h3>
          <p className="whitespace-pre-line text-ink-2">
            {
              '1. Go to Settings\n2. Switch to "eCash" or "Signet" network\n3. Restart BitWindow\n4. Return here to manage sidechain withdrawals'
            }
          </p>
        </div>
      </Card>
    </ToolPage>
  );
}

function WithdrawalAdmin() {
  const params = useSearchParams();
  const router = useAppRouter();
  const slots = useSlots();
  const votes = useVotes();
  const history = useM4History();
  const change = useVoteChange();
  const [open, setOpen] = useState<Open | null>(() => {
    const picked = params.get('slot');
    return picked !== null && /^\d+$/.test(picked) ? { kind: 'chain', slot: Number(picked), bundle: null } : null;
  });
  const show = (next: Open | null) => {
    const wasChain = open?.kind === 'chain';
    setOpen(next);
    if (next?.kind === 'chain') {
      router.replace(`${withdrawalAdminPath}?slot=${next.slot}`);
    } else if (wasChain) {
      router.replace(withdrawalAdminPath);
    }
  };
  const titleOf = (slot: number) => slotLabel(slot, slots.data?.get(slot)?.title);
  const active = [...(slots.data?.values() ?? [])].sort((a, b) => a.slot - b.slot);
  const list = history.data ?? [];
  let panel = null;
  if (open?.kind === 'policy') {
    panel = <PolicyPanel votes={votes} change={change} onClose={() => show(null)} />;
  } else if (open?.kind === 'chain') {
    panel = (
      <ChainPanel
        slot={open.slot}
        title={titleOf(open.slot)}
        bundle={open.bundle}
        votes={votes}
        change={change}
        onBundle={(m6id) => show({ ...open, bundle: m6id })}
        onClose={() => show(null)}
      />
    );
  } else if (open?.kind === 'block') {
    panel = <BlockPanel entry={open.entry} titleOf={titleOf} onClose={() => show(null)} />;
  }
  return (
    <ToolPage
      title="Withdrawal Admin"
      actions={
        <RoundButton icon="settings" label="Default Vote for All Sidechains" onClick={() => show({ kind: 'policy' })} />
      }
      panel={panel}
      phonePage={open?.kind === 'chain'}
    >
      <ListCard
        title="Active Sidechains"
        error={slots.error ? errorText(slots.error) : votes.error ? errorText(votes.error) : null}
        loading={slots.isPending ? 'Loading the sidechains' : null}
        empty="No active sidechains"
      >
        {active.map((s) => (
          <ChainRow
            key={s.slot}
            slot={s.slot}
            title={titleOf(s.slot)}
            vote={chainVoteText(
              votes.data?.upvotes.some((u) => u.sidechainSlot === s.slot) ?? false,
              votes.data?.policy,
            )}
            onClick={() => show({ kind: 'chain', slot: s.slot, bundle: null })}
          />
        ))}
      </ListCard>
      <ListCard
        title="Vote History"
        error={history.error ? errorText(history.error) : null}
        loading={history.isPending ? 'Loading the votes' : null}
        empty="No vote history available"
      >
        {list.map((entry) => (
          <BlockRow key={entry.blockHash} entry={entry} titleOf={titleOf} onClick={() => show({ kind: 'block', entry })} />
        ))}
      </ListCard>
    </ToolPage>
  );
}

function ChainRow({ slot, title, vote, onClick }: { slot: number; title: string; vote: string; onClick: () => void }) {
  const bundles = useBundles(slot);
  return (
    <Row
      icon={slotIconName(slot)}
      title={title}
      subtitle={pendingText(slot, bundles.data)}
      trailing={<Amount value={vote} />}
      chevron
      onClick={onClick}
    />
  );
}

function PolicyPanel({ votes, change, onClose }: { votes: Votes; change: Change; onClose: () => void }) {
  return (
    <Panel title="Default Vote" onClose={onClose}>
      <div className="pb-2 text-[14px] leading-[1.25] text-ink-2">For all sidechains</div>
      <div role="listbox" aria-label="Default Vote">
        {votePolicyChoices.map((p) => (
          <ChoiceRow
            key={p.value}
            icon={p.icon}
            title={p.label}
            selected={votes.data?.policy === p.value}
            onClick={() => void change.run({ kind: 'policy', policy: p.value })}
          />
        ))}
      </div>
      <CardError error={change.error?.kind === 'policy' ? change.error.text : null} />
    </Panel>
  );
}

function ChainPanel({
  slot,
  title,
  bundle,
  votes,
  change,
  onBundle,
  onClose,
}: {
  slot: number;
  title: string;
  bundle: string | null;
  votes: Votes;
  change: Change;
  onBundle: (m6id: string | null) => void;
  onClose: () => void;
}) {
  const bundles = useBundles(slot);
  const history = useM4History();
  const sorted = [...(bundles.data ?? [])].sort((a, b) => b.blockHeight - a.blockHeight);
  const upvote = votes.data?.upvotes.find((u) => u.sidechainSlot === slot)?.m6id;
  const pushed = bundle === null ? undefined : sorted.find((b) => b.m6id === bundle);
  if (pushed) {
    return (
      <Panel title={title} onClose={onClose} onBack={() => onBundle(null)}>
        <BundleView slot={slot} bundle={pushed} upvote={upvote} votes={votes} change={change} />
      </Panel>
    );
  }
  const error = bundles.error ?? history.error;
  const entries = history.data ?? [];
  return (
    <Panel title={title} onClose={onClose}>
      {bundles.isPending && history.isPending ? (
        <SkeletonRows label="Loading the withdrawal bundles" />
      ) : error ? (
        <CardError error={errorText(error)} />
      ) : (
        <>
          {sorted.length === 0 ? (
            <Empty>No withdrawal bundles pending</Empty>
          ) : sorted.length === 1 ? (
            <BundleView slot={slot} bundle={sorted[0]} upvote={upvote} votes={votes} change={change} />
          ) : (
            <>
              <GroupTitle>Pending Withdrawals</GroupTitle>
              {sorted.map((b) => (
                <BundleRow key={b.m6id} bundle={b} upvoted={upvote === b.m6id} onClick={() => onBundle(b.m6id)} />
              ))}
            </>
          )}
          <GroupTitle>Vote History</GroupTitle>
          {entries.length === 0 && <Empty>No vote history available</Empty>}
          {entries.map((entry) => (
            <ChainVoteRows key={entry.blockHash} entry={entry} slot={slot} />
          ))}
        </>
      )}
    </Panel>
  );
}

function useAmount() {
  const money = useMoney();
  return (b: WithdrawalBundle) => {
    const sats = bundleTotalSats(b);
    return sats === null ? null : money.coin(sats);
  };
}

function BundleRow({ bundle, upvoted, onClick }: { bundle: WithdrawalBundle; upvoted: boolean; onClick: () => void }) {
  const amount = useAmount()(bundle);
  const pending = isPendingBundle(bundle);
  const failed = bundle.status.toLowerCase() === 'failed';
  return (
    <Row
      icon={pending ? 'clock' : failed ? 'x' : 'check'}
      accent={pending}
      title={amount ?? `Bundle ${shortId(txidOrder(bundle.m6id))}`}
      subtitle={pending ? `${groupThousands(bundle.blocksLeft)} blocks left` : `Block ${groupThousands(bundle.blockHeight)}`}
      trailing={<Amount value={upvoted ? 'Upvoted' : bundleStatusLabel(bundle)} />}
      chevron
      onClick={onClick}
    />
  );
}

/** One bundle with the vote for it. */
function BundleView({
  slot,
  bundle,
  upvote,
  votes,
  change,
}: {
  slot: number;
  bundle: WithdrawalBundle;
  upvote: string | undefined;
  votes: Votes;
  change: Change;
}) {
  const amount = useAmount()(bundle);
  const bundleVotes = useBundleVotes(slot);
  const hash = txidOrder(bundle.m6id);
  const known = bundleVotes.data && !bundleVotes.error ? votesOf(bundleVotes.data.votes, bundle.m6id) : null;
  return (
    <div className="flex flex-col">
      <BigValue value={amount ?? bundleStatusLabel(bundle)} />
      <ValueRow label="Bundle" value={shortId(hash)} title={hash} onClick={() => void copyText(hash)} />
      {amount !== null && <ValueRow label="Status" value={bundleStatusLabel(bundle)} />}
      {isPendingBundle(bundle) ? (
        <>
          {known !== null && bundleVotes.data && (
            <ValueRow label="Votes" value={`${groupThousands(known)} of ${groupThousands(bundleVotes.data.threshold)}`} />
          )}
          <ValueRow label="Age" value={`${groupThousands(bundle.age)} of ${groupThousands(bundle.maxAge)} blocks`} />
          <ValueRow label="Blocks Left" value={groupThousands(bundle.blocksLeft)} />
          <GroupTitle>Your Vote</GroupTitle>
          <div role="listbox" aria-label="Your Vote">
            <ChoiceRow
              icon="arrowUp"
              title="Upvote"
              selected={upvote === bundle.m6id}
              onClick={() => void change.run({ kind: 'upvote', slot, m6id: bundle.m6id })}
            />
            <ChoiceRow
              icon="ellipsis"
              title="Default Vote"
              subtitle={defaultVoteText(votes.data?.policy)}
              selected={upvote === undefined}
              onClick={() => upvote !== undefined && void change.run({ kind: 'upvote', slot, m6id: undefined })}
            />
          </div>
          <CardError error={change.error?.kind === 'upvote' ? change.error.text : null} />
        </>
      ) : (
        <ValueRow label="Block" value={groupThousands(bundle.blockHeight)} />
      )}
    </div>
  );
}

/** A block with its votes for all sidechains. */
function BlockRow({
  entry,
  titleOf,
  onClick,
}: {
  entry: M4HistoryEntry;
  titleOf: (slot: number) => string;
  onClick: () => void;
}) {
  const votes = entry.votes;
  const vote = votes.length === 1 ? votes[0] : null;
  const subtitle = vote
    ? [titleOf(vote.sidechainSlot), ...(vote.bundleHash ? [shortId(vote.bundleHash)] : [])].join(' · ')
    : votes.length === 0
      ? 'No withdrawal votes recorded'
      : [...new Set(votes.map((v) => titleOf(v.sidechainSlot)))].join(', ');
  return (
    <Row
      icon="layers"
      title={`Block ${groupThousands(entry.blockHeight)}`}
      subtitle={subtitle}
      trailing={
        votes.length === 0 ? undefined : <Amount value={vote ? voteLook(vote).label : `${groupThousands(votes.length)} votes`} />
      }
      chevron
      onClick={onClick}
    />
  );
}

function BlockPanel({
  entry,
  titleOf,
  onClose,
}: {
  entry: M4HistoryEntry;
  titleOf: (slot: number) => string;
  onClose: () => void;
}) {
  return (
    <Panel title={`Block ${groupThousands(entry.blockHeight)}`} onClose={onClose}>
      {entry.votes.length === 0 && <Empty>No withdrawal votes recorded in this block</Empty>}
      {entry.votes.map((vote, i) => (
        // biome-ignore lint/suspicious/noArrayIndexKey: the votes of one block keep their order.
        <VoteRow key={i} vote={vote} title={titleOf(vote.sidechainSlot)} />
      ))}
    </Panel>
  );
}

/** The votes of one block for one sidechain. */
function ChainVoteRows({ entry, slot }: { entry: M4HistoryEntry; slot: number }) {
  const votes = entry.votes.filter((v) => v.sidechainSlot === slot);
  const title = `Block ${groupThousands(entry.blockHeight)}`;
  if (votes.length === 0) {
    return <FactRow icon="layers" title={title} subtitle="No votes for this sidechain" />;
  }
  return (
    <>
      {votes.map((vote, i) => (
        // biome-ignore lint/suspicious/noArrayIndexKey: the votes of one block keep their order.
        <VoteRow key={i} vote={vote} title={title} />
      ))}
    </>
  );
}

/** One vote. A tap copies its bundle hash. */
function VoteRow({ vote, title }: { vote: M4Vote; title: string }) {
  const { label, icon } = voteLook(vote);
  const alarm = icon === 'triangleAlert';
  const hash = vote.bundleHash;
  if (!hash) {
    return <FactRow icon={icon} title={title} subtitle={label} />;
  }
  return (
    <Row
      leading={<IconCircle icon={icon} className={alarm ? 'text-negative!' : undefined} />}
      title={title}
      subtitle={`Bundle ${shortId(hash)}`}
      trailing={<span className={alarm ? 'shrink-0 text-[16px] text-negative' : 'shrink-0 text-[16px]'}>{label}</span>}
      onClick={() => void copyText(hash)}
    />
  );
}
