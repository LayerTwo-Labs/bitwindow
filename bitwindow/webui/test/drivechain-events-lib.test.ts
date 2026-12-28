import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import type { MessageInitShape } from '@bufbuild/protobuf';
import { DrivechainEventKind, DrivechainEventSchema } from '@/gen/drivechain/v1/drivechain_pb';
import {
  activityTime,
  chainHexColor,
  drivechainEventName,
  drivechainEventsOf,
  drivechainEventTitle,
  drivechainReceiptSteps,
  drivechainReceiptTitle,
  drivechainRowValue,
  eventTime,
  payoutEstimate,
  voteProgress,
} from '@/lib/drivechain-events';

const now = new Date(2026, 11, 28, 15, 0);
const event = (over: MessageInitShape<typeof DrivechainEventSchema>) =>
  create(DrivechainEventSchema, { slot: 9, sidechainName: 'Thunder', blockHeight: 300, ...over });

describe('drivechain event text', () => {
  it('names each kind as Flutter does', () => {
    expect(drivechainEventTitle(DrivechainEventKind.WITHDRAWAL_VOTE)).toBe('Withdrawal Vote');
    expect(drivechainEventTitle(DrivechainEventKind.BMM_BLOCK)).toBe('BMM Block');
    expect(drivechainEventTitle(DrivechainEventKind.UNSPECIFIED)).toBe('Event');
  });

  it('gives the row value and the line under it', () => {
    expect(drivechainRowValue(event({ kind: DrivechainEventKind.DEPOSIT, amountSatoshi: 75_000_000n }), 'ECX')).toEqual([
      '0.7500,0000',
      'ECX',
    ]);
    expect(drivechainRowValue(event({ kind: DrivechainEventKind.WITHDRAWAL_VOTE, acks: 1506, ackThreshold: 6048, blocksLeft: 10_590 }), 'ECX')).toEqual([
      '1 506 of 6 048 votes',
      '10 590 blocks left',
    ]);
    expect(drivechainRowValue(event({ kind: DrivechainEventKind.WITHDRAWAL_PAID, amountSatoshi: 510_000_000n, payoutCount: 22 }), 'ECX')).toEqual([
      '5.1000,0000',
      'ECX · 22 payouts',
    ]);
    expect(drivechainRowValue(event({ kind: DrivechainEventKind.BMM_BLOCK, bmmFeeSats: 80_000n }), 'ECX')).toEqual(['0.0008,0000', 'ECX fee']);
    expect(drivechainRowValue(event({ kind: DrivechainEventKind.SIDECHAIN_PROPOSAL, slot: 13, age: 312 }), 'ECX')).toEqual(['Slot 13', '312 blocks old']);
  });

  it('names a new sidechain by its proposal', () => {
    expect(drivechainEventName(event({ kind: DrivechainEventKind.SIDECHAIN_PROPOSAL, title: 'Photon' }))).toBe('Photon');
    expect(drivechainEventName(event({ kind: DrivechainEventKind.DEPOSIT }))).toBe('Thunder');
  });

  it('titles a receipt', () => {
    expect(drivechainReceiptTitle(event({ kind: DrivechainEventKind.DEPOSIT, amountSatoshi: 100_000_000n, address: 's9_x' }), 'ECX')).toBe(
      'Deposit of 1.0000,0000 ECX to',
    );
    expect(drivechainReceiptTitle(event({ kind: DrivechainEventKind.SIDECHAIN_ACTIVATED, title: 'Photon', slot: 13 }), 'ECX')).toBe(
      'Photon activated in slot 13',
    );
  });

  it('shows the vote of a bundle as its current step', () => {
    const steps = drivechainReceiptSteps(
      event({ kind: DrivechainEventKind.WITHDRAWAL_VOTE, acks: 3, ackThreshold: 5, blocksLeft: 10 }),
      'eCash',
      now,
    );
    expect(steps.map((s) => [s.title, s.detail, s.state])).toEqual([
      ['Bundle Proposed', '', 'done'],
      ['Miners Vote', '3 of 5 votes', 'current'],
      ['Paid Out on eCash', 'In 30 minutes or more', 'next'],
    ]);
    expect(steps[1].progress).toBe(0.5);
  });

  it('tells when the votes cannot pass', () => {
    const steps = drivechainReceiptSteps(event({ kind: DrivechainEventKind.WITHDRAWAL_VOTE, acks: 0, ackThreshold: 5, blocksLeft: 2 }), 'eCash', now);
    expect(steps[2].detail).toBe('Too few blocks left for the votes');
  });
});

describe('drivechain times', () => {
  it('gives the age in the first hour, then the clock, then the day', () => {
    expect(eventTime(new Date(2026, 11, 28, 14, 56), now)).toBe('4 minutes ago');
    expect(eventTime(new Date(2026, 11, 28, 12, 18), now)).toBe('12:18');
    expect(eventTime(new Date(2026, 11, 27, 12, 18), now)).toBe('Yesterday');
    expect(eventTime(new Date(2026, 11, 9, 12, 18), now)).toBe('9 December');
    expect(eventTime(new Date(2025, 11, 9, 12, 18), now)).toBe('9 December 2025');
  });

  it('gives the clock of yesterday in a row of activity', () => {
    expect(activityTime(new Date(2026, 11, 27, 11, 20), now)).toBe('11:20');
    expect(activityTime(new Date(2026, 10, 2, 11, 20), now)).toBe('2 November');
  });

  it('estimates the payout and the vote progress', () => {
    expect(payoutEstimate(6, 5)).toBe('In the next blocks');
    expect(payoutEstimate(0, 6048)).toBe('In 6 weeks or more');
    expect(voteProgress(10, 5)).toBe(1);
    expect(voteProgress(1, 0)).toBeUndefined();
  });

  it('gives the colour of a chain', () => {
    expect(chainHexColor('thunder')).toBe('#5c25ab');
    expect(chainHexColor('other')).toBeUndefined();
  });
});

describe('drivechain activity tabs', () => {
  const events = [
    event({ kind: DrivechainEventKind.DEPOSIT }),
    event({ kind: DrivechainEventKind.WITHDRAWAL_VOTE }),
    event({ kind: DrivechainEventKind.WITHDRAWAL_PAID }),
    event({ kind: DrivechainEventKind.BMM_BLOCK }),
    event({ kind: DrivechainEventKind.SIDECHAIN_ACTIVATED }),
  ];
  const kinds = (tab: Parameters<typeof drivechainEventsOf>[1]) => drivechainEventsOf(events, tab).map((e) => e.kind);

  it('puts each kind in its tab', () => {
    expect(kinds('overview')).toHaveLength(5);
    expect(kinds('deposits')).toEqual([DrivechainEventKind.DEPOSIT]);
    expect(kinds('withdrawals')).toEqual([DrivechainEventKind.WITHDRAWAL_VOTE, DrivechainEventKind.WITHDRAWAL_PAID]);
    expect(kinds('bmm')).toEqual([DrivechainEventKind.BMM_BLOCK]);
    expect(kinds('proposals')).toEqual([DrivechainEventKind.SIDECHAIN_ACTIVATED]);
  });
});
