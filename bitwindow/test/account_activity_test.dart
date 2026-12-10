import 'package:bitwindow/models/account_activity.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'account_fixtures.dart';

void main() {
  group('mergeActivity', () {
    test('a deposit and its credit make one move row', () {
      final items = mergeActivity(
        bitcoin: [l1Tx('dep', sent: 6000000, fee: 1000, depositSlot: 9, confirmations: 6)],
        sidechains: [
          SidechainHistory(
            key: 'thunder',
            name: 'Thunder',
            slot: 9,
            transactions: [sideTx('dep', 6000000, confirmations: 1380)],
          ),
        ],
      );
      expect(items, hasLength(1));
      final move = items.single;
      expect(move.kind, ActivityKind.deposit);
      expect(move.title(), 'Deposit to Thunder');
      expect(move.title('thunder'), 'Deposit from Bitcoin');
      expect(move.accountLabel, 'Bitcoin → Thunder');
      expect(move.amountSats, 6000000);
      expect(move.signedAmount(), 6000000);
      expect(move.signedAmount('thunder'), 6000000);
      expect(move.signedAmount(bitcoinAccountKey), -6000000);
      expect(move.status, 'Confirmed');
      expect(move.statusDetail, '1 380 blocks');
      expect(move.pending, isFalse);
    });

    test('a confirmed deposit with no credit waits for the sidechain', () {
      final items = mergeActivity(
        bitcoin: [l1Tx('dep', sent: 6000000, fee: 1000, depositSlot: 9, confirmations: 6)],
        sidechains: const [SidechainHistory(key: 'thunder', name: 'Thunder', slot: 9)],
      );
      final move = items.single;
      expect(move.status, 'Waits for Thunder');
      expect(move.statusDetail, '6 confirmations');
      expect(move.pending, isTrue);
      expect(move.amountSats, 6000000);
    });

    test('a deposit to a chain with no wallet history is not pending after its Bitcoin confirmations', () {
      final items = mergeActivity(
        bitcoin: [l1Tx('dep', sent: 6000000, fee: 1000, depositSlot: 2, confirmations: 6)],
        sidechains: const [SidechainHistory(key: 'bitnames', name: 'BitNames', slot: 2, live: false)],
      );
      final move = items.single;
      expect(move.status, 'Confirmed');
      expect(move.statusDetail, '6 confirmations');
      expect(move.pending, isFalse);
      expect(move.toAccountName, 'BitNames');
    });

    test('a deposit to a chain that does not run is not pending', () {
      final items = mergeActivity(
        bitcoin: [l1Tx('dep', sent: 6000000, fee: 1000, depositSlot: 9)],
        sidechains: const [],
      );
      expect(items.single.pending, isFalse);
      expect(items.single.toAccountName, 'slot 9');
    });

    test('a withdrawal in a bundle shows its votes, and its payout is not a second row', () {
      const waiting = WithdrawalFacts(
        outpoint: 'w1:0',
        mainAddress: 'ecash:a',
        valueSats: 20000000,
        mainFeeSats: 10000,
        bundleId: 'a3d0aaaa77b1',
        bundleStatus: BundleStatus.pending,
        votes: 1506,
        voteThreshold: 6048,
      );
      const paid = WithdrawalFacts(
        outpoint: 'w2:1',
        mainAddress: 'ecash:b',
        valueSats: 10000000,
        mainFeeSats: 10000,
        bundleId: '3a90bbbbc11f',
        bundleStatus: BundleStatus.paidOut,
      );
      final items = mergeActivity(
        bitcoin: [l1Tx('m6', received: 10000000, address: 'ecash:b')],
        sidechains: [
          SidechainHistory(
            key: 'thunder',
            name: 'Thunder',
            slot: 9,
            transactions: [sideTx('w1', -20011000, fee: 0.00001), sideTx('w2', -10011000)],
            withdrawals: const [waiting, paid],
          ),
        ],
      );
      expect(items, hasLength(2));
      final inBundle = items.firstWhere((i) => i.withdrawal == waiting);
      expect(inBundle.title(), 'Withdrawal to Bitcoin');
      expect(inBundle.status, 'In bundle');
      expect(inBundle.statusDetail, '1 506 / 6 048 votes');
      expect(inBundle.pending, isTrue);
      expect(inBundle.feeSats, 1000);
      expect(inBundle.mainchainFeeSats, 10000);
      expect(inBundle.signedAmount('thunder'), -20000000);
      final paidRow = items.firstWhere((i) => i.withdrawal == paid);
      expect(paidRow.status, 'Paid out');
      expect(paidRow.statusDetail, 'bundle 3a90…c11f');
      expect(paidRow.pending, isFalse);
    });

    test('one payout of two withdrawals in a bundle is not a third row', () {
      const first = WithdrawalFacts(
        outpoint: 'w1:0',
        mainAddress: 'ecash:a',
        valueSats: 20000000,
        mainFeeSats: 10000,
        bundleId: 'b1',
        bundleStatus: BundleStatus.paidOut,
      );
      const second = WithdrawalFacts(
        outpoint: 'w2:0',
        mainAddress: 'ecash:b',
        valueSats: 10000000,
        mainFeeSats: 10000,
        bundleId: 'b1',
        bundleStatus: BundleStatus.paidOut,
      );
      final items = mergeActivity(
        bitcoin: [l1Tx('m6', received: 30000000, address: 'ecash:b')],
        sidechains: [
          SidechainHistory(
            key: 'thunder',
            name: 'Thunder',
            slot: 9,
            transactions: [sideTx('w1', -20011000), sideTx('w2', -10011000)],
            withdrawals: const [first, second],
          ),
        ],
      );
      expect([for (final i in items) i.kind], [ActivityKind.withdrawal, ActivityKind.withdrawal]);
    });

    test('a withdrawal to an address outside the wallet leaves the wallet', () {
      const external = WithdrawalFacts(
        outpoint: 'w1:0',
        mainAddress: 'ecash:outside',
        valueSats: 20000000,
        mainFeeSats: 10000,
      );
      const own = WithdrawalFacts(outpoint: 'w2:0', mainAddress: 'ecash:mine', valueSats: 5000000, mainFeeSats: 10000);
      final items = mergeActivity(
        bitcoin: const [],
        sidechains: [
          SidechainHistory(
            key: 'thunder',
            name: 'Thunder',
            slot: 9,
            transactions: [sideTx('w1', -20001000), sideTx('w2', -5001000)],
            withdrawals: const [external, own],
          ),
        ],
        ownAddresses: {'ecash:mine'},
      );
      final out = items.firstWhere((i) => i.withdrawal == external);
      expect(out.leavesWallet, isTrue);
      expect(out.title(), 'Withdrawal');
      expect(out.accountLabel, 'Thunder');
      expect(out.signedAmount(), -20000000);
      expect(out.touches(bitcoinAccountKey), isFalse);
      final move = items.firstWhere((i) => i.withdrawal == own);
      expect(move.leavesWallet, isFalse);
      expect(move.touches(bitcoinAccountKey), isTrue);
      expect(move.signedAmount(), 5000000);
    });

    test('plain rows keep their direction and a coinbase is a mining reward, also when mature', () {
      final items = mergeActivity(
        bitcoin: [
          l1Tx('in', received: 4000000, confirmations: 2211),
          l1Tx('out', sent: 1501000, fee: 1000, confirmations: 0),
          l1Tx('cb', received: 6250000, confirmations: 37, immature: true),
          l1Tx('mature', received: 6250000, confirmations: 150, coinbase: true),
        ],
        sidechains: [
          SidechainHistory(key: 'thunder', name: 'Thunder', slot: 9, transactions: [sideTx('r', 3000000)]),
        ],
      );
      expect(items.firstWhere((i) => i.txid == 'in').kind, ActivityKind.received);
      final out = items.firstWhere((i) => i.txid == 'out');
      expect(out.kind, ActivityKind.sent);
      expect(out.pending, isTrue);
      expect(out.status, 'Unconfirmed');
      final reward = items.firstWhere((i) => i.txid == 'cb');
      expect(reward.title(), 'Mining reward');
      expect(reward.status, 'Maturing 37/100');
      expect(reward.statusDetail, '63 blocks left');
      final mature = items.firstWhere((i) => i.txid == 'mature');
      expect(mature.kind, ActivityKind.miningReward);
      expect(mature.status, 'Confirmed');
      final side = items.firstWhere((i) => i.txid == 'r');
      expect(side.title(), 'Received');
      expect(side.statusDetail, '6 blocks');
      expect(side.accountLabel, 'Thunder');
    });
  });

  group('groupActivity', () {
    ActivityItem item(String id, DateTime? time, {bool pending = false}) => ActivityItem(
      id: id,
      kind: ActivityKind.received,
      txid: id,
      account: bitcoinAccountKey,
      accountName: bitcoinAccountName,
      amountSats: 1,
      time: time,
      pending: pending,
      status: '',
      tone: SailStatusTone.success,
    );

    test('puts pending first, then today, yesterday and each month, newest first', () {
      final now = DateTime(2026, 11, 1, 18);
      final lines = groupActivity([
        item('oct4', DateTime(2026, 10, 4)),
        item('today', DateTime(2026, 11, 1, 9)),
        item('pend', DateTime(2026, 10, 31), pending: true),
        item('oct31', DateTime(2026, 10, 31, 12)),
        item('oct26', DateTime(2026, 10, 26)),
        item('old', DateTime(2025, 12, 24)),
      ], now);
      expect(
        [for (final l in lines) l.heading ?? l.item!.id],
        [
          'Pending',
          'pend',
          'Today',
          'today',
          'Yesterday',
          'oct31',
          'October',
          'oct26',
          'oct4',
          'December 2025',
          'old',
        ],
      );
    });

    test('gives no heading for an empty list', () {
      expect(groupActivity(const [], DateTime(2026)), isEmpty);
    });
  });

  test('activityCsvRows signs a move as the account sees it', () {
    final items = mergeActivity(
      bitcoin: [l1Tx('dep', sent: 6000000, fee: 1000, depositSlot: 9, confirmations: 6)],
      sidechains: [
        SidechainHistory(
          key: 'thunder',
          name: 'Thunder',
          slot: 9,
          transactions: [sideTx('dep', 6000000, confirmations: 10)],
        ),
      ],
    );
    expect(activityCsvRows(items)[1][6], '6000000');
    expect(activityCsvRows(items, accountKey: bitcoinAccountKey)[1][6], '-6000000');
    expect(activityCsvRows(items, accountKey: 'thunder')[1][1], 'Deposit from Bitcoin');
  });

  test('activityMatches finds a row by txid, address and title', () {
    final items = mergeActivity(
      bitcoin: [l1Tx('abcdef', received: 5, address: 'ecash:qp3w')],
      sidechains: const [],
    );
    expect(activityMatches(items.single, 'ABCD'), isTrue);
    expect(activityMatches(items.single, 'qp3w'), isTrue);
    expect(activityMatches(items.single, 'received'), isTrue);
    expect(activityMatches(items.single, 'zzz'), isFalse);
  });
}
