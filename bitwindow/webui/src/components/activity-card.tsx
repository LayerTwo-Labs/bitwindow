'use client';

import { useQuery } from '@tanstack/react-query';
import { type ReactNode, useMemo } from 'react';
import { errorText } from '@/components/l1-overview';
import type { ModernIconName } from '@/components/modern/icon';
import { CardError, Empty, GroupTitle, IconCircle, Link, Row, SectionHead, SkeletonRows } from '@/components/modern/parts';
import { CoinAmount } from '@/components/modern/unit';
import { useActivity } from '@/components/sidechain-activity';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import { useBitNamesActivity } from '@/lib/bitnames-activity';
import { slotIconName, slotTint } from '@/lib/chain-icons';
import { useL1History } from '@/lib/labels';
import { pageInMode } from '@/lib/mode';
import { useBitwindowdClient } from '@/lib/rpc';
import { type ActivityEntry, entryDetail, groupEntries, l1Entries } from '@/lib/wallet-activity';
import { useWalletTransactions } from '@/lib/wallet-hooks';

/** The txids of the transactions that timestamp a file. */
function useTimestampTxids() {
  const misc = useBitwindowdClient(MiscService);
  return useQuery({
    queryKey: ['timestamps'],
    queryFn: async () => (await misc.listTimestamps({})).timestamps,
    select: (list) => new Set(list.flatMap((t) => (t.txid ? [t.txid] : []))),
    enabled: pageInMode('/timestamps'),
  });
}

/** The rows of the Activity of the L1 wallet: the wallet transactions, with notes, labels, deposits and withdrawals. */
export function useL1Activity() {
  const txs = useWalletTransactions('l1');
  const history = useL1History();
  const moves = useActivity();
  const timestamps = useTimestampTxids();
  const bitnames = useBitNamesActivity();
  const entries = useMemo(
    () => [
      ...l1Entries(
        txs.data ?? [],
        new Map((history.data ?? []).map((tx) => [tx.txid, tx])),
        moves.items,
        timestamps.data ?? new Set(),
      ),
      ...bitnames,
    ],
    [txs.data, history.data, moves.items, timestamps.data, bitnames],
  );
  const failed = txs.error ?? history.error;
  return {
    entries,
    loading: (txs.isPending || history.isPending) && !failed,
    error: failed
      ? errorText(failed)
      : history.labelsError
        ? `Could not read the notes and labels: ${errorText(history.labelsError)}`
        : moves.error,
    walletId: history.walletId,
  };
}

/** One row of an Activity list. */
function entryIcon(entry: ActivityEntry): ModernIconName {
  switch (entry.bitnames?.kind) {
    case 'claim':
      return 'atSign';
    case 'message':
      return 'messageCircle';
    case 'payment':
      return 'arrowDown';
  }
  return entry.timestamp ? 'clock' : entry.crossChain ? 'arrowRightLeft' : entry.sats > 0n ? 'arrowDown' : 'arrowUp';
}

function entryLeading(entry: ActivityEntry): ReactNode {
  if (entry.bitnames?.kind === 'claim' && entry.bitnames.state === 'lost') {
    return <IconCircle icon="x" negative />;
  }
  return entry.slot === null ? undefined : <IconCircle icon={slotIconName(entry.slot)} className={slotTint(entry.slot)} />;
}

export function ActivityRow({ entry, now, onClick }: { entry: ActivityEntry; now: Date; onClick: () => void }) {
  const muted = entry.muted ? 'text-ink-2' : undefined;
  return (
    <Row
      icon={entryIcon(entry)}
      leading={entryLeading(entry)}
      accent={entry.pending}
      title={entry.title}
      titleClassName={muted}
      subtitle={entryDetail(entry, now)}
      trailing={<CoinAmount sats={entry.sats} signed className={muted} />}
      onClick={onClick}
    />
  );
}

const maxRows = 6;

/** The last rows of the wallet, for the Home page. */
export function ActivityCard({ onOpen, onSeeAll }: { onOpen: (entry: ActivityEntry) => void; onSeeAll: () => void }) {
  const { entries, loading, error } = useL1Activity();
  const now = new Date();
  let left = maxRows;
  const groups: [string, ActivityEntry[]][] = [];
  for (const [heading, rows] of groupEntries(entries, now)) {
    if (left === 0) {
      break;
    }
    groups.push([heading, rows.slice(0, left)]);
    left -= Math.min(left, rows.length);
  }
  return (
    <section aria-label="Your Activity" className="rounded-[20px] bg-surface p-5">
      <SectionHead title="Your Activity" actions={<Link label="See All ›" onClick={onSeeAll} />} />
      <CardError error={error} />
      {loading ? (
        <SkeletonRows label="Waiting for the wallet history" />
      ) : groups.length === 0 ? (
        <Empty>No activity yet</Empty>
      ) : (
        groups.map(([heading, rows]) => (
          <div key={heading}>
            <GroupTitle>{heading}</GroupTitle>
            <ul aria-label={heading} className="flex flex-col">
              {rows.map((entry) => (
                <li key={entry.id}>
                  <ActivityRow entry={entry} now={now} onClick={() => onOpen(entry)} />
                </li>
              ))}
            </ul>
          </div>
        ))
      )}
    </section>
  );
}

/** The pending rows of the wallet, for Home on a phone. Empty while nothing waits. */
export function PendingCard({ entries, onOpen }: { entries: ActivityEntry[]; onOpen: (entry: ActivityEntry) => void }) {
  const pending = entries.filter((e) => e.pending);
  if (pending.length === 0) {
    return null;
  }
  const now = new Date();
  return (
    <section aria-label="Pending" className="flex flex-col gap-4 pt-4">
      <h2 className="pt-3 text-[18px] leading-[23px] font-medium">Pending</h2>
      <ul className="flex flex-col rounded-[20px] bg-surface px-4 py-2">
        {pending.map((entry) => (
          <li key={entry.id}>
            <ActivityRow entry={entry} now={now} onClick={() => onOpen(entry)} />
          </li>
        ))}
      </ul>
    </section>
  );
}
