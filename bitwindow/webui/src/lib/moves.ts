import { type ReceiptStep, receiptTime } from '@/components/modern/receipt';
import { type ActivityItem, blocksText, leavesWallet } from '@/lib/activity';
import { confirmationsText, groupThousands, shortId } from '@/lib/format';
import type { Money } from '@/lib/unit';
import { depositMaturity } from '@/lib/wallet/thunder-maturity';

/** The votes a withdrawal bundle must exceed on the network, as the enforcer counts them. */
export function withdrawalVoteThreshold(networkId: string): number {
  if (networkId === 'mainnet' || networkId === 'bitcoin') {
    return 13150;
  }
  return networkId === 'ecash' ? 6048 : 5;
}

/** The minutes that one mainchain block takes. */
export const l1BlockMinutes = 10;

/** The time that blocks mainchain blocks take, in its largest unit, such as [6, "week"]. */
function blockTime(blocks: number): [number, string] {
  const minutes = blocks * l1BlockMinutes;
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

/** The time a bundle takes to get more than threshold votes, one for each block, before it ends. */
export function withdrawalDuration(threshold: number): string {
  const [low, lowUnit] = blockTime(threshold + 1);
  const [high, highUnit] = blockTime(threshold * 2);
  return lowUnit === highUnit ? `${low} to ${high} ${highUnit}s` : `${low} ${lowUnit}s to ${high} ${highUnit}s`;
}

/** The time a slow withdrawal takes on the network, such as "In 6 to 12 weeks". */
export function slowWithdrawalTime(networkId: string): string {
  return `In ${withdrawalDuration(withdrawalVoteThreshold(networkId))}`;
}

/** The title of a move row, such as "Deposit to Thunder". */
export function moveTitle(move: ActivityItem): string {
  return move.kind === 'deposit' ? `Deposit to ${move.toAccountName ?? ''}` : `Withdrawal from ${move.accountName}`;
}

/** The amount of a move row. A withdrawal out of the wallet is negative. */
export function moveAmountText(move: ActivityItem, money: Money): string {
  const text = money.bare(move.amountSats);
  return leavesWallet(move) ? `-${text}` : text;
}

/** The state of a deposit or a withdrawal that is on its way, such as "1 506 of 6 048 votes". */
export function moveState(move: ActivityItem): string {
  const w = move.withdrawal;
  if (w === null) {
    return move.status;
  }
  if (w.bundleStatus === 'failed') {
    return 'Waits for a new bundle';
  }
  return w.bundleId === null || w.votes === null || w.voteThreshold <= 0
    ? move.status
    : `${groupThousands(w.votes)} of ${groupThousands(w.voteThreshold)} votes`;
}

function depositMaturityStep(confirmations: number, credited: boolean, l1: string): ReceiptStep {
  const left = depositMaturity - Math.max(0, confirmations - 1);
  if (credited && confirmations > 0 && left <= 0) {
    return { title: 'Ready to Spend', detail: 'You can spend these coins', state: 'done' };
  }
  const blocks = Math.min(left, depositMaturity);
  return {
    title: 'Ready to Spend',
    detail: blocks > 0 ? `${blocks} ${l1} block${blocks === 1 ? '' : 's'} left` : '',
    state: 'next',
  };
}

/** The history of a deposit or a withdrawal, from what the chains tell. l1 is the name of the mainchain. */
export function moveReceiptSteps(item: ActivityItem, l1: string, now: Date = new Date()): ReceiptStep[] {
  const at = item.time === null ? '' : receiptTime(item.time, now);
  const w = item.withdrawal;
  if (w === null) {
    const confirmed = item.confirmations > 0;
    const credit = item.creditConfirmations ?? 0;
    const chain = item.toAccountName ?? '';
    return [
      { title: 'Deposit Created', detail: at, state: 'done' },
      {
        title: `Confirmed on ${l1}`,
        detail: confirmationsText(item.confirmations),
        state: confirmed ? 'done' : 'current',
      },
      {
        title: `Paid Out on ${chain}`,
        detail:
          credit > 0
            ? 'Credited to your balance'
            : confirmed && !item.pending
              ? `BitWindow cannot see this wallet on ${chain}`
              : `After the next ${chain} block`,
        state: credit > 0 ? 'done' : confirmed ? 'current' : 'next',
      },
      depositMaturityStep(item.confirmations, credit > 0, l1),
    ];
  }
  const threshold = w.voteThreshold;
  const votes = w.votes ?? 0;
  const bundle = w.bundleId;
  const paidOut = w.bundleStatus === 'paidOut';
  const created: ReceiptStep = {
    title: 'Withdrawal Created',
    detail: at,
    state: item.status === 'Unconfirmed' ? 'current' : 'done',
  };
  const duration = threshold > 0 ? withdrawalDuration(threshold) : null;
  if (w.bundleStatus === 'failed') {
    return [
      created,
      { title: 'Put in a Bundle', detail: '', state: 'done' },
      {
        title: 'The Bundle Failed',
        detail: threshold > 0 ? `Too few votes in ${blocksText(threshold * 2)}` : 'Too few votes',
        state: 'failed',
      },
      { title: 'Put in a New Bundle', detail: 'Waits for the next bundle', state: 'current' },
      { title: 'Miners Vote', detail: 'The votes start from 0', state: 'next' },
      { title: `Paid Out on ${l1}`, detail: duration === null ? '' : `${duration} after the new bundle`, state: 'next' },
    ];
  }
  const bundled = bundle !== null;
  const progress = bundled && !paidOut ? voteProgress(votes, threshold) : undefined;
  return [
    created,
    {
      title: 'Put in a Bundle',
      detail: !bundled
        ? 'Waits for the next bundle'
        : w.bundleHeight === null
          ? `Bundle ${shortId(bundle)}`
          : `${l1} block ${groupThousands(w.bundleHeight)}`,
      state: bundled ? 'done' : created.state === 'done' ? 'current' : 'next',
    },
    {
      title: 'Miners Vote',
      detail: threshold <= 0 || paidOut ? '' : `${groupThousands(votes)} of ${groupThousands(threshold)} votes`,
      state: paidOut ? 'done' : bundled ? 'current' : 'next',
      ...(progress === undefined ? {} : { progress }),
    },
    {
      title: `Paid Out on ${l1}`,
      detail: paidOut
        ? ''
        : threshold <= 0
          ? ''
          : bundled
            ? payoutEstimate(votes, threshold)
            : `${duration} after the bundle`,
      state: paidOut ? 'done' : 'next',
    },
  ];
}

/** The text under the history of item, or null. */
export function moveReceiptNote(item: ActivityItem): string | null {
  const w = item.withdrawal;
  if (w === null) {
    return item.pending && item.confirmations > 0 ? 'You cannot cancel a deposit.' : null;
  }
  if (w.bundleStatus === 'failed') {
    return 'Your coins go in the next bundle automatically. You do not have to do anything.';
  }
  return item.pending ? 'You cannot cancel a withdrawal.' : null;
}
