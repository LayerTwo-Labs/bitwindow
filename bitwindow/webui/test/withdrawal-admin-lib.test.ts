import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { WithdrawalBundleSchema } from '@/gen/drivechain/v1/drivechain_pb';
import { M4VoteSchema, VotePolicy } from '@/gen/m4/v1/m4_pb';
import {
  bundleStatusLabel,
  bundleTotalSats,
  chainVoteText,
  defaultVoteText,
  pendingText,
  slotLabel,
  voteLook,
} from '@/lib/withdrawal-admin';

const bundle = (status: string) => create(WithdrawalBundleSchema, { status });

describe('withdrawal admin texts', () => {
  it('names a known chain by its app name and another by title and slot', () => {
    expect(slotLabel(9, 'thunder title')).toBe('Thunder');
    expect(slotLabel(40, 'Other')).toBe('Other · Slot 40');
    expect(slotLabel(41, undefined)).toBe('Slot 41');
  });

  it('counts the pending bundles', () => {
    expect(pendingText(9, undefined)).toBe('Slot 9');
    expect(pendingText(9, [bundle('succeeded')])).toBe('No withdrawal bundles pending');
    expect(pendingText(9, [bundle('pending')])).toBe('1 bundle waits for votes');
    expect(pendingText(9, [bundle('pending'), bundle('Pending')])).toBe('2 bundles wait for votes');
  });

  it('shows the vote of a chain and the default vote', () => {
    expect(chainVoteText(true, VotePolicy.ALARM)).toBe('Upvoted');
    expect(chainVoteText(false, VotePolicy.UPVOTE_KNOWN)).toBe('Upvote Own');
    expect(chainVoteText(false, VotePolicy.UPVOTE_ALL)).toBe('Upvote First');
    expect(defaultVoteText(VotePolicy.UPVOTE_ALL)).toBe('Upvote the first bundle');
    expect(defaultVoteText(undefined)).toBe('');
  });

  it('labels bundles and votes', () => {
    expect(bundleStatusLabel(bundle('succeeded'))).toBe('Succeeded');
    expect(bundleStatusLabel(bundle('odd'))).toBe('odd');
    expect(bundleTotalSats(bundle('pending'))).toBeNull();
    expect(voteLook(create(M4VoteSchema, { voteType: 'downvote' }))).toEqual({ label: 'Alarm', icon: 'triangleAlert' });
    expect(voteLook(create(M4VoteSchema, { voteType: 'Upvote' }))).toEqual({ label: 'Upvote', icon: 'arrowUp' });
    expect(voteLook(create(M4VoteSchema, { voteType: '' })).label).toBe('Abstain');
  });
});
