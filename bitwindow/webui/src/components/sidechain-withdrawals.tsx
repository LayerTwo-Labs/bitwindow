'use client';

import { useQuery } from '@tanstack/react-query';
import { useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { Button, DetailGroup, DetailLine, InlineError, copyText } from '@/components/ui';
import { ValidatorService } from '@/gen/cusf/mainchain/v1/validator_pb';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { formatCoin } from '@/lib/format';
import { keys } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import { sameWithdrawalHash, sortWithdrawals, txidOrder, type WithdrawalRow, withdrawalRow } from '@/lib/sidechain-admin';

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

const shortHash = (m6id: string) => {
  const hash = txidOrder(m6id);
  return `${hash.slice(0, 16)}…`;
};

const columns: Column<WithdrawalRow>[] = [
  {
    key: 'hash',
    label: 'Withdrawal hash',
    width: '160px',
    cell: (r) => <span className="font-mono text-[12px]">{shortHash(r.bundle.m6id)}</span>,
  },
  { key: 'status', label: 'Status', width: '72px', cell: (r) => r.status },
  { key: 'age', label: 'Age', width: '52px', cell: (r) => r.age },
  { key: 'maxAge', label: 'Max age', width: '60px', cell: (r) => r.maxAge },
  { key: 'acks', label: 'ACKs', width: '72px', cell: (r) => r.acks },
  { key: 'approved', label: 'Approved', width: '68px', cell: (r) => r.approved },
  { key: 'paidOut', label: 'Paid out', width: 'minmax(120px,1fr)', cell: (r) => r.paidOut },
  { key: 'block', label: 'Block', width: '64px', cell: (r) => r.bundle.blockHeight },
];

/** The withdrawal bundles of one sidechain slot, with their ACKs. */
export function SidechainWithdrawals({
  slot,
  name,
  highlight,
  onAck,
}: {
  slot: number;
  name: string;
  highlight?: string | null;
  onAck: () => void;
}) {
  const bundles = useBundles(slot);
  const votes = useBundleVotes(slot);
  const [selected, setSelected] = useState<string | null>(highlight ?? null);
  const [details, setDetails] = useState<WithdrawalRow | null>(null);
  const [help, setHelp] = useState(false);
  const rows = sortWithdrawals(bundles.data ?? []).map((bundle) =>
    withdrawalRow(
      bundle,
      votes.data && !votes.error ? votesOf(votes.data.votes, bundle.m6id) : null,
      votes.data?.threshold ?? 0,
      (sats) => formatCoin(sats),
    ),
  );
  const selectedId = selected === null ? null : (rows.find((r) => sameWithdrawalHash(r.bundle.m6id, selected))?.bundle.m6id ?? null);
  return (
    <div className="flex min-h-0 flex-1 flex-col gap-2">
      <div className="flex items-center gap-1">
        <span className="text-[12px] text-ink-2">Double-click for details</span>
        <button
          type="button"
          aria-label="Withdrawals help"
          onClick={() => setHelp(true)}
          className="flex h-7 w-7 items-center justify-center rounded-control text-[13px] font-semibold text-ink-2 hover:bg-sunken"
        >
          ?
        </button>
        <div className="flex-1" />
        <Button variant="secondary" className="h-8 px-3 text-[13px]" onClick={onAck}>
          ACK Withdrawals
        </Button>
      </div>
      <InlineError>{bundles.error ? errorText(bundles.error) : null}</InlineError>
      <div
        className="flex min-h-[200px] flex-1 flex-col overflow-hidden rounded-control border border-line"
        onDoubleClick={() => {
          const row = rows.find((r) => r.bundle.m6id === selectedId);
          if (row) {
            setDetails(row);
          }
        }}
      >
        <DataTable
          label="Withdrawal bundles"
          columns={columns}
          rows={rows}
          rowId={(r) => r.bundle.m6id}
          empty={bundles.isPending ? '' : `No withdrawal bundles for ${name} yet.`}
          selected={selectedId}
          onSelect={(r) => setSelected(r.bundle.m6id)}
          menu={(r) => [
            { label: 'Details', onSelect: () => setDetails(r) },
            { label: 'Copy withdrawal hash', onSelect: () => void copyText(txidOrder(r.bundle.m6id)) },
            { label: 'ACK withdrawals…', onSelect: onAck },
          ]}
        />
      </div>
      {help && (
        <Dialog title="Withdrawals" className="w-[480px]" onClose={() => setHelp(false)} onSubmit={() => setHelp(false)}>
          <p className="text-[13px] text-ink-2">
            Without a node of the sidechain, the mainchain cannot see the amounts, destinations or validity of a
            withdrawal. Until a bundle gathers enough ACKs, it is not even known to be valid on the mainchain.
          </p>
        </Dialog>
      )}
      {details && <WithdrawalDetails name={name} row={details} onClose={() => setDetails(null)} />}
    </div>
  );
}

function WithdrawalDetails({ name, row, onClose }: { name: string; row: WithdrawalRow; onClose: () => void }) {
  const hash = txidOrder(row.bundle.m6id);
  return (
    <Dialog title="Withdrawal bundle" subtitle={name} className="w-[640px]" onClose={onClose} onSubmit={onClose}>
      <DetailGroup>
        <DetailLine
          label="Withdrawal hash"
          title={hash}
          value={
            <button type="button" className="font-mono break-all hover:text-accent" onClick={() => void copyText(hash)}>
              {hash}
            </button>
          }
        />
        <DetailLine label="Status" value={row.status} />
        <DetailLine label="Block" value={`${row.bundle.blockHeight}`} />
        <DetailLine label="Age" value={row.age} />
        <DetailLine label="Max age" value={row.maxAge} />
        <DetailLine label="ACKs" value={row.acks} />
        <DetailLine label="Approved" value={row.approved} />
        <DetailLine label="Paid out" value={row.paidOut} />
      </DetailGroup>
    </Dialog>
  );
}
