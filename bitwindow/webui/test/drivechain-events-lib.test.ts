import type { MessageInitShape } from '@bufbuild/protobuf';
import { create } from '@bufbuild/protobuf';
import { describe, expect, it } from 'vitest';
import { DrivechainEventKind, DrivechainEventSchema } from '@/gen/drivechain/v1/drivechain_pb';
import type { ActivityItem } from '@/lib/activity';
import {
  chainHexColor,
  drivechainEventName,
  drivechainEventsOf,
  drivechainEventTitle,
  drivechainReceiptSteps,
  drivechainReceiptTitle,
  drivechainRowValue,
  drivechainTabShowsDeposits,
  eventsBesides,
  isOwnDrivechainEvent,
  ownDrivechain,
  waitingDeposits,
} from '@/lib/drivechain-events';
import { txidOrder } from '@/lib/sidechain-admin';
import { ecash } from '@/lib/ticker';
import { moneyOf } from '@/lib/unit';

const ecx = moneyOf('coin', ecash);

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
    expect(drivechainRowValue(event({ kind: DrivechainEventKind.DEPOSIT, amountSatoshi: 75_000_000n }), ecx)).toEqual([
      '0.7500,0000',
      'ECX',
    ]);
    expect(drivechainRowValue(event({ kind: DrivechainEventKind.WITHDRAWAL_VOTE, acks: 1506, ackThreshold: 6048, blocksLeft: 10_590 }), ecx)).toEqual([
      '1 506 of 6 048 votes',
      '10 590 blocks left',
    ]);
    expect(drivechainRowValue(event({ kind: DrivechainEventKind.WITHDRAWAL_PAID, amountSatoshi: 510_000_000n, payoutCount: 22 }), ecx)).toEqual([
      '5.1000,0000',
      'ECX · 22 payouts',
    ]);
    expect(drivechainRowValue(event({ kind: DrivechainEventKind.BMM_BLOCK, bmmFeeSats: 80_000n }), ecx)).toEqual(['0.0008,0000', 'ECX fee']);
    expect(drivechainRowValue(event({ kind: DrivechainEventKind.SIDECHAIN_PROPOSAL, slot: 13, age: 312 }), ecx)).toEqual(['Slot 13', '312 blocks old']);
  });

  it('names a new sidechain by its proposal', () => {
    expect(drivechainEventName(event({ kind: DrivechainEventKind.SIDECHAIN_PROPOSAL, title: 'Photon' }))).toBe('Photon');
    expect(drivechainEventName(event({ kind: DrivechainEventKind.DEPOSIT }))).toBe('Thunder');
  });

  it('titles a receipt', () => {
    expect(drivechainReceiptTitle(event({ kind: DrivechainEventKind.DEPOSIT, amountSatoshi: 100_000_000n, address: 's9_x' }), ecx)).toBe(
      'Deposit of 1.0000,0000 ECX to',
    );
    expect(drivechainReceiptTitle(event({ kind: DrivechainEventKind.SIDECHAIN_ACTIVATED, title: 'Photon', slot: 13 }), ecx)).toBe(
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

describe('drivechain colours', () => {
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

const item = (over: Partial<ActivityItem>): ActivityItem => ({
  id: 'deposit:a',
  kind: 'deposit',
  txid: 'a'.repeat(64),
  account: 'bitcoin',
  accountName: 'Bitcoin',
  toAccount: 'thunder',
  toAccountName: 'Thunder',
  amountSats: 100_000_000n,
  time: null,
  pending: true,
  status: 'Unconfirmed',
  statusDetail: '0 confirmations',
  tone: 'warning',
  note: '',
  address: null,
  feeSats: 500n,
  mainchainFeeSats: 0n,
  withdrawal: null,
  confirmations: 0,
  creditConfirmations: null,
  slot: 9,
  ...over,
});

describe('waitingDeposits', () => {
  it('keeps the deposits that the sidechain did not credit, for the slot, and shows each one time', () => {
    const mempool = item({});
    const mined = item({ id: 'deposit:b', txid: 'b'.repeat(64), confirmations: 1, status: 'Waits for Thunder' });
    const credited = item({ id: 'deposit:c', txid: 'c'.repeat(64), confirmations: 2, pending: false, creditConfirmations: 1 });
    const other = item({ id: 'deposit:e', txid: 'e'.repeat(64), slot: 2 });
    const withdrawal = item({ id: 'withdrawal:f', kind: 'withdrawal', txid: 'f'.repeat(64) });
    const items = [mempool, mined, credited, other, withdrawal];
    expect(waitingDeposits(items, null)).toEqual([mempool, mined, other]);
    expect(waitingDeposits(items, 9)).toEqual([mempool, mined]);
    const minedEvent = event({ kind: DrivechainEventKind.DEPOSIT, slot: 9, txid: 'b'.repeat(64) });
    const creditedEvent = event({ kind: DrivechainEventKind.DEPOSIT, slot: 9, txid: 'c'.repeat(64) });
    const bmm = event({ kind: DrivechainEventKind.BMM_BLOCK, slot: 9, txid: '' });
    expect(eventsBesides([minedEvent, creditedEvent, bmm], waitingDeposits(items, 9))).toEqual([creditedEvent, bmm]);
  });

  it('shows the deposits in the mempool only on the tabs of deposits', () => {
    expect(drivechainTabShowsDeposits('overview')).toBe(true);
    expect(drivechainTabShowsDeposits('deposits')).toBe(true);
    expect(drivechainTabShowsDeposits('bmm')).toBe(false);
  });
});

describe('own drivechain events', () => {
  it('keeps only the deposits and withdrawals of the wallet from a chain-wide list', () => {
    const m6id = '01'.repeat(32);
    const own = ownDrivechain(
      [
        item({ txid: 'a'.repeat(64) }),
        item({
          id: 'withdrawal:w',
          kind: 'withdrawal',
          txid: 'w'.repeat(64),
          withdrawal: { bundleId: txidOrder(m6id) } as ActivityItem['withdrawal'],
        }),
      ],
      ['2oc4iJyBmMLn9max1ceg3Qdjdm1g'],
    );
    const fromWallet = event({ kind: DrivechainEventKind.DEPOSIT, txid: 'a'.repeat(64), address: 'foreign' });
    const toWallet = event({ kind: DrivechainEventKind.DEPOSIT, txid: 'b'.repeat(64), address: 's9_2oc4iJyBmMLn9max1ceg3Qdjdm1g_322ddf' });
    const bareToWallet = event({ kind: DrivechainEventKind.DEPOSIT, txid: 'c'.repeat(64), address: '2oc4iJyBmMLn9max1ceg3Qdjdm1g' });
    const paid = event({ kind: DrivechainEventKind.WITHDRAWAL_PAID, m6id });
    const events = [
      fromWallet,
      event({ kind: DrivechainEventKind.DEPOSIT, txid: 'd'.repeat(64), address: 'someone' }),
      toWallet,
      event({ kind: DrivechainEventKind.BMM_BLOCK, bmmCommitment: 'e'.repeat(64) }),
      bareToWallet,
      event({ kind: DrivechainEventKind.WITHDRAWAL_PAID, m6id: '02'.repeat(32) }),
      paid,
      event({ kind: DrivechainEventKind.SIDECHAIN_PROPOSAL }),
    ];
    expect(events.filter((e) => isOwnDrivechainEvent(e, own))).toEqual([fromWallet, toWallet, bareToWallet, paid]);
  });
});
