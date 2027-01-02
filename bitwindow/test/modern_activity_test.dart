import 'dart:async';
import 'dart:math';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/modern_activity.dart';
import 'package:bitwindow/pages/sidechains/withdrawals_tab.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/widgets/modern_activity.dart';
import 'package:bitwindow/widgets/modern_moves.dart';
import 'package:bitwindow/widgets/modern_receipt.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

import 'account_fixtures.dart';
import 'modern_harness.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

WalletTransaction _tx(
  String id, {
  int sent = 0,
  int received = 0,
  int fee = 0,
  String address = ownAddress,
  int height = 108,
}) => WalletTransaction(
  txid: id * 64,
  sentSatoshi: Int64(sent),
  receivedSatoshi: Int64(received),
  feeSats: Int64(fee),
  address: address,
  confirmations: 3,
  confirmationTime: Confirmation(
    height: height,
    timestamp: Timestamp(seconds: Int64(1790000000)),
  ),
);

ActivityItem _payout(String id, int sats, {String address = ownAddress, int feeSats = 1000}) => ActivityItem(
  id: 'w:$id',
  kind: ActivityKind.withdrawal,
  txid: id * 64,
  account: Thunder().registryKey,
  accountName: 'Thunder',
  toAccount: bitcoinAccountKey,
  toAccountName: 'eCash',
  amountSats: sats,
  feeSats: feeSats,
  mainchainFeeSats: 10000,
  time: DateTime(2026, 11, 2),
  pending: false,
  status: 'Paid out',
  tone: SailStatusTone.success,
  address: address,
  slot: 9,
  withdrawal: WithdrawalFacts(
    outpoint: '${id * 64}:0',
    mainAddress: address,
    valueSats: sats,
    mainFeeSats: 10000,
    bundleId: 'bundle',
    bundleStatus: BundleStatus.paidOut,
    bundleHeight: 100,
    paidHeight: 108,
  ),
);

CoreTransaction _chainTx(String id, double amount, {double fee = 0}) => sideTx(id * 64, amount.toInt(), fee: fee);

ActivityEntry _entry(String title, int sats, {DateTime? time, bool pending = false}) => ActivityEntry(
  id: title,
  type: sats < 0 ? ActivityEntryType.sent : ActivityEntryType.received,
  title: title,
  sats: sats,
  time: time,
  pending: pending,
);

class _Bundles extends WithdrawalHistoryProvider {
  String? paid;

  @override
  Future<void> fetch() async {}

  @override
  BundleRecord? find(String m6id) =>
      m6id != paid ? null : BundleRecord(m6id: m6id, height: 890, status: BundleStatus.paidOut, paidHeight: 901);
}

void main() {
  setUpAll(loadBundledFonts);

  setUp(() async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    registerWalletFakes();
  });

  tearDown(GetIt.I.reset);

  test('an amount leaves out the fee, but a transaction that only pays its fee shows it', () {
    expect(paidSats(-10500, 500), 10000);
    expect(paidSats(-500, 500), 500);
    expect(paidSats(7000, 0), 7000);
  });

  test('a pending transaction waits for confirmation', () {
    final entry = l1Entries([WalletTransaction(txid: 'p1', receivedSatoshi: Int64(5000))], const []).single;
    expect(entry.detail(DateTime.now()), 'Waiting for confirmation');
  });

  test('one L1 transaction pays the sum of the withdrawals of a bundle', () {
    final entries = l1Entries(
      [_tx('a', received: 30000), _tx('b', received: 20000)],
      [_payout('1', 20000), _payout('2', 10000, address: rentAddress)],
    );
    expect(entries.map((e) => e.type), [ActivityEntryType.withdrawal, ActivityEntryType.received]);
    expect(entries.first.title, 'Withdrawal from Thunder');
  });

  test('eCash lists a withdrawal that is on its way in, and not one to another wallet', () {
    ActivityItem waiting({String? toAccount}) => ActivityItem(
      id: 'w:1',
      kind: ActivityKind.withdrawal,
      txid: '1' * 64,
      account: Thunder().registryKey,
      accountName: 'Thunder',
      toAccount: toAccount,
      amountSats: 20000,
      mainchainFeeSats: 1000,
      time: null,
      pending: true,
      status: 'Unconfirmed',
      tone: SailStatusTone.warning,
      address: ownAddress,
      slot: 9,
    );
    final entry = l1Entries(const [], [waiting(toAccount: bitcoinAccountKey)]).single;
    expect(entry.type, ActivityEntryType.withdrawal);
    expect((entry.title, entry.state, entry.sats), ('Withdrawal from Thunder', 'Unconfirmed', 20000));
    expect((entry.pending, entry.icon), (true, SailSVGAsset.arrowRightLeft));
    expect(groupEntries([entry], DateTime.now()).single.$1, 'Pending');
    expect(l1Entries(const [], [waiting()]), isEmpty);
    expect(l1Entries(const [], [_payout('1', 20000)]), isEmpty, reason: 'eCash paid it out');
  });

  test('a later payment of the same amount is not the payout of the withdrawal', () {
    final entries = l1Entries(
      [_tx('b', received: 20000, height: 140), _tx('a', received: 20000)],
      [_payout('1', 20000)],
    );
    expect(entries.map((e) => e.type), [ActivityEntryType.received, ActivityEntryType.withdrawal]);
  });

  test('a withdrawal takes what the sidechain transaction took, also when the fee is not known', () {
    expect(chainEntries([_chainTx('1', -31100)], [_payout('1', 20000)], 9).single.sats, -31100);
  });

  test('a withdrawal costs its amount and fees when the index counts only the fees', () {
    final move = _payout('1', 20000, feeSats: 0);
    final cost = -(move.amountSats + move.mainchainFeeSats + move.feeSats);
    expect(chainEntries([_chainTx('1', -1000)], [move], 9).single.sats, cost);
  });

  test('two withdrawals of one transaction pay its fee one time', () {
    final moves = [
      for (final (vout, sats) in [(0, 1000), (1, 2000)])
        ActivityItem(
          id: 'w:$vout',
          kind: ActivityKind.withdrawal,
          txid: '1' * 64,
          account: 'thunder',
          accountName: 'Thunder',
          amountSats: sats,
          feeSats: 1000,
          mainchainFeeSats: 1,
          time: null,
          pending: true,
          status: '',
          tone: SailStatusTone.warning,
          slot: 9,
        ),
    ];
    expect(chainEntries([_chainTx('1', -4002)], moves, 9).map((e) => e.sats), [-2001, -2001]);
  });

  test('a deposit has the confirmations of its own chain on the page of that chain', () {
    const deposit = ActivityItem(
      id: 'deposit:1',
      kind: ActivityKind.deposit,
      txid: 'a',
      account: bitcoinAccountKey,
      accountName: 'eCash',
      amountSats: 20000,
      time: null,
      pending: false,
      status: 'Confirmed',
      tone: SailStatusTone.success,
      confirmations: 20,
      slot: 9,
    );
    final onChain = sideTx('a', 20000, category: 'deposit', confirmations: 1);
    expect(chainEntries([onChain], const [deposit], 9).single.confirmations, 1);
    expect(chainEntries(const [], const [deposit], 9).single.confirmations, 20);
  });

  test('two withdrawals of one transaction pay a fee that only the debit tells', () {
    final moves = [
      for (final id in ['w:0', 'w:1'])
        ActivityItem(
          id: id,
          kind: ActivityKind.withdrawal,
          txid: '1' * 64,
          account: 'thunder',
          accountName: 'Thunder',
          amountSats: 1500,
          mainchainFeeSats: 1,
          time: null,
          pending: true,
          status: '',
          tone: SailStatusTone.warning,
          slot: 9,
        ),
    ];
    expect(chainEntries([_chainTx('1', -4002)], moves, 9).map((e) => e.sats), [-2501, -1501]);
    expect(chainEntries([_chainTx('1', -1000)], moves, 9).map((e) => e.sats), [-1501, -1501]);
  });

  test('the CSV leaves out a fee that the node does not tell', () {
    final [header, row] = entriesCsvRows(chainEntries([_chainTx('1', -5100)], const [], 9));
    expect(row[header.indexOf('Fee (sats)')], '');
  });

  test('each cross-chain row has the icon of Drivechain, in both directions', () {
    final paid = l1Entries([_tx('b', received: 20000)], [_payout('1', 20000)]).single;
    expect((paid.title, paid.icon), ('Withdrawal from Thunder', SailSVGAsset.arrowRightLeft));
    final credit = chainEntries([sideTx('a' * 64, 5000, category: 'deposit')], const [], 9).single;
    expect(credit.icon, SailSVGAsset.arrowRightLeft);
    final received = l1Entries([_tx('c', received: 100)], const []).single;
    expect(received.icon, SailSVGAsset.arrowDown);
  });

  test('only a transaction in the block of the payout is the payout', () {
    final entries = l1Entries(
      [
        _tx('c', received: 20000, height: 160),
        _tx('b', received: 20000),
        _tx('a', received: 20000, height: 101),
      ],
      [_payout('1', 20000)],
    );
    expect(entries.map((e) => e.type), [
      ActivityEntryType.received,
      ActivityEntryType.withdrawal,
      ActivityEntryType.received,
    ]);
  });

  test('a paid withdrawal has the block of its bundle at the bundle step', () {
    final steps = moveReceiptSteps(_payout('1', 20000));
    expect(steps[1].detail, 'eCash block 100');
    expect((steps.last.detail, steps.last.state), ('eCash block 108', ReceiptStepState.done));
  });

  test('the CSV of the history has the mainchain fee', () {
    final [header, row] = movesCsvRows([_payout('1', 20000)]);
    expect(row, hasLength(header.length));
    expect(row[header.indexOf('Fee (sats)')], '1000');
    expect(row[header.indexOf('Mainchain fee (sats)')], '10000');
    final unknown = _payout('1', 20000, feeSats: 0);
    expect(movesCsvRows([unknown])[1][header.indexOf('Fee (sats)')], isEmpty);
  });

  test('two withdrawals of one transaction have its fee one time in the CSV', () {
    final moves = [
      for (final id in ['w:1:0', 'w:1:1'])
        ActivityItem(
          id: id,
          kind: ActivityKind.withdrawal,
          txid: '1' * 64,
          account: 'Thunder',
          accountName: 'Thunder',
          amountSats: 2000,
          feeSats: 1000,
          mainchainFeeSats: 1,
          time: null,
          pending: true,
          status: '',
          tone: SailStatusTone.warning,
          slot: 9,
        ),
    ];
    for (final [header, ...rows] in [
      movesCsvRows(moves),
      entriesCsvRows(chainEntries([_chainTx('1', -5002)], moves, 9)),
    ]) {
      expect(rows.map((row) => row[header.indexOf('Fee (sats)')]), ['1000', '']);
    }
  });

  test('a deposit has its fee one time in the CSV', () {
    const deposit = ActivityItem(
      id: 'deposit:1',
      kind: ActivityKind.deposit,
      txid: '1',
      account: bitcoinAccountKey,
      accountName: 'eCash',
      amountSats: 20000,
      feeSats: 1000,
      time: null,
      pending: false,
      status: 'Confirmed',
      tone: SailStatusTone.success,
      slot: 9,
    );
    for (final [header, row] in [
      movesCsvRows([deposit]),
      entriesCsvRows(chainEntries(const [], [deposit], 9)),
    ]) {
      expect(row[header.indexOf('Fee (sats)')], '1000');
      expect(row[header.indexOf('Mainchain fee (sats)')], isEmpty);
    }
  });

  test('a row follows each fee increase to the row that took its place', () {
    const replaced = {'a': 'b', 'b': 'c', 'x': 'y', 'y': 'x'};
    expect(replacedId('deposit:a', {'deposit:c'}.contains, replaced), 'deposit:c');
    expect(replacedId('tx:q', {'tx:c'}.contains, replaced), 'tx:q');
    expect(replacedId('tx:x', {'tx:c'}.contains, replaced), isNotNull);
  });

  testWidgets('the receipt of a deposit copies its outpoint and shows both units', (tester) async {
    final deposit = ActivityItem(
      id: 'deposit:${'1' * 64}',
      kind: ActivityKind.deposit,
      txid: '1' * 64,
      account: bitcoinAccountKey,
      accountName: 'eCash',
      toAccountName: 'Thunder',
      amountSats: 20000,
      time: null,
      pending: false,
      status: 'Confirmed',
      tone: SailStatusTone.success,
      slot: 9,
    );
    await pumpModern(
      tester,
      MoveReceipt(item: deposit, chainTx: _chainTx('1', 20000), close: () async {}),
      size: const Size(500, 900),
    );
    expect(find.text(formatSatoshis(20000)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('modern_panel_menu')));
    await tester.pumpAndSettle();
    expect(find.text('Copy Outpoint'), findsOneWidget);
  });

  group('an unconfirmed deposit', () {
    final waiting = ActivityItem(
      id: 'deposit:${'1' * 64}',
      kind: ActivityKind.deposit,
      txid: '1' * 64,
      account: bitcoinAccountKey,
      accountName: 'eCash',
      toAccountName: 'Thunder',
      amountSats: 20000,
      time: null,
      pending: true,
      status: 'Unconfirmed',
      tone: SailStatusTone.warning,
      address: 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx',
      slot: 9,
    );

    testWidgets('that the user canceled is no longer in Your history', (tester) async {
      final accounts = AccountsProvider.fixed(accounts: const [], activity: [waiting]);
      GetIt.I
        ..unregister<AccountsProvider>()
        ..registerSingleton<AccountsProvider>(accounts);
      await pumpModern(
        tester,
        LiveMoveReceipt(move: waiting, close: () async {}),
        size: const Size(500, 900),
      );
      expect(find.text('No Longer in This Wallet'), findsNothing);
      accounts
        ..activity = const []
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('No Longer in This Wallet'), findsOneWidget);
      expect(find.text('You cannot cancel a deposit.'), findsNothing);
    });

    testWidgets('a withdrawal that its node drops after the payout shows the payout', (tester) async {
      final open = mergeActivity(
        bitcoin: const [],
        sidechains: [
          SidechainHistory(
            key: 'bitassets',
            name: 'BitAssets',
            slot: 4,
            withdrawals: [
              WithdrawalFacts(
                outpoint: '${'6' * 64}:0',
                mainAddress: ownAddress,
                valueSats: 20000,
                mainFeeSats: 1000,
                bundleId: '7' * 64,
                bundleStatus: BundleStatus.pending,
                votes: 3,
                voteThreshold: 5,
              ),
            ],
          ),
        ],
      ).single;
      final history = _Bundles();
      final before = withdrawalHistoryFor;
      withdrawalHistoryFor = (_) => history;
      addTearDown(() => withdrawalHistoryFor = before);
      final accounts = AccountsProvider.fixed(accounts: const [], activity: [open]);
      GetIt.I
        ..unregister<AccountsProvider>()
        ..registerSingleton<AccountsProvider>(accounts);
      await pumpModern(
        tester,
        LiveMoveReceipt(move: open, close: () async {}),
        size: const Size(500, 900),
      );
      final waiting = moveReceiptSteps(open).last;
      expect(find.text(waiting.detail), findsWidgets);
      history.paid = '7' * 64;
      accounts
        ..activity = const []
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text(waiting.detail), findsNothing);
      expect(find.textContaining('901'), findsWidgets);
    });

    test('has a note only once a block holds it', () {
      ActivityItem at(int confirmations) => mergeActivity(
        bitcoin: [
          _tx('1', sent: 21000)
            ..confirmations = confirmations
            ..depositRequest = DepositRequest(slot: 9),
        ],
        sidechains: [
          const SidechainHistory(
            key: 'thunder',
            name: 'Thunder',
            slot: 9,
            live: true,
            transactions: [],
            withdrawals: [],
          ),
        ],
      ).single;
      expect(moveReceiptNote(at(0)), isNull);
      expect(moveReceiptNote(at(1)), 'You cannot cancel a deposit.');
    });

    test('is unconfirmed on the page of its sidechain too', () {
      expect(chainEntries(const [], [waiting], 9).single.unconfirmed, isTrue);
      expect(chainEntries(const [], [_payout('1', 20000)], 9).single.unconfirmed, isFalse);
    });

    testWidgets('that the wallet can replace does not say that it is final', (tester) async {
      final model = OverviewViewModel();
      await pumpModern(
        tester,
        MoveReceipt(item: waiting, tx: _tx('1', sent: 21000)..confirmations = 0, model: model, close: () async {}),
        size: const Size(500, 900),
      );
      expect(find.text('Bump Fee'), findsOneWidget);
      expect(find.text('You cannot cancel a deposit.'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      model.dispose();
      await tester.pump(const Duration(minutes: 1));
    });

    test('has a match for the address as the app shows it, and as the node has it', () {
      expect(moveMatches(waiting, displayAddress(waiting.address!)), isTrue);
      expect(moveMatches(waiting, waiting.address!), isTrue);
      expect(moveMatches(waiting, 'bc1qother'), isFalse);
    });
  });

  test('the CSV has no fee for a received sidechain transaction, whose sender paid it', () {
    final [header, received, sent] = entriesCsvRows(
      chainEntries([_chainTx('1', 5000, fee: 0.0000012), _chainTx('2', -5000, fee: 0.0000012)], const [], 9),
    );
    expect(received[header.indexOf('Fee (sats)')], isEmpty);
    expect(sent[header.indexOf('Fee (sats)')], '120');
  });

  testWidgets('the receipt of a received sidechain transaction has no fee', (tester) async {
    await pumpModern(
      tester,
      ChainTransactionReceipt(
        tx: _chainTx('1', 5000, fee: 0.0000012),
        slot: 9,
        close: () async {},
        openTransaction: null,
      ),
      size: const Size(500, 900),
    );
    expect(find.text('Fee'), findsNothing);
  });

  testWidgets('the receipt of a withdrawal takes an untold fee from the debit, and copies the debit', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    final move = _payout('1', 20000, feeSats: 0);
    final cost = -(move.amountSats + move.mainchainFeeSats + 77);
    final entry = chainEntries([_chainTx('1', cost.toDouble())], [move], 9).single;
    expect((move.feeSats, entry.sats), (0, cost));
    await pumpModern(
      tester,
      MoveReceipt(item: move, sats: entry.sats, chainTx: entry.chainTx, close: () async {}),
      size: const Size(500, 900),
    );
    expect(find.text('Sidechain Fee'), findsOneWidget);
    expect(find.text(GetIt.I.get<FormatterProvider>().formatSats(77)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('modern_panel_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy Amount'));
    await tester.pumpAndSettle();
    expect(copied, ['-${walletAmountText(-cost)}']);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('the receipt of a withdrawal copies the outpoint of the withdrawal, not of its change', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    await pumpModern(
      tester,
      MoveReceipt(item: _payout('1', 20000), chainTx: sideTx('1' * 64, -31000, vout: 1), close: () async {}),
      size: const Size(500, 900),
    );
    await tester.tap(find.byKey(const ValueKey('modern_panel_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy Outpoint'));
    await tester.pump(const Duration(seconds: 5));
    expect(copied, ['${'1' * 64}:0']);
  });

  testWidgets('an empty card that loads shows a skeleton', (tester) async {
    final source = ActivitySource(
      changes: ValueNotifier(0),
      read: () => const [],
      loading: () => true,
      error: () => null,
      export: (_, _) async {},
      receipt: (context, entry, close) => const SizedBox(),
    );
    await pumpModern(tester, ActivityCard(source: source, onSeeAll: () async {}));
    expect(
      find.descendant(of: find.byType(SailSkeletonizer), matching: find.text('No activity yet')),
      findsOneWidget,
    );
  });

  testWidgets('a withdrawal receipt shows and copies the address in its display form', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    const node = 'bcrt1qvx7nwqp6cpqgl33m40fmk55zhh29e849f3uv69';
    final shown = displayAddress(node);
    await pumpModern(
      tester,
      MoveReceipt(
        item: _payout('1', 20000, address: node),
        close: () async {},
      ),
      size: const Size(500, 900),
    );
    expect(find.textContaining('bcrt1'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('modern_panel_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy Address'));
    await tester.pump(const Duration(seconds: 5));
    expect(copied, [shown]);
  });

  testWidgets('an open receipt follows a sent row that becomes a withdrawal', (tester) async {
    final changes = ValueNotifier(0);
    var entries = chainEntries([_chainTx('1', -31000)], const [], 9);
    final source = ActivitySource(
      changes: changes,
      read: () => entries,
      loading: () => false,
      error: () => null,
      export: (_, _) async {},
      receipt: (context, entry, close) => Text(entry.title, textDirection: TextDirection.ltr),
    );
    await pumpModern(
      tester,
      ModernColumns(
        child: Builder(
          builder: (context) => ModernLink('open', onTap: () => source.open(context, entries.single)),
        ),
      ),
      size: const Size(1200, 800),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Sent'), findsOneWidget);
    entries = chainEntries([_chainTx('1', -31000)], [_payout('1', 20000)], 9);
    changes.value++;
    await tester.pumpAndSettle();
    expect(find.textContaining('Withdrawal to'), findsOneWidget);
  });

  test('an unconfirmed row is gone when the whole history does not have it', () async {
    ActivityEntry entry(int confirmations) => ActivityEntry(
      id: 'tx:a',
      type: ActivityEntryType.sent,
      title: 'Sent',
      sats: -1,
      time: null,
      tx: _tx('a', received: 1)..confirmations = confirmations,
    );
    final gone = entry(0).asGone();
    expect(gone.tx!.abandoned, isTrue);
    expect(transactionSteps(gone.tx!, time: '').last.state, ReceiptStepState.failed);
    expect((entry(0).unconfirmed, entry(3).unconfirmed), (true, false));
  });

  testWidgets('an open receipt says that its transaction left the wallet', (tester) async {
    final changes = ValueNotifier(0);
    var entries = chainEntries([sideTx('1' * 64, -31000, confirmations: 0)], const [], 9);
    var complete = false;
    final source = ActivitySource(
      changes: changes,
      read: () => entries,
      loading: () => false,
      error: () => null,
      complete: (_) => complete,
      export: (_, _) async {},
      receipt: (context, entry, close) => ChainTransactionReceipt(
        tx: entry.chainTx!,
        slot: 9,
        gone: entry.gone,
        close: close,
        openTransaction: null,
      ),
    );
    await pumpModern(
      tester,
      ModernColumns(
        child: Builder(
          builder: (context) => ModernLink('open', onTap: () => source.open(context, entries.single)),
        ),
      ),
      size: const Size(1200, 800),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    entries = const [];
    changes.value++;
    await tester.pumpAndSettle();
    expect(find.text('Waits for the next block'), findsOneWidget, reason: 'the history is not complete');
    complete = true;
    changes.value++;
    await tester.pumpAndSettle();
    expect(find.text('No Longer in This Wallet'), findsOneWidget);
  });

  test('a withdrawal of a chain that lists no transactions exists already', () {
    const facts = WithdrawalFacts(outpoint: 'a:0', mainAddress: 'bc1q', valueSats: 4000, mainFeeSats: 1000);
    final item = mergeActivity(
      bitcoin: const [],
      sidechains: const [
        SidechainHistory(
          key: 'photon',
          name: 'Photon',
          slot: 99,
          live: true,
          transactions: [],
          withdrawals: [facts],
        ),
      ],
    ).single;
    final steps = moveReceiptSteps(item);
    expect((steps[0].state, steps[1].state), (ReceiptStepState.done, ReceiptStepState.current));
  });

  group('a withdrawal whose bundle failed', () {
    ActivityItem withdrawal(String txid, {String? bundle, BundleStatus? status}) => ActivityItem(
      id: 'w:$txid',
      kind: ActivityKind.withdrawal,
      txid: txid,
      account: Thunder().registryKey,
      accountName: 'Thunder',
      amountSats: 4000,
      mainchainFeeSats: 1000,
      time: txid.startsWith('1') ? DateTime(2026, 11, 2) : null,
      pending: true,
      status: 'state of $txid',
      tone: SailStatusTone.warning,
      address: ownAddress,
      slot: 9,
      withdrawal: WithdrawalFacts(
        outpoint: '$txid:0',
        mainAddress: ownAddress,
        valueSats: 4000,
        mainFeeSats: 1000,
        bundleId: bundle,
        bundleStatus: status,
      ),
    );
    final first = withdrawal('1' * 64, bundle: '2' * 64, status: BundleStatus.failed);

    test('counts one time, and says that it waits for a new bundle', () {
      final moves = followReturns([withdrawal('2' * 64), first]);
      expect(moves, [first]);
      final entry = chainEntries([_chainTx('1', -5100)], moves, 9).single;
      expect((entry.sats, entry.state), (-5100, 'Waits for a new bundle'));
    });

    test('shows no votes of a bundle that never reached L1', () {
      final stale = withdrawal('1' * 64, bundle: '2' * 64, status: BundleStatus.pending);
      final row = followReturns([withdrawal('2' * 64), stale]).single;
      expect((row.id, row.status, row.withdrawal!.bundleId), (stale.id, 'state of ${'2' * 64}', null));
    });

    test('follows its new bundle, also when that one fails too', () {
      final moves = followReturns([
        first,
        withdrawal('2' * 64, bundle: '3' * 64, status: BundleStatus.failed),
        withdrawal('3' * 64, bundle: '4' * 64, status: BundleStatus.pending),
      ]);
      expect(moves.single.id, first.id);
      expect(moves.single.time, first.time);
      expect(moves.single.withdrawal!.bundleId, '4' * 64);
    });

    test('counts one time when the new bundle has the id of the old one', () {
      for (final status in [BundleStatus.pending, BundleStatus.paidOut]) {
        final moves = followReturns([
          withdrawal('2' * 64, bundle: '2' * 64, status: status),
          withdrawal('1' * 64, bundle: '2' * 64, status: status),
        ]);
        expect(moves.single.id, first.id);
        expect(moves.single.withdrawal!.bundleStatus, status);
      }
    });

    test('two equal withdrawals of one bundle stay two rows', () {
      final other = withdrawal('1${'5' * 63}', bundle: '2' * 64, status: BundleStatus.failed);
      final moves = followReturns([first, other, withdrawal('2' * 64)]);
      expect(moves.where((m) => m.txid.startsWith('1')), hasLength(2));
    });
  });

  test('a search takes the amount as a row shows it', () {
    final entry = _entry('Sent', -5100);
    for (final query in ['-5 100', '5 100', '5100']) {
      expect(entry.matches(query), isTrue, reason: query);
    }
    expect(entry.matches('-4 000'), isFalse);
    expect(entry.matches('+5 100'), isFalse);
    expect(_entry('Received', 5100).matches('+5 100'), isTrue);
    expect(_entry('Received', 5100).matches('-5 100'), isFalse, reason: 'the sign names the direction');
    expect(_entry('Plan -5', 1).matches('-5'), isTrue);
  });

  test('a search takes the amount of a payment without its fee', () {
    final sent = l1Entries([_tx('a', sent: 25000282, fee: 282)..sentSatoshi = Int64(25000000)], const []).single;
    expect(sent.matches('-25000000'), isTrue);
    expect(sent.matches('+25000000'), isFalse);
    final onChain = chainEntries([_chainTx('1', -5100, fee: 0.000001)], const [], 9).single;
    expect(onChain.matches('-5000'), isTrue);
  });

  test('the history keeps the withdrawals of a stopped chain, and a row with no time comes last', () {
    final (stopped, dated) = (_payout('1', 5000), _payout('2', 6000));
    final accounts = AccountsProvider.fixed(
      accounts: const [],
      activity: [dated],
      stoppedActivity: {
        9: [stopped],
      },
    );
    expect(accounts.history, [stopped]);

    final photon = mergeActivity(
      bitcoin: const [],
      sidechains: [
        const SidechainHistory(
          key: 'photon',
          name: 'Photon',
          slot: 3,
          withdrawals: [
            WithdrawalFacts(
              outpoint: 'p:0',
              mainAddress: ownAddress,
              valueSats: 1,
              mainFeeSats: 1,
              bundleId: 'b',
              bundleStatus: BundleStatus.paidOut,
            ),
          ],
        ),
      ],
    ).single;
    expect(photon.time, isNull);
    final lines = groupActivity([photon, dated], DateTime(2026, 11, 2), noTime: noTimeGroup);
    expect(lines.map((line) => line.heading ?? line.item!.id), ['Today', dated.id, noTimeGroup, photon.id]);
  });

  test('withdrawals with no time keep one order, whatever order the node lists them in', () {
    ActivityItem move(String id, int? height) => ActivityItem(
      id: id,
      kind: ActivityKind.withdrawal,
      txid: id,
      account: 'photon',
      accountName: 'Photon',
      amountSats: 1,
      time: null,
      pending: false,
      status: 'Paid out',
      tone: SailStatusTone.success,
      slot: 3,
      withdrawal: WithdrawalFacts(
        outpoint: '$id:0',
        mainAddress: ownAddress,
        valueSats: 1,
        mainFeeSats: 1,
        bundleHeight: height,
      ),
    );
    final moves = [
      move('new', null),
      for (var i = 10; i < 50; i++) move('a$i', 200),
      move('old', 100),
    ];
    final ids = [for (final move in moves) move.id];
    for (var seed = 0; seed < 5; seed++) {
      final shuffled = [...moves]..shuffle(Random(seed));
      expect(followReturns(shuffled).map((move) => move.id), ids);
      final lines = groupActivity(shuffled, DateTime(2026, 11, 2), noTime: noTimeGroup);
      expect([for (final line in lines) ?line.item?.id], ids);
    }
  });

  test('a vote passes with more than the threshold', () {
    expect(voteProgress(5, 5), lessThan(1));
    expect(voteProgress(6, 5), 1);
    expect(voteProgress(0, 0), isNull);
    expect(payoutEstimate(5, 5), 'In 10 minutes or more');
    expect(payoutEstimate(6, 5), 'In the next blocks');
  });

  test('a withdrawal takes at least one block for each vote that it needs', () {
    expect(withdrawalDuration(5), '60 to 100 minutes');
    expect(withdrawalDuration(6048), '6 to 12 weeks');
  });

  test('a deposit that another wallet paid for is a deposit', () {
    final entry = chainEntries([sideTx('a' * 64, 5000, category: 'deposit')], const [], 9).single;
    expect(entry.type, ActivityEntryType.deposit);
    expect(entry.title, 'Deposit from eCash');
    expect(entry.sats, 5000);
  });

  testWidgets('a withdrawal that no block holds is a withdrawal', (tester) async {
    final tx = sideTx('a' * 64, -31000, category: 'withdrawal', confirmations: 0);
    final entry = chainEntries([tx], const [], 9).single;
    expect(
      (entry.type, entry.title, entry.state),
      (ActivityEntryType.withdrawal, 'Withdrawal to eCash', 'Unconfirmed'),
    );
    expect(entry.icon, SailSVGAsset.arrowRightLeft);
    await pumpModern(
      tester,
      ChainTransactionReceipt(tx: tx, slot: 9, close: () async {}, openTransaction: null),
      size: const Size(500, 900),
    );
    expect(find.textContaining('Withdrawal of'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('modern_panel_menu')));
    await tester.pumpAndSettle();
    expect(find.text('Copy TXID'), findsOneWidget);
    expect(find.text('Copy Amount'), findsOneWidget);
    expect(find.text('Copy Outpoint'), findsNothing, reason: 'the transaction names only its change');
  });

  testWidgets('a withdrawal receipt names the payout and the mainchain fee apart', (tester) async {
    final tx = sideTx('a' * 64, -1010500, category: 'withdrawal', fee: 0.000005);
    await pumpModern(
      tester,
      ChainTransactionReceipt(
        tx: tx,
        slot: 9,
        close: () async {},
        openTransaction: null,
        readWithdrawals: () async => [
          MyWithdrawal(outpoint: '${'a' * 64}:0', mainAddress: 'tb1q', valueSats: 1000000, mainFeeSats: 10000),
          MyWithdrawal(outpoint: '${'b' * 64}:0', mainAddress: 'tb1q', valueSats: 7, mainFeeSats: 7),
        ],
      ),
      size: const Size(500, 900),
    );
    await tester.pumpAndSettle();

    final formatter = GetIt.I.get<FormatterProvider>();
    expect(find.text('Withdrawal of ${formatter.formatSats(1000000)}'), findsOneWidget);
    expect(find.text(formatter.formatSats(10000)), findsOneWidget);
    expect(find.text(formatter.formatSats(500)), findsOneWidget);
  });

  test('a lost bid does not wait for a block', () {
    final tx = _tx('b', sent: 5000)
      ..confirmations = 0
      ..bmmBid = BmmBid(slot: 9, lost: true);
    final steps = transactionSteps(tx, time: '');
    expect(steps.last.state, ReceiptStepState.failed);
    expect(steps.map((s) => s.detail), isNot(contains('Waits for the next block')));
  });

  test('a dropped deposit ends its history', () {
    final item = mergeActivity(
      bitcoin: [
        _tx('d', sent: 5000)
          ..confirmations = 0
          ..abandoned = true
          ..depositRequest = DepositRequest(slot: 9),
      ],
      sidechains: const [],
    ).single;
    final steps = moveReceiptSteps(item);
    expect(steps.map((s) => s.title), ['Deposit Created', 'Abandoned']);
    expect(steps.last.state, ReceiptStepState.failed);
    expect(moveReceiptNote(item), abandonedHint);
  });

  test('a withdrawal takes its amount and both fees from the sidechain', () {
    expect(chainEntries(const [], [_payout('1', 20000)], 9).single.sats, -31000);
  });

  test('an abandoned deposit keeps its state in the list and in the CSV', () {
    final entry = chainEntries(const [], [
      ActivityItem(
        id: 'd',
        kind: ActivityKind.deposit,
        txid: 'd' * 64,
        account: bitcoinAccountKey,
        accountName: 'eCash',
        amountSats: 5000,
        time: DateTime(2026, 11, 2),
        pending: false,
        status: 'Abandoned',
        tone: SailStatusTone.error,
        slot: 9,
      ),
    ], 9).single;
    expect((entry.state, entry.muted), ('Abandoned', true));
    final rows = entriesCsvRows([entry]);
    expect(rows.last[rows.first.indexOf('Status')], 'Abandoned');
  });

  test('the CSV has both fees of a withdrawal', () {
    final [header, row] = entriesCsvRows(chainEntries(const [], [_payout('1', 20000)], 9));
    expect(row[header.indexOf('Fee (sats)')], '1000');
    expect(row[header.indexOf('Mainchain fee (sats)')], '10000');
  });

  test('the rows sort by each key, and equal rows stand newest first', () {
    final entries = [
      _entry('Rent', -300, time: DateTime(2026, 1, 1)),
      _entry('alice', 900, time: DateTime(2026, 1, 3)),
      _entry('Salary', 300, time: DateTime(2026, 1, 2)),
      _entry('Old', 100),
    ];
    List<String> by(ActivitySort sort, bool ascending) => [
      for (final e in sortEntries(entries, sort, ascending: ascending)) e.title,
    ];
    expect(by(ActivitySort.date, false), ['alice', 'Salary', 'Rent', 'Old']);
    expect(by(ActivitySort.date, true), ['Old', 'Rent', 'Salary', 'alice']);
    expect(by(ActivitySort.title, true), ['alice', 'Old', 'Rent', 'Salary']);
    expect(by(ActivitySort.amount, false), ['alice', 'Salary', 'Rent', 'Old']);
  });

  test('a deposit with no credit is not paid out', () {
    ReceiptStep last(int? credit) => moveReceiptSteps(
      ActivityItem(
        id: 'd',
        kind: ActivityKind.deposit,
        txid: 'd' * 64,
        account: bitcoinAccountKey,
        accountName: 'eCash',
        toAccountName: 'Thunder',
        amountSats: 5000,
        time: DateTime(2026, 11, 2),
        pending: false,
        status: 'Confirmed',
        tone: SailStatusTone.success,
        confirmations: 9,
        creditConfirmations: credit,
        slot: 9,
      ),
    ).last;
    expect(last(null).state, ReceiptStepState.current);
    expect(last(null).detail, 'BitWindow cannot see this wallet on Thunder');
    expect(last(4).state, ReceiptStepState.done);
  });

  ActivitySource source(List<ActivityEntry> entries) => ActivitySource(
    changes: ChangeNotifier(),
    read: () => entries,
    loading: () => false,
    error: () => null,
    export: (_, _) async {},
    receipt: (context, entry, close) => ModernReceipt(
      close: close,
      icon: SailSVGAsset.arrowUp,
      color: Colors.orange,
      title: 'Receipt',
      address: ownAddress,
    ),
  );

  testWidgets('the menu sorts the list, and another wallet closes the receipt', (tester) async {
    final entries = [
      _entry('Rent', -300, time: DateTime(2026, 1, 1)),
      _entry('Bonus', 900, time: DateTime(2026, 1, 3)),
      _entry('Waits', 500, pending: true),
    ];
    await pumpModern(
      tester,
      Padding(
        padding: modernDesktopInsets,
        child: ActivityView(source: source(entries)),
      ),
      size: const Size(1208, 900),
    );
    await tester.pumpAndSettle();
    double y(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(y('Waits') < y('Bonus') && y('Bonus') < y('Rent'), isTrue);

    await tester.tap(find.byKey(const ValueKey('list_filter')));
    await tester.pumpAndSettle();
    await modernShot('activity-menu');
    await tester.tap(find.text('Sort by Title'));
    await tester.pumpAndSettle();
    expect(y('Bonus') < y('Rent') && y('Rent') < y('Waits'), isTrue);
    expect(find.text('Pending'), findsNothing);

    await tester.tap(find.text('Rent'));
    await tester.pumpAndSettle();
    expect(find.text('Receipt'), findsOneWidget);
    await modernShot('activity-receipt');
    (GetIt.I.get<WalletReaderProvider>() as FakeWallets)
      ..activeWalletId = 'w2'
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Receipt'), findsNothing);
  });

  testWidgets('an open receipt follows a fee increase to the new transaction', (tester) async {
    var entries = [
      ActivityEntry(
        id: 'tx:old',
        type: ActivityEntryType.sent,
        title: 'old',
        sats: -1,
        time: null,
        tx: WalletTransaction(txid: 'old'),
      ),
    ];
    final changes = ChangeNotifier();
    final follows = ActivitySource(
      changes: changes,
      read: () => entries,
      loading: () => false,
      error: () => null,
      export: (_, _) async {},
      receipt: (context, entry, close) => ModernPanel(close: close, children: [Text('receipt ${entry.txid}')]),
      replacements: () => {'old': 'mid', 'mid': 'new'},
    );
    await pumpModern(tester, ActivityView(source: follows), size: const Size(1208, 900));
    await tester.tap(find.text('old'));
    await tester.pumpAndSettle();
    expect(find.text('receipt old'), findsOneWidget);
    entries = [
      ActivityEntry(
        id: 'tx:new',
        type: ActivityEntryType.sent,
        title: 'new',
        sats: -1,
        time: null,
        tx: WalletTransaction(txid: 'new'),
      ),
    ];
    changes.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('receipt new'), findsOneWidget);
  });

  testWidgets('a transaction that only pays its fee says so', (tester) async {
    final model = OverviewViewModel();
    await pumpModern(
      tester,
      TransactionReceipt(
        tx: _tx('a', sent: 50000000, received: 50000000, fee: 282),
        title: 'Sent',
        model: model,
        close: () async {},
      ),
      size: const Size(400, 800),
    );
    await tester.pumpAndSettle();
    expect(find.text('Paid 0.0000,0282 ECX in fees'), findsOneWidget);
    expect(find.text('To'), findsOneWidget);
    expect(find.text(ownAddress), findsOneWidget);
    await modernShot('receipt-fee-only');
    await tester.pumpWidget(const SizedBox());
    model.dispose();
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a payment to more than one address names each one with its amount', (tester) async {
    final model = OverviewViewModel();
    final payments = [
      for (var i = 0; i < 8; i++) TransactionPayment(address: 'bc1qrecipient$i' * 3, amountSats: Int64(1000 + i)),
    ];
    final tx = _tx('a', sent: 8028, fee: 100, address: payments.first.address)..payments.addAll(payments);
    await pumpModern(
      tester,
      TransactionReceipt(tx: tx, title: 'Sent', model: model, close: () async {}),
      size: const Size(384, 1400),
    );
    expect(find.text('Sent 0.0000,8028 ECX to 8 recipients'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('modern_panel_menu')));
    await tester.pumpAndSettle();
    expect(find.text('Copy Addresses'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.text('0.0000,1007 ECX'), findsOneWidget);
    await modernShot('receipt-recipients');
    model.dispose();
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a sidechain payment with no known fee says that the amount has it', (tester) async {
    await pumpModern(
      tester,
      ChainTransactionReceipt(tx: _chainTx('1', -5100), slot: 9, close: () async {}, openTransaction: null),
      size: const Size(400, 800),
    );
    expect(find.text('Part of the amount'), findsOneWidget);
    expect(tester.widget<ModernButton>(find.byType(ModernButton)).onPressed, isNull);
  });

  testWidgets('a panel keeps its state under another one', (tester) async {
    await pumpModern(
      tester,
      ModernPanelStack(
        home: (context) => Column(
          children: [
            const TextField(key: ValueKey('kept')),
            TextButton(
              onPressed: () => ModernPanelStack.of(context).push(
                (context) => ModernPanel(close: () async {}, children: const [Text('over')]),
              ),
              child: const Text('push'),
            ),
          ],
        ),
      ),
      size: const Size(400, 800),
    );
    await tester.enterText(find.byKey(const ValueKey('kept')), 'half typed');
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    expect(find.text('over'), findsOneWidget);
    expect(find.text('half typed'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('modern_panel_back')));
    await tester.pumpAndSettle();
    expect(find.text('half typed'), findsOneWidget);
  });

  testWidgets('a tap on the address of a receipt copies it with no spaces, and shows Copied', (tester) async {
    final copied = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text']);
      }
      return null;
    });
    await pumpModern(
      tester,
      Builder(builder: (context) => source(const []).receipt(context, _entry('a', 1), () async {})),
      size: const Size(400, 800),
    );
    await tester.tap(find.byKey(const ValueKey('receipt_address')));
    await tester.pump();
    expect(copied, [ownAddress]);
    expect(find.text('Copied'), findsOneWidget, reason: 'the address shows Copied in its place');
    expect(find.text('Address copied to clipboard'), findsNothing);
    await tester.pump(copiedTime);
    expect(find.text('Copied'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a resize keeps the state of the page', (tester) async {
    await pumpModern(
      tester,
      const ModernColumns(child: TextField(key: ValueKey('page'))),
      size: const Size(1200, 800),
    );
    await tester.enterText(find.byKey(const ValueKey('page')), 'half typed');
    SailStyleValues.phoneLayoutOverride = true;
    tester.view.physicalSize = const Size(600, 800);
    tester.element(find.byType(ModernColumns)).markNeedsBuild();
    await tester.pumpAndSettle();
    expect(find.text('half typed'), findsOneWidget);
  });

  testWidgets('a resize keeps the state of the panel, also in the sheet of a phone', (tester) async {
    Widget page() => ModernColumns(
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () => ModernColumns.show(context, (context, close) => const TextField(key: ValueKey('kept'))),
          child: const Text('open'),
        ),
      ),
    );
    await pumpModern(tester, page(), size: const Size(1200, 800));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('kept')), 'half typed');
    for (final width in [800.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      expect(find.text('half typed'), findsOneWidget);
    }

    SailStyleValues.phoneLayoutOverride = true;
    tester.view.physicalSize = const Size(600, 800);
    tester.element(find.byType(ModernColumns)).markNeedsBuild();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('half typed'), findsOneWidget);
    expect(find.descendant(of: find.byType(ModernColumns), matching: find.byKey(const ValueKey('kept'))), findsNothing);
  });

  testWidgets('a panel waits under an open dialog when the window gets narrow', (tester) async {
    late BuildContext panel;
    await pumpModern(
      tester,
      ModernColumns(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => ModernColumns.show(
              context,
              (context, close) => Builder(
                builder: (context) {
                  panel = context;
                  return const Text('Panel');
                },
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
      size: const Size(1200, 800),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    unawaited(showDialog<void>(context: panel, builder: (_) => const Text('Dialog')));
    await tester.pumpAndSettle();
    SailStyleValues.phoneLayoutOverride = true;
    tester.view.physicalSize = const Size(600, 800);
    tester.element(find.byType(ModernColumns)).markNeedsBuild();
    await tester.pumpAndSettle();
    expect(find.text('Panel'), findsNothing);
    expect(find.text('Dialog'), findsOneWidget);
    Navigator.of(tester.element(find.text('Dialog'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Panel'), findsOneWidget);
  });

  for (final phonePage in [false, true]) {
    testWidgets('another wallet closes the panel of a phone, under a dialog too, page: $phonePage', (tester) async {
      final wallets = FakeWallet();
      GetIt.I
        ..unregister<WalletReaderProvider>()
        ..registerSingleton<WalletReaderProvider>(wallets);
      late BuildContext panel;
      await pumpModern(
        tester,
        ModernColumns(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => ModernColumns.show(
                context,
                phonePage: phonePage,
                ofWallet: true,
                (context, close) => Builder(
                  builder: (context) {
                    panel = context;
                    return const Text('panel of w1');
                  },
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
        size: const Size(600, 800),
        phone: true,
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      showDialog<void>(context: panel, builder: (_) => const Text('dialog')).ignore();
      await tester.pumpAndSettle();
      wallets.open(testWalletData('w2', 'Savings'));
      await tester.pumpAndSettle();
      expect(find.text('panel of w1'), findsNothing);
      expect(find.text('dialog'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    });
  }
}
