import type { WithdrawalBundle } from '@/gen/drivechain/v1/drivechain_pb';
import { type M4Vote, VotePolicy } from '@/gen/m4/v1/m4_pb';
import type { ModernIconName } from '@/components/modern/icon';
import { groupThousands } from '@/lib/format';
import { bundlePayout } from '@/lib/sidechain-admin';
import { chainOfSlot } from '@/lib/sidechains';

const chainNames: Record<string, string> = {
  thunder: 'Thunder',
  bitnames: 'BitNames',
  bitassets: 'BitAssets',
  truthcoin: 'Truthcoin',
  zside: 'ZSide',
  photon: 'Photon',
  coinshift: 'CoinShift',
  sidepot: 'Sidepot',
};

/** The name of the sidechain in slot. A chain that BitWindow does not know also shows its slot. */
export function slotLabel(slot: number, title: string | undefined): string {
  const known = chainNames[chainOfSlot(slot)];
  if (known) {
    return known;
  }
  return title ? `${title} · Slot ${slot}` : `Slot ${slot}`;
}

/** The default votes, with their labels. */
export const votePolicyChoices: { value: VotePolicy; label: string; icon: ModernIconName }[] = [
  { value: VotePolicy.ABSTAIN, label: 'Abstain', icon: 'minus' },
  { value: VotePolicy.UPVOTE_KNOWN, label: 'Upvote Bundles from This Node', icon: 'check' },
  { value: VotePolicy.UPVOTE_ALL, label: 'Upvote the First Bundle', icon: 'arrowUp' },
  { value: VotePolicy.ALARM, label: 'Alarm', icon: 'triangleAlert' },
];

/** The default vote as the subtitle of the Default Vote choice. */
export function defaultVoteText(policy: VotePolicy | undefined): string {
  switch (policy) {
    case VotePolicy.ABSTAIN:
      return 'Abstain';
    case VotePolicy.UPVOTE_KNOWN:
      return 'Upvote bundles from this node';
    case VotePolicy.UPVOTE_ALL:
      return 'Upvote the first bundle';
    case VotePolicy.ALARM:
      return 'Alarm';
    default:
      return '';
  }
}

/** The vote of a sidechain in the list: "Upvoted" with an upvote, else the short default vote. */
export function chainVoteText(upvoted: boolean, policy: VotePolicy | undefined): string {
  if (upvoted) {
    return 'Upvoted';
  }
  switch (policy) {
    case VotePolicy.ABSTAIN:
      return 'Abstain';
    case VotePolicy.UPVOTE_KNOWN:
      return 'Upvote Own';
    case VotePolicy.UPVOTE_ALL:
      return 'Upvote First';
    case VotePolicy.ALARM:
      return 'Alarm';
    default:
      return '';
  }
}

export function isPendingBundle(bundle: WithdrawalBundle): boolean {
  return bundle.status.toLowerCase() === 'pending';
}

/** "No withdrawal bundles pending", "1 bundle waits for votes" or "N bundles wait for votes". Null bundles is "Slot N". */
export function pendingText(slot: number, bundles: WithdrawalBundle[] | undefined): string {
  if (bundles === undefined) {
    return `Slot ${slot}`;
  }
  const count = bundles.filter(isPendingBundle).length;
  if (count === 0) {
    return 'No withdrawal bundles pending';
  }
  return count === 1 ? '1 bundle waits for votes' : `${groupThousands(count)} bundles wait for votes`;
}

export function bundleStatusLabel(bundle: WithdrawalBundle): string {
  switch (bundle.status.toLowerCase()) {
    case 'pending':
      return 'Pending';
    case 'succeeded':
      return 'Succeeded';
    case 'failed':
      return 'Failed';
    default:
      return bundle.status;
  }
}

/** The total payout of a bundle, or null when its transaction is unknown or does not parse. */
export function bundleTotalSats(bundle: WithdrawalBundle): bigint | null {
  if (bundle.transactionHex === '') {
    return null;
  }
  try {
    return bundlePayout(bundle.transactionHex).totalSats;
  } catch {
    return null;
  }
}

/** The label and icon of a vote in the history. */
export function voteLook(vote: M4Vote): { label: string; icon: ModernIconName } {
  switch (vote.voteType.toLowerCase()) {
    case 'upvote':
      return { label: 'Upvote', icon: 'arrowUp' };
    case 'alarm':
    case 'downvote':
      return { label: 'Alarm', icon: 'triangleAlert' };
    default:
      return { label: 'Abstain', icon: 'minus' };
  }
}
