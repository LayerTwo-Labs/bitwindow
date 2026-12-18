'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRouter, useSearchParams } from 'next/navigation';
import { useState } from 'react';
import { ArrowUpIcon, CaretDownIcon, MinusIcon, WarningIcon } from '@/components/icons';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { useSlots } from '@/components/sidechains';
import { useBundles } from '@/components/sidechain-withdrawals';
import { Button, Card, InlineError, Menu, RowMenu, StatusDot, copyText, cx } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import type { WithdrawalBundle } from '@/gen/drivechain/v1/drivechain_pb';
import { type M4HistoryEntry, M4Service, type VotePolicy } from '@/gen/m4/v1/m4_pb';
import type { Tone } from '@/lib/l1';
import { usePhone } from '@/lib/phone';
import { keys, useNetwork } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import { bundleTone, txidOrder, voteLabel, votePolicies } from '@/lib/sidechain-admin';
import { sidechainsOnNetwork } from '@/lib/sidechains';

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

/** Sidechain Withdrawal Admin: the default vote, and the bundles and vote history of one sidechain. */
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
    <Card className="flex shrink-0 flex-col gap-4 p-4">
      <div>
        <h2 className="text-[16px] font-semibold">Sidechain Withdrawal Admin</h2>
        <p className="text-[13px] text-ink-2">Not available on this network</p>
      </div>
      <h3 className="text-[20px] font-semibold">Unlock M4 Features with BIP300</h3>
      <p className="text-[13px] text-ink-2">
        The Sidechain Withdrawal Admin (M4 Explorer) is only available on Drivechain-enabled networks (eCash and Signet).
        These networks implement BIP300, which enables trustless two-way pegged sidechains.
      </p>
      <h3 className="text-[15px] font-semibold">What is M4?</h3>
      <p className="text-[13px] text-ink-2">
        M4 is the mechanism for handling sidechain withdrawals in BIP300. As a miner or node operator, you can vote on
        withdrawal bundles and help secure the sidechain-to-mainchain peg.
      </p>
      <h3 className="text-[15px] font-semibold">How to Enable</h3>
      <p className="text-[13px] whitespace-pre-line text-ink-2">
        {
          '1. Go to Settings\n2. Switch to "eCash" or "Signet" network\n3. Restart BitWindow\n4. Return here to manage sidechain withdrawals'
        }
      </p>
    </Card>
  );
}

function WithdrawalAdmin() {
  const params = useSearchParams();
  const router = useRouter();
  const phone = usePhone();
  const slots = useSlots();
  const votes = useVotes();
  const [change, setChange] = useState<VoteChange | null>(null);
  const picked = params.get('slot');
  const selected = picked !== null && /^\d+$/.test(picked) ? Number(picked) : null;
  const active = [...(slots.data?.values() ?? [])].sort((a, b) => a.slot - b.slot);
  const select = (slot: number | null) =>
    router.replace(slot === null ? '/sidechains/withdrawal-admin' : `/sidechains/withdrawal-admin?slot=${slot}`);
  const policy = votePolicies.find((p) => p.value === votes.data?.policy);

  return (
    <>
      <Card className="flex shrink-0 flex-wrap items-center gap-3 px-4 py-3">
        <h2 className="w-full text-[16px] font-semibold sm:w-auto sm:flex-1">Sidechain Withdrawal Admin</h2>
        <span className="text-[13px]">Default vote for all sidechains</span>
        <Menu
          items={votePolicies.map((p) => ({
            label: p.label,
            checked: p.value === votes.data?.policy,
            onSelect: () => {
              if (p.value !== votes.data?.policy) {
                setChange({ kind: 'policy', policy: p.value });
              }
            },
          }))}
          trigger={(toggle) => (
            <button
              type="button"
              aria-label="Default vote"
              onClick={toggle}
              className="flex h-8 items-center gap-1.5 rounded-control bg-sunken px-[10px] text-[13px] font-semibold"
            >
              {policy?.label ?? '…'}
              <CaretDownIcon size={12} className="text-ink-2" />
            </button>
          )}
        />
      </Card>
      <InlineError>{votes.error ? errorText(votes.error) : null}</InlineError>
      <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
        <Card className={cx('flex min-h-0 w-full shrink-0 flex-col overflow-hidden md:w-[320px]', phone && 'max-h-[240px]')}>
          <h2 className="px-4 pt-[14px] pb-[10px] text-[16px] font-semibold">Active Sidechains</h2>
          <div role="table" aria-label="Active sidechains" className="flex min-h-0 flex-1 flex-col overflow-y-auto pb-2">
            <div role="row" className="grid h-[30px] shrink-0 grid-cols-[44px_minmax(0,1fr)] items-center border-b border-sunken px-4 text-[12px] text-ink-2">
              <span>#</span>
              <span>Name</span>
            </div>
            {slots.error && (
              <div className="px-4 py-3">
                <InlineError>{errorText(slots.error)}</InlineError>
              </div>
            )}
            {slots.isPending && <div className="px-4 py-3 text-[13px] text-ink-2">Loading</div>}
            {slots.isSuccess && active.length === 0 && (
              <div className="px-4 py-3 text-[13px] text-ink-2">No active sidechains</div>
            )}
            {active.map((s) => (
              <button
                key={s.slot}
                type="button"
                role="row"
                aria-selected={s.slot === selected}
                onClick={() => select(s.slot === selected ? null : s.slot)}
                className={cx(
                  'grid h-11 shrink-0 grid-cols-[44px_minmax(0,1fr)] items-center px-4 text-left text-[13px] md:h-8',
                  s.slot === selected ? 'bg-sunken' : 'hover:bg-canvas',
                )}
              >
                <span>{s.slot}</span>
                <span className="truncate">{s.title || `Sidechain ${s.slot}`}</span>
              </button>
            ))}
          </div>
        </Card>
        <div className="flex min-h-0 min-w-0 flex-1 flex-col gap-3">
          {selected === null ? (
            <Card className="flex flex-1 items-center justify-center p-4">
              <span className="text-[13px] text-ink-2">Select a sidechain from the list</span>
            </Card>
          ) : (
            <SlotVotes
              slot={selected}
              upvote={votes.data?.upvotes.find((u) => u.sidechainSlot === selected)?.m6id}
              onUpvote={(m6id) => setChange({ kind: 'upvote', slot: selected, m6id })}
            />
          )}
        </div>
      </div>
      {change && <VoteDialog change={change} onClose={() => setChange(null)} />}
    </>
  );
}

function SlotVotes({
  slot,
  upvote,
  onUpvote,
}: {
  slot: number;
  upvote: string | undefined;
  onUpvote: (m6id: string | undefined) => void;
}) {
  const bundles = useBundles(slot);
  const history = useM4History();
  const [copied, setCopied] = useState<string | null>(null);
  const sorted = [...(bundles.data ?? [])].sort((a, b) => b.blockHeight - a.blockHeight);
  const error = bundles.error ?? history.error;
  if (error) {
    return (
      <Card className="flex flex-1 items-center justify-center p-4">
        <span className="text-[15px]">Error: {errorText(error)}</span>
      </Card>
    );
  }
  if (bundles.isPending || history.isPending) {
    return (
      <Card className="flex flex-1 items-center justify-center p-4">
        <span className="text-[13px] text-ink-2">Loading</span>
      </Card>
    );
  }
  return (
    <>
      <Card className="flex min-h-[200px] flex-[3] flex-col overflow-hidden">
        <div className="px-4 pt-[14px] pb-[10px]">
          <h2 className="text-[16px] font-semibold">Pending Withdrawals</h2>
          <p className="text-[13px] text-ink-2">Withdrawal bundles waiting for votes</p>
        </div>
        <div role="table" aria-label="Pending withdrawals" className="flex min-h-0 flex-1 flex-col overflow-auto px-2 pb-2">
          {sorted.length === 0 ? (
            <div className="m-auto py-6 text-[13px] text-ink-2">No withdrawal bundles pending</div>
          ) : (
            sorted.map((bundle) => (
              <BundleRow
                key={bundle.m6id}
                bundle={bundle}
                upvoted={upvote === bundle.m6id}
                copied={copied === bundle.m6id}
                onCopy={() => {
                  void copyText(txidOrder(bundle.m6id)).then(() => setCopied(bundle.m6id));
                }}
                onUpvote={() => onUpvote(upvote === bundle.m6id ? undefined : bundle.m6id)}
              />
            ))
          )}
        </div>
      </Card>
      <Card className="flex min-h-[200px] flex-[2] flex-col overflow-hidden">
        <div className="px-4 pt-[14px] pb-[10px]">
          <h2 className="text-[16px] font-semibold">Vote History</h2>
          <p className="text-[13px] text-ink-2">Recent blocks showing withdrawal bundle votes</p>
        </div>
        <div className="flex min-h-0 flex-1 flex-col overflow-auto px-2 pb-2">
          {(history.data ?? []).length === 0 ? (
            <div className="m-auto py-6 text-[13px] text-ink-2">No vote history available</div>
          ) : (
            history.data?.map((entry) => <HistoryEntry key={entry.blockHash} entry={entry} slot={slot} />)
          )}
        </div>
      </Card>
    </>
  );
}

function BundleRow({
  bundle,
  upvoted,
  copied,
  onCopy,
  onUpvote,
}: {
  bundle: WithdrawalBundle;
  upvoted: boolean;
  copied: boolean;
  onCopy: () => void;
  onUpvote: () => void;
}) {
  const pending = bundle.status.toLowerCase() === 'pending';
  return (
    <div
      role="row"
      tabIndex={0}
      onClick={onCopy}
      onKeyDown={(e) => {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault();
          onCopy();
        }
      }}
      className="flex shrink-0 cursor-pointer flex-wrap items-center gap-x-3 gap-y-1 border-b border-sunken px-2 py-2 outline-none hover:bg-canvas focus-visible:bg-canvas"
    >
      <div className="flex min-w-0 basis-full flex-col sm:basis-auto sm:flex-1">
        <span className="truncate font-mono text-[13px]">{txidOrder(bundle.m6id).slice(0, 24)}...</span>
        <span className="text-[12px] text-ink-2">
          {copied ? 'Copied M6 Bundle Hash' : pending ? `Age: ${bundle.age} / ${bundle.maxAge}` : `Block ${bundle.blockHeight}`}
        </span>
      </div>
      {pending && <span className="text-[13px] text-ink-2 sm:w-[140px]">Blocks left: {bundle.blocksLeft}</span>}
      <span className="flex items-center gap-2 text-[13px] sm:w-[110px]">
        <StatusDot tone={bundleTone(bundle.status)} />
        {bundle.status.toUpperCase()}
      </span>
      <span className="flex items-center gap-2 text-[13px] sm:w-[100px]">
        {upvoted && (
          <>
            <StatusDot tone="success" />
            Upvoted
          </>
        )}
      </span>
      <span className="ml-auto w-7 sm:ml-0">
        {pending && <RowMenu label="Bundle menu" items={[{ label: upvoted ? 'Upvoted' : 'Upvote', onSelect: onUpvote }]} />}
      </span>
    </div>
  );
}

function HistoryEntry({ entry, slot }: { entry: M4HistoryEntry; slot: number }) {
  const [open, setOpen] = useState(false);
  const votes = entry.votes.filter((v) => v.sidechainSlot === slot);
  return (
    <div className="border-b border-sunken">
      <button
        type="button"
        aria-expanded={open}
        onClick={() => setOpen(!open)}
        className="flex w-full flex-col items-start px-2 py-2 text-left hover:bg-canvas"
      >
        <span className="text-[13px]">Block #{entry.blockHeight}</span>
        <span className="text-[12px] text-ink-2">
          {votes.length === 0 ? 'No votes for this sidechain' : `${votes.length} vote(s)`}
        </span>
      </button>
      {open &&
        (votes.length === 0 ? (
          <div className="p-4 text-[12px] text-ink-2">No withdrawal votes recorded in this block</div>
        ) : (
          votes.map((vote, i) => {
            const { label, tone } = voteLabel(vote.voteType);
            const look = voteLook(tone);
            const hash = vote.bundleHash;
            return (
              <div key={`${vote.voteType}:${hash ?? i}`} className="flex items-center gap-3 px-4 py-1">
                <span className={cx('flex shrink-0 rounded-control p-2', look.color, look.box)}>
                  <look.Icon size={16} />
                </span>
                <div className="flex min-w-0 flex-col">
                  <span className={cx('text-[13px]', look.color)}>{label}</span>
                  {hash !== undefined && (
                    <span className="truncate text-[12px] text-ink-2">
                      Bundle: {hash.length > 16 ? `${hash.slice(0, 16)}...` : hash}
                    </span>
                  )}
                </div>
              </div>
            );
          })
        ))}
    </div>
  );
}

const voteLooks = {
  success: { Icon: ArrowUpIcon, color: 'text-positive', box: 'bg-positive/10' },
  error: { Icon: WarningIcon, color: 'text-negative', box: 'bg-negative/10' },
  neutral: { Icon: MinusIcon, color: 'text-ink-2', box: 'bg-ink-2/10' },
};

function voteLook(tone: Tone) {
  return tone === 'success' || tone === 'error' ? voteLooks[tone] : voteLooks.neutral;
}

/** Sends one vote change with the wallet password. */
function VoteDialog({ change, onClose }: { change: VoteChange; onClose: () => void }) {
  const m4 = useBitwindowdClient(M4Service);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('vote-password', true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const title =
    change.kind === 'policy'
      ? `Default vote: ${votePolicies.find((p) => p.value === change.policy)?.label}`
      : change.m6id === undefined
        ? 'Remove the upvote'
        : 'Upvote';
  const submit = async () => {
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      if (change.kind === 'policy') {
        await m4.setVotePolicy({ policy: change.policy }, options);
      } else {
        await m4.setBundleUpvote({ sidechainSlot: change.slot, m6id: change.m6id }, options);
      }
      await queryClient.invalidateQueries({ queryKey: keys.votes });
      onClose();
    } catch (err) {
      setError(
        change.kind === 'policy'
          ? `Could not set the default vote: ${errorText(err)}`
          : `Could not set the upvote: ${errorText(err)}`,
      );
      setBusy(false);
    }
  };
  return (
    <Dialog
      title={title}
      subtitle={change.kind === 'upvote' && change.m6id !== undefined ? txidOrder(change.m6id) : undefined}
      onClose={onClose}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[420px] [&_p]:break-all"
    >
      {walletPassword.field}
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} className="w-full">
        {change.kind === 'policy' ? 'Set' : change.m6id === undefined ? 'Remove' : 'Upvote'}
      </Button>
    </Dialog>
  );
}
