'use client';

import { skipToken, useQuery } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import type { ModernIconName } from '@/components/modern/icon';
import { Panel } from '@/components/modern/page';
import { Amount, Button, CardError, Empty, IconCircle, Row, SkeletonRows, Link as TextLink, ValueRow } from '@/components/modern/parts';
import { copyText, Menu } from '@/components/ui';
import { ValidatorService } from '@/gen/cusf/mainchain/v1/validator_pb';
import { DrivechainService, type ListSidechainsResponse_Sidechain } from '@/gen/drivechain/v1/drivechain_pb';
import { useAppRouter } from '@/lib/app-router';
import { buildChainApi } from '@/lib/chain-api';
import { slotIconName, slotTint } from '@/lib/chain-icons';
import { groupThousands, shortId } from '@/lib/format';
import { publicMode } from '@/lib/mode';
import { chainWithdrawalsPath } from '@/lib/nav';
import { keys, useBinaries, useSlots } from '@/lib/queries';
import { useBitwindowdClient, useClient, useDrivechaindTransport } from '@/lib/rpc';
import {
  abandonedTitle,
  abandonedWarning,
  attackTitle,
  attackWarning,
  type BundleVerdict,
  bundleVerdict,
  judgedBundles,
  sameWithdrawalHash,
  sortWithdrawals,
  txidOrder,
  type WithdrawalRow,
  withdrawalRow,
} from '@/lib/sidechain-admin';
import { useMoney } from '@/lib/unit';
import { slotLabel } from '@/lib/withdrawal-admin';

/** The withdrawal bundles of one slot, as the mainchain saw them. */
export function useBundles(slot: number) {
  const drivechain = useBitwindowdClient(DrivechainService);
  return useQuery({
    queryKey: keys.bundles(slot),
    queryFn: async () => (await drivechain.listWithdrawals({ sidechainId: slot })).bundles,
    refetchInterval: 10_000,
  });
}

/** The mainchain votes of each pending bundle of one slot, by M6ID, and the votes a bundle needs. */
export function useBundleVotes(slot: number) {
  const validator = useClient(ValidatorService);
  return useQuery({
    queryKey: keys.bundleVotes(slot),
    queryFn: async () => {
      const [proposals, info] = await Promise.all([
        validator.getWithdrawalBundleProposals({ sidechainId: slot }),
        validator.getChainInfo({}),
      ]);
      const votes = new Map<string, number>();
      for (const p of proposals.proposals) {
        if (p.m6id?.hex !== undefined && p.voteCount !== undefined) {
          votes.set(p.m6id.hex.toLowerCase(), p.voteCount);
        }
      }
      return { votes, threshold: info.bip300Constants?.withdrawalBundleInclusionThreshold ?? 0 };
    },
    enabled: !publicMode,
    refetchInterval: 5_000,
  });
}

/** What the running node of the chain in slot says of each bundle in votes, by M6ID in the enforcer's order. */
export function useBundleVerdicts(slot: number, votes: Map<string, number> | null) {
  const transport = useDrivechaindTransport();
  const name = useRunningChain(slot);
  const callRaw = name === null ? undefined : buildChainApi(name, transport)?.callRaw;
  const ids = [...(votes?.keys() ?? [])].sort();
  return useQuery({
    queryKey: [...keys.bundleVotes(slot), 'verdicts', name, ids],
    queryFn:
      callRaw && ids.length > 0
        ? async () => {
            const out = new Map<string, BundleVerdict>();
            await Promise.all(
              ids.map(async (id) => {
                const verdict = bundleVerdict(await callRaw('get_withdrawal_bundle', JSON.stringify([txidOrder(id)])));
                if (verdict) {
                  out.set(id, verdict);
                }
              }),
            );
            return out;
          }
        : skipToken,
    refetchInterval: 5_000,
  });
}

/** The votes of [m6id] in either byte order, or null when the mainchain does not vote on it. */
export function votesOf(votes: Map<string, number>, m6id: string): number | null {
  const id = m6id.toLowerCase();
  const direct = votes.get(id);
  if (direct !== undefined) {
    return direct;
  }
  return /^[0-9a-f]{64}$/.test(id) ? (votes.get(txidOrder(id)) ?? null) : null;
}

/** Why the mainchain alone cannot judge a withdrawal. */
export const withdrawalsHelp =
  'Without a node of the sidechain, the mainchain cannot see the amounts, destinations or validity of a ' +
  'withdrawal. Until a bundle gathers enough ACKs, it is not even known to be valid on the mainchain.';

/** "1 506 of 6 048", or null while the votes or the threshold are not known. */
export function ackCount(votes: number | null, threshold: number): string | null {
  return votes === null || threshold <= 0 ? null : `${groupThousands(votes)} of ${groupThousands(threshold)}`;
}

const pending = (row: WithdrawalRow) => row.bundle.status === 'pending';

/** The ACKs of row while it is pending. */
function acks(row: WithdrawalRow, votes: number | null, threshold: number): string | null {
  return pending(row) ? ackCount(votes, threshold) : null;
}

function blocks(row: WithdrawalRow, count: number): string {
  return pending(row) ? groupThousands(count) : '-';
}

function statusIcon(row: WithdrawalRow): ModernIconName {
  switch (row.bundle.status) {
    case 'pending':
      return 'clock';
    case 'failed':
      return 'x';
    default:
      return 'check';
  }
}

/** The name of the running node of the chain in slot, or null. */
export function useRunningChain(slot: number): string | null {
  return useBinaries().data?.find((b) => b.slot === slot && b.connected)?.name ?? null;
}

/** The vote page when ack, and the next bundle on the chain's own page while its node runs. */
function BundleButtons({ slot, ack, onAck }: { slot: number; ack: boolean; onAck: () => void }) {
  const router = useAppRouter();
  const chain = useRunningChain(slot);
  if (!ack && chain === null) {
    return null;
  }
  return (
    <div className="flex flex-col gap-2">
      {ack && <Button label="ACK Withdrawals" onClick={onAck} />}
      {chain !== null && (
        <Button label="Next Bundle" secondary onClick={() => router.push(chainWithdrawalsPath(chain, 'next'))} />
      )}
    </div>
  );
}

function SlotIcon({ slot }: { slot: number }) {
  return <IconCircle icon={slotIconName(slot)} className={slotTint(slot)} />;
}

type Warning = 'Attack' | 'Dropped';

/** The bundles of slot with their votes and the verdicts of its node, pending first, then the newest. */
export function useBundleRows(slot: number) {
  const money = useMoney();
  const bundles = useBundles(slot);
  const votes = useBundleVotes(slot);
  const known = votes.data && !votes.error ? votes.data : null;
  const verdicts = useBundleVerdicts(slot, known?.votes ?? null);
  const threshold = known?.threshold ?? 0;
  const votesFor = (m6id: string) => (known ? votesOf(known.votes, m6id) : null);
  const judged = verdicts.data ?? new Map<string, BundleVerdict>();
  const attacks = judgedBundles(judged, known?.votes ?? new Map(), 'attack');
  const abandoned = judgedBundles(judged, known?.votes ?? new Map(), 'abandoned');
  const real = judgedBundles(judged, known?.votes ?? new Map(), 'real');
  const unjudged = [...(known?.votes.keys() ?? [])].some((id) => !judged.has(id));
  const isAttack = (m6id: string) => attacks.some((id) => sameWithdrawalHash(id, m6id));
  const isAbandoned = (m6id: string) => abandoned.some((id) => sameWithdrawalHash(id, m6id));
  const rows = sortWithdrawals(bundles.data ?? []).map((bundle) =>
    withdrawalRow(bundle, votesFor(bundle.m6id), threshold, money.coin),
  );
  /** The word for a pending row that nobody must ACK, or null. */
  const warningOf = (row: WithdrawalRow): Warning | null =>
    !pending(row) ? null : isAttack(row.bundle.m6id) ? 'Attack' : isAbandoned(row.bundle.m6id) ? 'Dropped' : null;
  const failed = bundles.error ?? votes.error ?? verdicts.error;
  return {
    rows,
    votesFor,
    threshold,
    attacks,
    abandoned,
    real,
    unjudged,
    isAttack,
    isAbandoned,
    warningOf,
    loading: bundles.isPending,
    error: failed ? errorText(failed) : null,
  };
}

/** Bundles that the mainchain votes on and that nobody must ACK. */
function WarningCard({ title, text, ids, onOpen }: { title: string; text: string; ids: string[]; onOpen: (m6id: string) => void }) {
  return (
    <div role="alert" className="mt-2 flex flex-col items-start gap-2 rounded-[16px] bg-negative/10 p-4">
      <p className="line-clamp-3 text-[16px] leading-[1.25] font-semibold text-negative">{title}</p>
      <p className="line-clamp-5 text-[14px] leading-[1.25]">{text}</p>
      {ids.map((id) => (
        <TextLink key={id} label={`${shortId(id)} ›`} onClick={() => onOpen(id)} />
      ))}
    </div>
  );
}

/** The withdrawal bundles of one sidechain, with their votes. slot null shows the first active sidechain. */
export function BundlesPanel({
  slot,
  onSlot,
  onClose,
  onAck,
  highlight,
}: {
  slot: number | null;
  onSlot: (slot: number) => void;
  onClose: () => void;
  onAck: (slot: number) => void;
  highlight?: string | null;
}) {
  const slots = useSlots();
  const active = [...(slots.data ?? new Map<number, ListSidechainsResponse_Sidechain>()).values()].sort(
    (a, b) => a.slot - b.slot,
  );
  const shown = slot ?? active[0]?.slot ?? null;
  const [open, setOpen] = useState<{ slot: number | null; m6id: string } | null>(
    highlight ? { slot, m6id: highlight } : null,
  );
  if (shown === null) {
    return (
      <Panel title="Withdrawal Explorer" onClose={onClose}>
        <CardError error={slots.error ? errorText(slots.error) : null} />
        {!slots.error && <Empty>{slots.isPending ? 'Reading the sidechain slots...' : 'No sidechains are active yet'}</Empty>}
      </Panel>
    );
  }
  const name = (s: number) => slotLabel(s, slots.data?.get(s)?.title);
  if (open && open.slot === slot) {
    return (
      <BundlePanel
        slot={shown}
        name={name(shown)}
        m6id={open.m6id}
        onBack={() => setOpen(null)}
        onAck={() => onAck(shown)}
      />
    );
  }
  return (
    <BundleList
      slot={shown}
      name={name(shown)}
      chains={active.map((c) => ({ slot: c.slot, name: name(c.slot) }))}
      onSlot={(next) => {
        setOpen(null);
        onSlot(next);
      }}
      onOpen={(m6id) => setOpen({ slot, m6id })}
      onClose={onClose}
      onAck={() => onAck(shown)}
    />
  );
}

function BundleList({
  slot,
  name,
  chains,
  onSlot,
  onOpen,
  onClose,
  onAck,
}: {
  slot: number;
  name: string;
  chains: { slot: number; name: string }[];
  onSlot: (slot: number) => void;
  onOpen: (m6id: string) => void;
  onClose: () => void;
  onAck: () => void;
}) {
  const { rows, votesFor, threshold, attacks, abandoned, warningOf, loading, error } = useBundleRows(slot);
  return (
    <Panel
      title="Withdrawal Explorer"
      onClose={onClose}
      footer={<BundleButtons slot={slot} ack={rows.length > 0} onAck={onAck} />}
    >
      <Menu
        align="left"
        items={chains.map((c) => ({ label: c.name, checked: c.slot === slot, onSelect: () => onSlot(c.slot) }))}
        trigger={(toggle) => (
          <Row leading={<SlotIcon slot={slot} />} title={name} subtitle="Withdrawal bundles" onClick={toggle} />
        )}
      />
      {attacks.length > 0 && <WarningCard title={attackTitle(attacks.length)} text={attackWarning} ids={attacks} onOpen={onOpen} />}
      {abandoned.length > 0 && (
        <WarningCard title={abandonedTitle(abandoned.length)} text={abandonedWarning} ids={abandoned} onOpen={onOpen} />
      )}
      <div className="h-2" />
      {loading ? (
        <SkeletonRows label="Loading withdrawal bundles" />
      ) : (
        rows.length === 0 && !error && <Empty>{`No withdrawal bundles for ${name} yet.`}</Empty>
      )}
      {rows.length > 0 && (
        <ul aria-label="Withdrawal bundles" className="flex flex-col">
          {rows.map((row) => {
            const ack = acks(row, votesFor(row.bundle.m6id), threshold);
            const warning = warningOf(row);
            return (
              <li key={row.bundle.m6id}>
                <Row
                  leading={warning ? <IconCircle icon="triangleAlert" className="text-negative" /> : undefined}
                  icon={statusIcon(row)}
                  accent={pending(row)}
                  title={warning ?? row.status}
                  titleClassName={warning ? 'text-negative' : undefined}
                  subtitle={`${shortId(txidOrder(row.bundle.m6id))} · block ${groupThousands(row.bundle.blockHeight)}`}
                  trailing={ack === null ? undefined : <Amount value={ack} detail="ACKs" />}
                  onClick={() => onOpen(row.bundle.m6id)}
                />
              </li>
            );
          })}
        </ul>
      )}
      <CardError error={error} />
      <p className="pt-3 text-[14px] leading-[1.25] text-ink-2">{withdrawalsHelp}</p>
    </Panel>
  );
}

/** One bundle, with every field that the mainchain gives. */
function BundlePanel({
  slot,
  name,
  m6id,
  onBack,
  onAck,
}: {
  slot: number;
  name: string;
  m6id: string;
  onBack: () => void;
  onAck: () => void;
}) {
  const { rows, votesFor, threshold, isAttack, isAbandoned, warningOf, error } = useBundleRows(slot);
  const row = rows.find((r) => sameWithdrawalHash(r.bundle.m6id, m6id));
  const attack = isAttack(m6id);
  const abandoned = isAbandoned(m6id);
  const hash = row ? txidOrder(row.bundle.m6id) : m6id;
  const votes = votesFor(m6id);
  const count = ackCount(votes, threshold);
  return (
    <Panel
      title="Withdrawal Bundle"
      onClose={onBack}
      onBack={onBack}
      footer={<BundleButtons slot={slot} ack onAck={onAck} />}
    >
      <Row leading={<SlotIcon slot={slot} />} title={name} subtitle={`Slot ${slot}`} onClick={null} dim={false} trailing={null} />
      <div className="h-2" />
      <ValueRow label="Withdrawal Hash" value={hash} onClick={() => void copyText(hash)} />
      {row ? (
        <>
          <ValueRow label="Status" value={warningOf(row) ?? row.status} />
          <ValueRow label="Block" value={groupThousands(row.bundle.blockHeight)} />
          <ValueRow label="Age" value={blocks(row, row.bundle.age)} />
          <ValueRow label="Max Age" value={blocks(row, row.bundle.maxAge)} />
          <ValueRow label="ACKs" value={acks(row, votes, threshold) ?? '-'} />
          <ValueRow label="Approved" value={pending(row) && votes === threshold ? 'No' : row.approved} />
          <ValueRow label="Paid Out" value={row.paidOut} />
        </>
      ) : (
        <>
          {attack && <ValueRow label="Status" value={`ATTACK: not built by ${name}`} />}
          {abandoned && <ValueRow label="Status" value={`DROPPED by ${name}`} />}
          {count !== null && <ValueRow label="ACKs" value={count} />}
        </>
      )}
      {(attack || abandoned) && (
        <p className="line-clamp-5 pt-3 text-[14px] leading-[1.25] text-negative">{attack ? attackWarning : abandonedWarning}</p>
      )}
      <CardError error={error} />
    </Panel>
  );
}
