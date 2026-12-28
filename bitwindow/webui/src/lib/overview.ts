import type { Block, RecentTransaction } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { type DrivechainEvent, DrivechainEventKind } from '@/gen/drivechain/v1/drivechain_pb';
import type { BinaryStatusMsg, ChainSync } from '@/gen/orchestrator/v1/orchestrator_pb';
import { groupThousands, shortId } from '@/lib/format';
import type { Tone } from '@/lib/l1';

export type ChainActivity = { kind: 'block'; block: Block } | { kind: 'tx'; tx: RecentTransaction };

export function activityId(row: ChainActivity): string {
  return row.kind === 'block' ? `block:${row.block.hash}` : `tx:${row.tx.txid}`;
}

export function activityHash(row: ChainActivity): string {
  return row.kind === 'block' ? row.block.hash : row.tx.txid;
}

export function activityTime(row: ChainActivity): Date {
  const time = row.kind === 'block' ? row.block.blockTime : row.tx.time;
  return new Date(Number(time?.seconds ?? 0n) * 1000);
}

/** A mempool transaction is above each block. */
function height(row: ChainActivity): number {
  if (row.kind === 'block') {
    return row.block.height;
  }
  return row.tx.confirmedInBlock === undefined || row.tx.confirmedInBlock === 0 ? 2 ** 32 : row.tx.confirmedInBlock;
}

/** Mempool transactions first, then each block from the tip down, above the transactions it confirms. */
export function chainActivity(blocks: Block[], txs: RecentTransaction[]): ChainActivity[] {
  const rows: ChainActivity[] = [
    ...blocks.map((block) => ({ kind: 'block' as const, block })),
    ...txs.map((tx) => ({ kind: 'tx' as const, tx })),
  ];
  return rows
    .map((row, index) => ({ row, index }))
    .sort((a, b) => {
      const byHeight = height(b.row) - height(a.row);
      if (byHeight !== 0) {
        return byHeight;
      }
      const byKind = (a.row.kind === 'block' ? 0 : 1) - (b.row.kind === 'block' ? 0 : 1);
      return byKind !== 0 ? byKind : a.index - b.index;
    })
    .map(({ row }) => row);
}

/** The first and last 8 characters of hash. */
export function shortHash(hash: string): string {
  return hash.length <= 19 ? hash : `${hash.slice(0, 8)}...${hash.slice(-8)}`;
}

/** The fee of a transaction as a rate, or in sats when its size is unknown. */
export function feeText(tx: RecentTransaction): string {
  const sats = Number(tx.feeSats);
  if (tx.virtualSize === 0) {
    return `${sats} ${sats === 1 ? 'sat' : 'sats'}`;
  }
  const rate = sats / tx.virtualSize;
  return `${rate.toFixed(rate < 10 ? 1 : 0)} sat/vB`;
}

export function activityWhat(row: ChainActivity): string {
  if (row.kind === 'block') {
    return `Block ${row.block.height}`;
  }
  return row.tx.confirmedInBlock ? 'Transaction' : 'Mempool tx';
}

export function activityDetail(row: ChainActivity): string {
  if (row.kind === 'block') {
    return `${row.block.txCount} ${row.block.txCount === 1 ? 'tx' : 'txs'}`;
  }
  return feeText(row.tx);
}

export const drivechainTabs = ['Overview', 'Deposits', 'Withdrawals', 'BMM', 'Proposals'] as const;
export type DrivechainTab = (typeof drivechainTabs)[number];

const K = DrivechainEventKind;

export function drivechainEventTab(kind: DrivechainEventKind): DrivechainTab {
  switch (kind) {
    case K.DEPOSIT:
      return 'Deposits';
    case K.WITHDRAWAL_PROPOSED:
    case K.WITHDRAWAL_VOTE:
    case K.WITHDRAWAL_PAID:
    case K.WITHDRAWAL_FAILED:
      return 'Withdrawals';
    case K.BMM_BLOCK:
      return 'BMM';
    default:
      return 'Proposals';
  }
}

export function drivechainEventsOf(events: DrivechainEvent[], tab: DrivechainTab): DrivechainEvent[] {
  return tab === 'Overview' ? events : events.filter((e) => drivechainEventTab(e.kind) === tab);
}

export function drivechainEventTitle(kind: DrivechainEventKind): string {
  switch (kind) {
    case K.DEPOSIT:
      return 'Deposit';
    case K.WITHDRAWAL_PROPOSED:
      return 'Withdrawal proposed';
    case K.WITHDRAWAL_VOTE:
      return 'Withdrawal vote';
    case K.WITHDRAWAL_PAID:
      return 'Withdrawal paid';
    case K.WITHDRAWAL_FAILED:
      return 'Withdrawal failed';
    case K.BMM_BLOCK:
      return 'BMM block';
    case K.SIDECHAIN_PROPOSAL:
      return 'Sidechain proposal';
    case K.SIDECHAIN_ACTIVATED:
      return 'Sidechain activated';
    default:
      return 'Event';
  }
}

/** "1 412 / 13 150 acks". */
export function drivechainAcks(e: DrivechainEvent): string {
  return `${groupThousands(e.acks)} / ${groupThousands(e.ackThreshold)} acks`;
}

type Money = (sats: bigint) => string;

export function drivechainAmount(e: DrivechainEvent, money: Money): string | null {
  return e.amountSatoshi === 0n ? null : money(e.amountSatoshi);
}

export function drivechainBmmFee(e: DrivechainEvent, money: Money): string | null {
  return e.bmmFeeSats === undefined ? null : money(e.bmmFeeSats);
}

function blocks(n: number): string {
  return `${groupThousands(n)} ${n === 1 ? 'block' : 'blocks'}`;
}

function payouts(e: DrivechainEvent): string {
  return `${e.payoutCount} ${e.payoutCount === 1 ? 'payout' : 'payouts'}`;
}

/** The main figure of an event and the rest of its detail, for a row of two lines. */
export function drivechainEventLines(e: DrivechainEvent, money: Money): [string, string | null] {
  const bundle = `Bundle ${shortId(e.m6id)}`;
  switch (e.kind) {
    case K.DEPOSIT:
      return [drivechainAmount(e, money) ?? '—', e.address ? shortId(e.address) : null];
    case K.WITHDRAWAL_PROPOSED:
    case K.WITHDRAWAL_FAILED:
      return [bundle, null];
    case K.WITHDRAWAL_VOTE:
      return [drivechainAcks(e), `${blocks(e.blocksLeft)} left · ${bundle}`];
    case K.WITHDRAWAL_PAID: {
      const amount = drivechainAmount(e, money);
      return amount ? [amount, `${payouts(e)} · ${bundle}`] : [bundle, payouts(e)];
    }
    case K.BMM_BLOCK: {
      const fee = drivechainBmmFee(e, money);
      return fee ? [fee, `fee · h* ${shortId(e.bmmCommitment)}`] : [`h* ${shortId(e.bmmCommitment)}`, null];
    }
    case K.SIDECHAIN_PROPOSAL:
      return [`${e.title} · slot ${e.slot}`, `${drivechainAcks(e)} · ${blocks(e.age)} old`];
    case K.SIDECHAIN_ACTIVATED:
      return [`${e.title} · slot ${e.slot}`, null];
    default:
      return ['', null];
  }
}

export function drivechainEventStatus(e: DrivechainEvent): [string, Tone] {
  switch (e.kind) {
    case K.DEPOSIT:
      return [`Deposited · block ${e.blockHeight}`, 'success'];
    case K.WITHDRAWAL_PROPOSED:
      return [`Proposed · block ${e.blockHeight}`, 'info'];
    case K.WITHDRAWAL_VOTE:
    case K.SIDECHAIN_PROPOSAL:
      return [drivechainAcks(e), 'warning'];
    case K.WITHDRAWAL_PAID:
      return [`Paid · block ${e.blockHeight}`, 'success'];
    case K.WITHDRAWAL_FAILED:
      return [`Failed · block ${e.blockHeight}`, 'error'];
    case K.BMM_BLOCK:
      return [`BMM · block ${e.blockHeight}`, 'info'];
    case K.SIDECHAIN_ACTIVATED:
      return [`Active · block ${e.blockHeight}`, 'success'];
    default:
      return ['', 'neutral'];
  }
}

export function drivechainEventId(e: DrivechainEvent): string {
  return `${e.kind}:${e.slot}:${e.blockHeight}:${e.m6id}:${e.txid}:${e.bmmCommitment}`;
}

export function drivechainEmptyText(tab: DrivechainTab): string {
  return `No ${tab === 'Overview' ? 'drivechain events' : tab} in the last blocks`;
}

export type SoftFork = {
  name: string;
  bips: string;
  summary: string;
  rules: string[];
  binaryName: string;
  byDefault: boolean;
  comingSoon: boolean;
};

export const softForks: SoftFork[] = [
  {
    name: 'BIP300301',
    bips: 'Drivechain · BIP 300, BIP 301',
    summary: 'Sidechains: deposits, withdrawals that miners vote on, and blind merged mining.',
    rules: ['Sidechain slots', 'Deposits', 'Withdrawal bundles', 'Blind merged mining'],
    binaryName: 'bip300301_enforcer',
    byDefault: true,
    comingSoon: false,
  },
  {
    name: 'BIP360+',
    bips: 'Post-quantum and covenants · BIP 360, 347, 119, 345',
    summary: 'Post-quantum P2QH outputs, and the CAT, CTV and VAULT opcodes in Taproot leaves.',
    rules: [
      'ML-DSA-65',
      'ML-DSA-87',
      'SLH-DSA-SHA2-192s',
      'SLH-DSA-SHAKE-256s',
      'OP_CAT',
      'OP_CHECKTEMPLATEVERIFY',
      'OP_VAULT',
    ],
    binaryName: 'bip360p_enforcer',
    byDefault: false,
    comingSoon: true,
  },
];

/** True when the status detail of the fork opens the remote enforcer dialog. */
export function remoteEnforcerEditable(fork: SoftFork, full: boolean): boolean {
  return fork.name === 'BIP300301' && !full;
}

export type ForkStatus = { label: string; detail?: string; tone: Tone };

const remoteEnforcerDetail = 'Remote enforcer';

function syncStatus(sync: ChainSync, source: string | null): ForkStatus {
  if (sync.headers > sync.blocks) {
    return { label: 'Syncing', detail: `${sync.blocks} of ${sync.headers}`, tone: 'warning' };
  }
  const detail = [source, sync.blocks > 0 ? `block ${sync.blocks}` : null].filter((p) => p !== null);
  return { label: 'Enforcing', detail: detail.length ? detail.join(' · ') : undefined, tone: 'success' };
}

/** The state of the enforcer of a soft fork, from the node mode, the binaries and the enforcer sync. */
export function softForkStatus(
  fork: SoftFork,
  node: { full: boolean; remoteEnforcerAvailable: boolean },
  enforcer: BinaryStatusMsg | undefined,
  sync: ChainSync | undefined,
): ForkStatus {
  if (fork.comingSoon) {
    return { label: 'Coming soon', tone: 'neutral' };
  }
  if (!node.full) {
    if (!node.remoteEnforcerAvailable) {
      return { label: 'Off', detail: remoteEnforcerDetail, tone: 'neutral' };
    }
    if (sync?.error) {
      return { label: 'Not reachable', detail: sync.error, tone: 'error' };
    }
    if (!sync) {
      return { label: 'Connecting', detail: remoteEnforcerDetail, tone: 'warning' };
    }
    return syncStatus(sync, remoteEnforcerDetail);
  }
  if (!enforcer) {
    return { label: 'Not running', tone: 'neutral' };
  }
  if (enforcer.stopping) {
    return { label: 'Stopping', tone: 'warning' };
  }
  if (enforcer.connected) {
    return sync && !sync.error ? syncStatus(sync, null) : { label: 'Enforcing', tone: 'success' };
  }
  if (enforcer.initializing) {
    return { label: 'Starting', tone: 'warning' };
  }
  const error = enforcer.connectionError || enforcer.startupError;
  if (error) {
    return { label: 'Not running', detail: error, tone: 'error' };
  }
  return { label: 'Not running', tone: 'neutral' };
}

/** "1 506 of 6 048 votes". */
export function drivechainVotes(e: DrivechainEvent): string {
  return `${groupThousands(e.acks)} of ${groupThousands(e.ackThreshold)} votes`;
}

/** The name of the sidechain of e. A new sidechain has the name of its proposal. */
export function drivechainEventName(e: DrivechainEvent): string {
  return (e.kind === K.SIDECHAIN_PROPOSAL || e.kind === K.SIDECHAIN_ACTIVATED) && e.title !== '' ? e.title : e.sidechainName;
}

/** The value of e and the line under it, at the end of its row. amount writes sats without the unit; unit is the coin. */
export function drivechainRowValue(e: DrivechainEvent, amount: Money, unit: string): [string, string] {
  const many = `${e.payoutCount} payout${e.payoutCount === 1 ? '' : 's'}`;
  switch (e.kind) {
    case K.DEPOSIT:
      return e.amountSatoshi === 0n ? ['—', ''] : [amount(e.amountSatoshi), unit];
    case K.WITHDRAWAL_VOTE:
      return [drivechainVotes(e), `${blocks(e.blocksLeft)} left`];
    case K.WITHDRAWAL_PAID:
      return e.amountSatoshi === 0n ? [shortId(e.m6id), many] : [amount(e.amountSatoshi), `${unit} · ${many}`];
    case K.WITHDRAWAL_PROPOSED:
    case K.WITHDRAWAL_FAILED:
      return [shortId(e.m6id), 'bundle'];
    case K.BMM_BLOCK:
      return e.bmmFeeSats === undefined ? [shortId(e.bmmCommitment), 'h*'] : [amount(e.bmmFeeSats), `${unit} fee`];
    case K.SIDECHAIN_PROPOSAL:
      return [`Slot ${e.slot}`, `${blocks(e.age)} old`];
    case K.SIDECHAIN_ACTIVATED:
      return [`Slot ${e.slot}`, ''];
    default:
      return ['', ''];
  }
}

/** The large title of the receipt of e. */
export function drivechainReceiptTitle(e: DrivechainEvent, money: Money): string {
  const name = drivechainEventName(e);
  const amount = drivechainAmount(e, money);
  switch (e.kind) {
    case K.DEPOSIT:
      return `Deposit${amount === null ? '' : ` of ${amount}`}${e.address === '' ? '' : ' to'}`;
    case K.WITHDRAWAL_VOTE:
      return `${drivechainVotes(e)} for ${name}`;
    case K.WITHDRAWAL_PAID:
      return amount === null ? drivechainEventTitle(e.kind) : `Withdrawal of ${amount} paid`;
    case K.SIDECHAIN_PROPOSAL:
      return `${name} in slot ${e.slot}`;
    case K.SIDECHAIN_ACTIVATED:
      return `${name} activated in slot ${e.slot}`;
    default:
      return drivechainEventTitle(e.kind);
  }
}
