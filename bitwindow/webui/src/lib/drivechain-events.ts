import type { ReceiptStep } from '@/components/modern/receipt';
import { receiptTime } from '@/components/modern/receipt';
import { type DrivechainEvent, DrivechainEventKind } from '@/gen/drivechain/v1/drivechain_pb';
import type { ActivityItem } from '@/lib/activity';
import { groupThousands, shortId } from '@/lib/format';
import { payoutEstimate, voteProgress } from '@/lib/moves';
import { txidOrder } from '@/lib/sidechain-admin';
import { chainHex, chainOfSlot } from '@/lib/sidechains';
import type { Money } from '@/lib/unit';

/** The colour of a sidechain binary as a CSS colour. Undefined for a chain with no colour. */
export function chainHexColor(name: string): string | undefined {
  return chainHex(name);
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
export function drivechainRowValue(e: DrivechainEvent, money: Money): [string, string] {
  const unit = money.symbol;
  const payouts = `${e.payoutCount} payout${e.payoutCount === 1 ? '' : 's'}`;
  const amount = e.amountSatoshi === 0n ? null : money.bare(e.amountSatoshi);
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
      return e.bmmFeeSats !== undefined ? [money.bare(e.bmmFeeSats), `${unit} fee`] : [shortId(e.bmmCommitment), 'h*'];
    case DrivechainEventKind.SIDECHAIN_PROPOSAL:
      return [`Slot ${e.slot}`, `${blocks(e.age)} old`];
    case DrivechainEventKind.SIDECHAIN_ACTIVATED:
      return [`Slot ${e.slot}`, ''];
    default:
      return ['', ''];
  }
}

/** The large title of the receipt of e. */
export function drivechainReceiptTitle(e: DrivechainEvent, money: Money): string {
  const name = drivechainEventName(e);
  const amount = e.amountSatoshi === 0n ? null : money.coin(e.amountSatoshi);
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

/** True when tab lists deposits. */
export function drivechainTabShowsDeposits(tab: DrivechainActivityTab): boolean {
  return tab === 'overview' || tab === 'deposits';
}

/** The deposits of the wallet that the sidechain did not credit yet, for the chain in slot or every chain. */
export function waitingDeposits(items: readonly ActivityItem[], slot: number | null): ActivityItem[] {
  return items.filter((m) => isWaitingDeposit(m) && (slot === null || m.slot === slot));
}

/** The events with no row in waiting, so that a waiting deposit shows one time. */
export function eventsBesides(events: readonly DrivechainEvent[], waiting: readonly ActivityItem[]): DrivechainEvent[] {
  const shown = new Set(waiting.map((m) => m.txid));
  return events.filter((e) => e.txid === '' || !shown.has(e.txid));
}

/** True for a deposit of the wallet in the mempool, or in a block that the sidechain did not credit yet. */
export function isWaitingDeposit(m: ActivityItem): boolean {
  return m.kind === 'deposit' && m.pending;
}

/** What marks a drivechain event as one of the wallet. */
export interface OwnDrivechain {
  /** Display txids of the deposits of the wallet. */
  depositTxids: ReadonlySet<string>;
  /** Bundle ids, in txid order, of the withdrawals of the wallet. */
  bundles: ReadonlySet<string>;
  /** Sidechain addresses of the wallet, without the s<slot>_ deposit form. */
  addresses: ReadonlySet<string>;
}

/** The own deposits and withdrawals of items, and the sidechain addresses of the wallet. */
export function ownDrivechain(items: readonly ActivityItem[], addresses: Iterable<string>): OwnDrivechain {
  return {
    depositTxids: new Set(items.filter((m) => m.kind === 'deposit').map((m) => m.txid)),
    bundles: new Set(items.flatMap((m) => (m.withdrawal?.bundleId ? [m.withdrawal.bundleId] : []))),
    addresses: new Set(addresses),
  };
}

/** The bare address of a deposit destination, which can have the s<slot>_<address>_<checksum> form. */
function depositDestination(address: string): string {
  const parts = address.split('_');
  return parts.length === 3 ? parts[1] : address;
}

/** True for a deposit from or to the wallet, or a bundle that pays a withdrawal of the wallet. */
export function isOwnDrivechainEvent(e: DrivechainEvent, own: OwnDrivechain): boolean {
  switch (e.kind) {
    case DrivechainEventKind.DEPOSIT:
      return own.depositTxids.has(e.txid) || (e.address !== '' && own.addresses.has(depositDestination(e.address)));
    case DrivechainEventKind.WITHDRAWAL_PROPOSED:
    case DrivechainEventKind.WITHDRAWAL_VOTE:
    case DrivechainEventKind.WITHDRAWAL_PAID:
    case DrivechainEventKind.WITHDRAWAL_FAILED:
      return e.m6id !== '' && own.bundles.has(txidOrder(e.m6id));
    default:
      return false;
  }
}
