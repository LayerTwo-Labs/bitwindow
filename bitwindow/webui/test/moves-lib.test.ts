import { describe, expect, it } from 'vitest';
import type { ActivityItem, WithdrawalFacts } from '@/lib/activity';
import {
  moveAmountText,
  moveReceiptNote,
  moveReceiptSteps,
  moveState,
  moveTitle,
  payoutEstimate,
  slowWithdrawalTime,
  voteProgress,
  withdrawalDuration,
  withdrawalVoteThreshold,
} from '@/lib/moves';
import { ecash } from '@/lib/ticker';
import { moneyOf } from '@/lib/unit';

const ecx = moneyOf('coin', ecash);

const now = new Date(2026, 11, 28, 12, 0);

function move(over: Partial<ActivityItem> = {}): ActivityItem {
  return {
    id: 'deposit:a',
    kind: 'deposit',
    txid: 'a'.repeat(64),
    account: 'bitcoin',
    accountName: 'Bitcoin',
    toAccount: 'thunder',
    toAccountName: 'Thunder',
    amountSats: 150_000_000n,
    time: new Date(2026, 11, 22, 18, 42),
    pending: true,
    status: 'Waits for Thunder',
    statusDetail: '1 confirmation',
    tone: 'warning',
    note: '',
    address: 's9_x',
    feeSats: 500n,
    mainchainFeeSats: 0n,
    withdrawal: null,
    confirmations: 1,
    creditConfirmations: null,
    slot: 9,
    ...over,
  };
}

function facts(over: Partial<WithdrawalFacts> = {}): WithdrawalFacts {
  return {
    outpoint: `${'b'.repeat(64)}:0`,
    mainAddress: 'bc1x',
    valueSats: 20_000n,
    mainFeeSats: 10_000n,
    paidIn: null,
    bundleId: 'c'.repeat(64),
    bundleStatus: 'pending',
    bundleHeight: 1306,
    votes: 3,
    voteThreshold: 5,
    ...over,
  };
}

function withdrawal(over: Partial<WithdrawalFacts> = {}, item: Partial<ActivityItem> = {}): ActivityItem {
  return move({
    id: 'withdrawal:thunder:b',
    kind: 'withdrawal',
    account: 'thunder',
    accountName: 'Thunder',
    toAccount: 'bitcoin',
    toAccountName: 'Bitcoin',
    status: 'In bundle',
    withdrawal: facts(over),
    ...item,
  });
}

describe('withdrawal times', () => {
  it('counts the votes of each network', () => {
    expect(withdrawalVoteThreshold('mainnet')).toBe(13150);
    expect(withdrawalVoteThreshold('ecash')).toBe(6048);
    expect(withdrawalVoteThreshold('regtest')).toBe(5);
  });

  it('gives the time of a bundle in its largest unit', () => {
    expect(withdrawalDuration(6048)).toBe('6 to 12 weeks');
    expect(withdrawalDuration(5)).toBe('60 to 100 minutes');
    expect(withdrawalDuration(10)).toBe('110 minutes to 3 hours');
    expect(slowWithdrawalTime('ecash')).toBe('In 6 to 12 weeks');
  });

  it('estimates the payout and the vote progress', () => {
    expect(payoutEstimate(6, 5)).toBe('In the next blocks');
    expect(payoutEstimate(11, 10)).toBe('In the next blocks');
    expect(payoutEstimate(0, 5)).toBe('In 60 minutes or more');
    expect(payoutEstimate(0, 6048)).toBe('In 6 weeks or more');
    expect(voteProgress(10, 5)).toBe(1);
    expect(voteProgress(5, 9)).toBe(0.5);
    expect(voteProgress(1, 0)).toBeUndefined();
    expect(voteProgress(3, 0)).toBeUndefined();
  });
});

describe('move rows', () => {
  it('names the chain of a deposit and a withdrawal', () => {
    expect(moveTitle(move())).toBe('Deposit to Thunder');
    expect(moveTitle(withdrawal())).toBe('Withdrawal from Thunder');
  });

  it('shows a withdrawal out of the wallet as negative', () => {
    expect(moveAmountText(move(), ecx)).toBe('1.5000,0000');
    expect(moveAmountText(withdrawal({}, { toAccount: null }), ecx)).toBe('-1.5000,0000');
  });

  it('shows the votes of a bundle', () => {
    expect(moveState(move())).toBe('Waits for Thunder');
    expect(moveState(withdrawal())).toBe('3 of 5 votes');
    expect(moveState(withdrawal({ bundleStatus: 'failed' }))).toBe('Waits for a new bundle');
    expect(moveState(withdrawal({ bundleId: null }, { status: 'Waits for a bundle' }))).toBe('Waits for a bundle');
  });
});

describe('moveReceiptSteps', () => {
  it('follows a deposit to the sidechain', () => {
    expect(moveReceiptSteps(move(), 'eCash', now)).toEqual([
      { title: 'Deposit Created', detail: '22 December 18:42', state: 'done' },
      { title: 'Confirmed on eCash', detail: '1 confirmation', state: 'done' },
      { title: 'Paid Out on Thunder', detail: 'After the next Thunder block', state: 'current' },
      { title: 'Ready to Spend', detail: '50 eCash blocks left', state: 'next' },
    ]);
    const credited = moveReceiptSteps(move({ creditConfirmations: 2, pending: false }), 'eCash', now);
    expect(credited[2]).toEqual({ title: 'Paid Out on Thunder', detail: 'Credited to your balance', state: 'done' });
  });

  it('keeps a credited deposit maturing until 50 mainchain blocks pass after its block', () => {
    const at = (age: number) =>
      moveReceiptSteps(move({ confirmations: age + 1, creditConfirmations: 1, pending: false }), 'eCash', now);
    expect(at(48)[3]).toEqual({ title: 'Ready to Spend', detail: '2 eCash blocks left', state: 'next' });
    expect(at(49)[3]).toEqual({ title: 'Ready to Spend', detail: '1 eCash block left', state: 'next' });
    expect(at(50)[3]).toEqual({ title: 'Ready to Spend', detail: 'You can spend these coins', state: 'done' });
    expect(at(50).map((s) => s.state)).toEqual(['done', 'done', 'done', 'done']);
    expect(at(49)[2].detail).toBe('Credited to your balance');
    const unseen = moveReceiptSteps(move({ confirmations: 101, creditConfirmations: null, pending: false }), 'eCash', now);
    expect(unseen[3]).toEqual({ title: 'Ready to Spend', detail: '', state: 'next' });
  });

  it('shows the votes of a withdrawal with a bar', () => {
    const steps = moveReceiptSteps(withdrawal(), 'eCash', now);
    expect(steps.map((s) => [s.title, s.detail, s.state])).toEqual([
      ['Withdrawal Created', '22 December 18:42', 'done'],
      ['Put in a Bundle', 'eCash block 1 306', 'done'],
      ['Miners Vote', '3 of 5 votes', 'current'],
      ['Paid Out on eCash', 'In 30 minutes or more', 'next'],
    ]);
    expect(steps[2].progress).toBe(0.5);
  });

  it('starts a new bundle after a failed one', () => {
    const steps = moveReceiptSteps(withdrawal({ bundleStatus: 'failed' }), 'eCash', now);
    expect(steps.map((s) => s.title)).toEqual([
      'Withdrawal Created',
      'Put in a Bundle',
      'The Bundle Failed',
      'Put in a New Bundle',
      'Miners Vote',
      'Paid Out on eCash',
    ]);
    expect(steps[2]).toEqual({ title: 'The Bundle Failed', detail: 'Too few votes in 10 blocks', state: 'failed' });
  });

  it('marks a paid withdrawal as done', () => {
    const steps = moveReceiptSteps(withdrawal({ bundleStatus: 'paidOut' }, { pending: false }), 'eCash', now);
    expect(steps.map((s) => s.state)).toEqual(['done', 'done', 'done', 'done']);
    expect(steps[2].progress).toBeUndefined();
  });
});

describe('moveReceiptNote', () => {
  it('says that a move cannot be cancelled', () => {
    expect(moveReceiptNote(move())).toBe('You cannot cancel a deposit.');
    expect(moveReceiptNote(move({ confirmations: 0 }))).toBeNull();
    expect(moveReceiptNote(withdrawal())).toBe('You cannot cancel a withdrawal.');
    expect(moveReceiptNote(withdrawal({ bundleStatus: 'failed' }))).toBe(
      'Your coins go in the next bundle automatically. You do not have to do anything.',
    );
    expect(moveReceiptNote(withdrawal({ bundleStatus: 'paidOut' }, { pending: false }))).toBeNull();
  });
});
