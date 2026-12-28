import type { ReceiptStep } from '@/components/modern/receipt';
import { receiptTime } from '@/components/modern/receipt';
import { type DrivechainEvent, DrivechainEventKind } from '@/gen/drivechain/v1/drivechain_pb';
import { activityGroup } from '@/lib/activity';
import { formatClock, formatCoin, groupThousands, shortId } from '@/lib/format';
import { txidOrder } from '@/lib/sidechain-admin';
import { chainColor, chainOfSlot } from '@/lib/sidechains';

/** The colour of a sidechain binary as a CSS colour. Undefined for a chain with no colour. */
export function chainHexColor(name: string): string | undefined {
  return chainColor(name).icon.match(/#[0-9a-fA-F]{6}/)?.[0];
}

const monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/** "9 December", with the year when it is not the year of now. */
export function longDay(time: Date, now: Date): string {
  const day = `${time.getDate()} ${monthNames[time.getMonth()]}`;
  return time.getFullYear() === now.getFullYear() ? day : `${day} ${time.getFullYear()}`;
}

/** The clock time of today and yesterday, else the day, such as "9 December". */
export function activityTime(time: Date, now: Date): string {
  const group = activityGroup(time, now);
  return group === 'Today' || group === 'Yesterday' ? formatClock(time) : longDay(time, now);
}

/** The age of a row in its first hour, then the clock time of today, then "Yesterday", then the day. */
export function eventTime(time: Date, now: Date): string {
  const seconds = Math.max(0, Math.floor((now.getTime() - time.getTime()) / 1000));
  if (seconds < 3600) {
    const [n, unit] = seconds < 60 ? [seconds, 'second'] : [Math.floor(seconds / 60), 'minute'];
    return `${n} ${unit}${n === 1 ? '' : 's'} ago`;
  }
  const group = activityGroup(time, now);
  if (group === 'Today') {
    return formatClock(time);
  }
  return group === 'Yesterday' ? 'Yesterday' : longDay(time, now);
}

/** The time that blocks mainchain blocks take, in its largest unit. */
function blockTime(blocks: number): [number, string] {
  const minutes = blocks * 10;
  if (minutes < 120) {
    return [minutes, 'minute'];
  }
  if (minutes < 2880) {
    return [Math.round(minutes / 60), 'hour'];
  }
  if (minutes < 20160) {
    return [Math.round(minutes / 1440), 'day'];
  }
  return [Math.round(minutes / 10080), 'week'];
}

/** "In 5 weeks or more", from the votes that a bundle still needs. */
export function payoutEstimate(votes: number, threshold: number): string {
  const left = threshold + 1 - votes;
  if (left <= 0) {
    return 'In the next blocks';
  }
  const [count, unit] = blockTime(left);
  return `In ${count} ${unit}${count === 1 ? '' : 's'} or more`;
}

/** The done part of a vote that passes with more than threshold of the votes, from 0 to 1. */
export function voteProgress(votes: number, threshold: number): number | undefined {
  return threshold <= 0 ? undefined : Math.min(1, Math.max(0, votes / (threshold + 1)));
}

function blocks(count: number): string {
  return `${groupThousands(count)} block${count === 1 ? '' : 's'}`;
}

/** The time of the block of e. Null when the chain records no time. */
export function drivechainEventDate(e: DrivechainEvent): Date | null {
  return e.blockTime === 0n ? null : new Date(Number(e.blockTime) * 1000);
}

/** A key of e that no other event has. */
export function drivechainEventId(e: DrivechainEvent): string {
  return [e.kind, e.slot, e.blockHeight, e.txid, e.m6id, e.bmmCommitment].join(':');
}

/** The name of the event of kind. */
export function drivechainEventTitle(kind: DrivechainEventKind): string {
  switch (kind) {
    case DrivechainEventKind.DEPOSIT:
      return 'Deposit';
    case DrivechainEventKind.WITHDRAWAL_PROPOSED:
      return 'Withdrawal Proposed';
    case DrivechainEventKind.WITHDRAWAL_VOTE:
      return 'Withdrawal Vote';
    case DrivechainEventKind.WITHDRAWAL_PAID:
      return 'Withdrawal Paid';
    case DrivechainEventKind.WITHDRAWAL_FAILED:
      return 'Withdrawal Failed';
    case DrivechainEventKind.BMM_BLOCK:
      return 'BMM Block';
    case DrivechainEventKind.SIDECHAIN_PROPOSAL:
      return 'Sidechain Proposal';
    case DrivechainEventKind.SIDECHAIN_ACTIVATED:
      return 'Sidechain Activated';
    default:
      return 'Event';
  }
}

/** The votes of e, such as "1 506 of 6 048 votes". */
export function drivechainVotes(e: DrivechainEvent): string {
  return `${groupThousands(e.acks)} of ${groupThousands(e.ackThreshold)} votes`;
}

/** The name of the sidechain of e. A new sidechain has the name of its proposal. */
export function drivechainEventName(e: DrivechainEvent): string {
  const proposal = e.kind === DrivechainEventKind.SIDECHAIN_PROPOSAL || e.kind === DrivechainEventKind.SIDECHAIN_ACTIVATED;
  return proposal && e.title !== '' ? e.title : e.sidechainName;
}

/** The binary name of the chain in the slot of e, or "" for an unknown slot. */
export function drivechainEventChain(e: DrivechainEvent): string {
  return chainOfSlot(e.slot);
}

/** The value of e and the line under it, at the end of its row. */
export function drivechainRowValue(e: DrivechainEvent, unit: string): [string, string] {
  const payouts = `${e.payoutCount} payout${e.payoutCount === 1 ? '' : 's'}`;
  const amount = e.amountSatoshi === 0n ? null : formatCoin(e.amountSatoshi);
  switch (e.kind) {
    case DrivechainEventKind.DEPOSIT:
      return amount === null ? ['—', ''] : [amount, unit];
    case DrivechainEventKind.WITHDRAWAL_VOTE:
      return [drivechainVotes(e), `${blocks(e.blocksLeft)} left`];
    case DrivechainEventKind.WITHDRAWAL_PAID:
      return amount === null ? [shortId(txidOrder(e.m6id)), payouts] : [amount, `${unit} · ${payouts}`];
    case DrivechainEventKind.WITHDRAWAL_PROPOSED:
    case DrivechainEventKind.WITHDRAWAL_FAILED:
      return [shortId(txidOrder(e.m6id)), 'bundle'];
    case DrivechainEventKind.BMM_BLOCK:
      return e.bmmFeeSats !== undefined ? [formatCoin(e.bmmFeeSats), `${unit} fee`] : [shortId(e.bmmCommitment), 'h*'];
    case DrivechainEventKind.SIDECHAIN_PROPOSAL:
      return [`Slot ${e.slot}`, `${blocks(e.age)} old`];
    case DrivechainEventKind.SIDECHAIN_ACTIVATED:
      return [`Slot ${e.slot}`, ''];
    default:
      return ['', ''];
  }
}

/** The large title of the receipt of e. */
export function drivechainReceiptTitle(e: DrivechainEvent, unit: string): string {
  const name = drivechainEventName(e);
  const amount = e.amountSatoshi === 0n ? null : formatCoin(e.amountSatoshi, unit);
  switch (e.kind) {
    case DrivechainEventKind.DEPOSIT:
      return `Deposit${amount === null ? '' : ` of ${amount}`}${e.address === '' ? '' : ' to'}`;
    case DrivechainEventKind.WITHDRAWAL_VOTE:
      return `${drivechainVotes(e)} for ${name}`;
    case DrivechainEventKind.WITHDRAWAL_PAID:
      return amount === null ? drivechainEventTitle(e.kind) : `Withdrawal of ${amount} paid`;
    case DrivechainEventKind.SIDECHAIN_PROPOSAL:
      return `${name} in slot ${e.slot}`;
    case DrivechainEventKind.SIDECHAIN_ACTIVATED:
      return `${name} activated in slot ${e.slot}`;
    default:
      return drivechainEventTitle(e.kind);
  }
}

/** What happened to a bundle or a proposal until e, and what comes next. l1 is the name of the mainchain. */
export function drivechainReceiptSteps(e: DrivechainEvent, l1: string, now: Date): ReceiptStep[] {
  const time = drivechainEventDate(e);
  const at = time === null ? '' : receiptTime(time, now);
  const progress = voteProgress(e.acks, e.ackThreshold);
  const paid = `Paid Out on ${l1}`;
  switch (e.kind) {
    case DrivechainEventKind.WITHDRAWAL_PROPOSED:
      return [
        { title: 'Bundle Proposed', detail: at, state: 'done' },
        { title: 'Miners Vote', detail: '', state: 'current' },
        { title: paid, detail: '', state: 'next' },
      ];
    case DrivechainEventKind.WITHDRAWAL_VOTE:
      return [
        { title: 'Bundle Proposed', detail: '', state: 'done' },
        { title: 'Miners Vote', detail: drivechainVotes(e), state: 'current', progress },
        {
          title: paid,
          detail:
            e.ackThreshold + 1 - e.acks > e.blocksLeft
              ? 'Too few blocks left for the votes'
              : payoutEstimate(e.acks, e.ackThreshold),
          state: 'next',
        },
      ];
    case DrivechainEventKind.WITHDRAWAL_PAID:
      return [
        { title: 'Bundle Proposed', detail: '', state: 'done' },
        { title: 'Miners Voted', detail: '', state: 'done' },
        { title: paid, detail: at, state: 'done' },
      ];
    case DrivechainEventKind.WITHDRAWAL_FAILED:
      return [
        { title: 'Bundle Proposed', detail: '', state: 'done' },
        { title: 'The Bundle Failed', detail: at, state: 'failed' },
      ];
    case DrivechainEventKind.SIDECHAIN_PROPOSAL:
      return [
        { title: 'Sidechain Proposed', detail: `${blocks(e.age)} ago`, state: 'done' },
        { title: 'Miners Vote', detail: drivechainVotes(e), state: 'current', progress },
        { title: 'Sidechain Active', detail: '', state: 'next' },
      ];
    default:
      return [];
  }
}

export type DrivechainActivityTab = 'overview' | 'deposits' | 'withdrawals' | 'bmm' | 'proposals';

export const drivechainActivityTabs: { id: DrivechainActivityTab; label: string }[] = [
  { id: 'overview', label: 'Overview' },
  { id: 'deposits', label: 'Deposits' },
  { id: 'withdrawals', label: 'Withdrawals' },
  { id: 'bmm', label: 'BMM' },
  { id: 'proposals', label: 'Proposals' },
];

/** The tab that shows an event of kind next to the Overview. */
export function drivechainEventTab(kind: DrivechainEventKind): DrivechainActivityTab {
  switch (kind) {
    case DrivechainEventKind.DEPOSIT:
      return 'deposits';
    case DrivechainEventKind.WITHDRAWAL_PROPOSED:
    case DrivechainEventKind.WITHDRAWAL_VOTE:
    case DrivechainEventKind.WITHDRAWAL_PAID:
    case DrivechainEventKind.WITHDRAWAL_FAILED:
      return 'withdrawals';
    case DrivechainEventKind.BMM_BLOCK:
      return 'bmm';
    default:
      return 'proposals';
  }
}

/** The events of tab, in the order of events. */
export function drivechainEventsOf(events: DrivechainEvent[], tab: DrivechainActivityTab): DrivechainEvent[] {
  return tab === 'overview' ? events : events.filter((e) => drivechainEventTab(e.kind) === tab);
}
