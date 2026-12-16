import 'package:bitwindow/pages/wallet/wallet_consolidate.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/consolidation.dart';
import 'package:bitwindow/widgets/v2_details.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

import 'test_utils.dart';
import 'fake_address_book.dart';

final _wallet = WalletData(
  version: 1,
  master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
  l1: L1Wallet(mnemonic: ''),
  sidechains: const [],
  id: 'wallet',
  name: 'wallet',
  gradient: WalletGradient.fromWalletId('wallet'),
  createdAt: DateTime(2026),
  walletType: BinaryType.BINARY_TYPE_ENFORCER,
);

class _FakeTransactions extends ChangeNotifier implements TransactionProvider {
  @override
  List<UnspentOutput> utxos = [
    for (var i = 0; i < 3; i++)
      UnspentOutput(output: '${'$i' * 64}:0', valueSats: Int64(4000 + i), address: 'bcrt1q${'x' * 30}$i', safe: true),
  ];

  @override
  bool coinsRead = true;

  @override
  String? error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCoinSelection extends ChangeNotifier implements CoinSelectionProvider {
  @override
  bool isFrozen(String outpoint) => frozenOutpoints.contains(outpoint);

  Map<String, String> labels = {};

  @override
  String getLabel(String outpoint) => labels[outpoint] ?? '';

  @override
  Set<String> frozenOutpoints = {};

  @override
  String? error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConsolidation extends ChangeNotifier implements ConsolidationProvider {
  @override
  List<ConsolidationRun> runs = [
    ConsolidationRun(
      index: 0,
      outpoints: const ['a:0'],
      coinCount: 12,
      vbytes: 900,
      outputSats: 50000,
      status: ConsolidationRunStatus.pending,
    )..txid = 'ab' * 32,
    ConsolidationRun(index: 1, outpoints: const ['b:0'], coinCount: 8, vbytes: 600, outputSats: 30000),
  ];

  @override
  bool running = true;

  @override
  int sentCount = 1;

  @override
  int confirmedCount = 0;

  @override
  String? startBlockReason;

  final Set<ConsolidationRun> dropped = {};
  final List<ConsolidationRun> sentAgain = [];

  @override
  bool isDropped(ConsolidationRun run) => dropped.contains(run);

  @override
  Future<void> sendAgain(ConsolidationRun run) async => sentAgain.add(run);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet';

  @override
  WalletData? get activeWallet => _wallet;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDrafts extends ChangeNotifier implements PsbtDraftProvider {
  @override
  Set<String> get lockedOutpoints => {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_ECASH;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(WidgetTester tester, {required bool phone, Size? size}) async {
  SailStyleValues.phoneLayoutOverride = phone;
  await tester.pumpSailPage(const ConsolidateTab());
  final surface = phone ? const Size(390, 844) : size;
  if (surface != null) {
    await tester.binding.setSurfaceSize(surface);
  }
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(loadBundledFonts);

  setUp(() async {
    await GetIt.I.reset();
    await registerTestDependencies();
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<CoinSelectionProvider>(_FakeCoinSelection());
    GetIt.I.registerSingleton<ConsolidationProvider>(_FakeConsolidation());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());
    GetIt.I.registerSingleton<PsbtDraftProvider>(_FakeDrafts());
    GetIt.I.registerSingleton<AddressBookProvider>(FakeAddressBook());
  });

  tearDown(() async {
    SailStyleValues.phoneLayoutOverride = null;
    await GetIt.I.reset();
  });

  testWidgets('on a phone the cards stack and the slider spans the card without step dots', (tester) async {
    await _pump(tester, phone: true);

    expect(tester.takeException(), isNull);
    final limit = tester.getRect(find.text('Coin size limit'));
    final coins = tester.getRect(find.text('Coins').first);
    final plan = tester.getRect(find.text('Plan'));
    expect(coins.top, greaterThan(limit.bottom));
    expect(plan.top, greaterThan(coins.bottom));

    final slider = find.byType(SailSlider);
    expect(tester.widget<SailSlider>(slider).showSteps, isFalse);
    expect(tester.widget<SailSlider>(slider).trackColor, isNotNull);
    final value = tester.getRect(find.text(GetIt.I<FormatterProvider>().formatSats(100000)));
    expect(value.top, greaterThan(tester.getRect(slider).bottom), reason: 'the limit shows under the slider');
    final hide = tester.getRect(find.widgetWithText(SailButton, 'Hide frozen (0)'));
    final clear = tester.getRect(find.widgetWithText(SailButton, 'Clear'));
    final coinsCard = tester.getRect(find.ancestor(of: find.text('Hide frozen (0)'), matching: find.byType(SailCard)));
    final pad = SailTheme.of(tester.element(slider)).chrome.density.cardPadding;
    expect(hide.left, closeTo(coinsCard.left + pad, 1));
    expect(clear.right, closeTo(coinsCard.right - pad, 1));
    expect(find.byType(SailCheckbox), findsNWidgets(3), reason: 'one per coin, none in the card head');
    final runs = tester.getRect(find.text('Consolidation runs'));
    expect(runs.top, greaterThan(coins.bottom));
    expect(plan.top, greaterThan(runs.bottom));
    final card = tester.getRect(find.ancestor(of: slider, matching: find.byType(SailCard)).first);
    expect(tester.getSize(slider).width, closeTo(card.width - 2 * pad, 1));
  });

  testWidgets('on a phone each run is a two-line row with Show at the right', (tester) async {
    await _pump(tester, phone: true);

    final formatter = GetIt.I<FormatterProvider>();
    final amount = tester.getRect(find.text('1 of 2 · 12 coins'));
    final detail = tester.getRect(find.text('${formatter.formatSats(50000)} · In the mempool'));
    expect(detail.top, greaterThan(amount.bottom - 1));
    expect(detail.left, amount.left);
    expect(tester.getRect(find.widgetWithText(SailButton, 'Show')).left, greaterThan(amount.right));
    expect(find.widgetWithText(SailButton, 'Stop'), findsOneWidget);
  });

  testWidgets('the desktop keeps the plan at the side and the run columns', (tester) async {
    await _pump(tester, phone: false);

    final limit = tester.getRect(find.text('Coin size limit'));
    final plan = tester.getRect(find.text('Plan'));
    expect(plan.left, greaterThan(limit.right));
    expect(tester.widget<SailSlider>(find.byType(SailSlider)).showSteps, isTrue);
    expect(find.text('1 of 2'), findsOneWidget);
  });

  testWidgets('the desktop Coins card shows the value column, a short address and a failed read', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, phone: false, size: const Size(1024, 700));

    final card = tester.getRect(find.ancestor(of: find.text('Coins').first, matching: find.byType(SailCard)).first);
    final value = tester.getRect(find.text(splitAmountUnit(GetIt.I<FormatterProvider>().formatSats(4000)).$1).last);
    expect(value.right, lessThanOrEqualTo(card.right), reason: 'the value column shows in the card');
    expect(find.text('bcrt1q${'x' * 30}0'), findsNothing);
    expect(find.text(shortenId('bcrt1q${'x' * 30}0')), findsOneWidget);

    (GetIt.I<TransactionProvider>() as _FakeTransactions)
      ..error = 'list unspent: connection refused'
      ..notifyListeners();
    await tester.pump();
    expect(find.textContaining('connection refused'), findsOneWidget);
  });

  testWidgets('before the coins read, the tab does not say the wallet holds no coins', (tester) async {
    final transactions = GetIt.I<TransactionProvider>() as _FakeTransactions
      ..utxos = []
      ..coinsRead = false;
    await _pump(tester, phone: false);

    expect(find.text('This wallet holds no coins'), findsNothing);
    expect(find.byType(SailSkeletonizer), findsWidgets);
    expect(
      tester
          .widget<SailButton>(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Consolidate 0 coins'))
          .disabled,
      isTrue,
    );

    transactions
      ..coinsRead = true
      ..notifyListeners();
    await tester.pump();
    expect(find.text('This wallet holds no coins'), findsOneWidget);
  });

  testWidgets('a long label ends in its column and the value column stays in the card', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final label = 'Salary ${'x' * 80}';
    (GetIt.I<CoinSelectionProvider>() as _FakeCoinSelection).labels['${'0' * 64}:0'] = label;
    await _pump(tester, phone: false, size: const Size(1024, 700));

    final card = tester.getRect(find.ancestor(of: find.text('Coins').first, matching: find.byType(SailCard)).first);
    final value = tester.getRect(find.text(splitAmountUnit(GetIt.I<FormatterProvider>().formatSats(4000)).$1).last);
    expect(value.right, lessThanOrEqualTo(card.right));
    expect(tester.getSize(find.text(label)).width, lessThan(260));
  });

  testWidgets('a dated coin of many bitcoin keeps its amount in the card, after the date', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final transactions = GetIt.I<TransactionProvider>() as _FakeTransactions;
    for (final coin in transactions.utxos) {
      coin.receivedAt = Timestamp.fromDateTime(DateTime(2026, 11, 28, 6, 17));
    }
    transactions.utxos.first.valueSats = Int64(4999639164);
    await _pump(tester, phone: false, size: const Size(1024, 700));

    final formatter = GetIt.I<FormatterProvider>();
    final card = tester.getRect(find.ancestor(of: find.text('Coins').first, matching: find.byType(SailCard)).first);
    final amount = tester.getRect(find.text(splitAmountUnit(formatter.formatSats(4999639164)).$1).last);
    expect(amount.right, lessThanOrEqualTo(card.right), reason: 'the amount of each coin shows in the card');
    expect(tester.getRect(find.text('Amount')).left, lessThan(tester.getRect(find.text('Coin')).left));
    expect(find.text('Value'), findsNothing, reason: 'both coin tables call the column Amount');
  });

  testWidgets('a coin with no own label shows the label of its address', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final transactions = GetIt.I<TransactionProvider>() as _FakeTransactions;
    transactions.utxos.first.label = 'Address label';
    transactions.utxos[1].label = 'Hidden address label';
    (GetIt.I<CoinSelectionProvider>() as _FakeCoinSelection).labels['${'1' * 64}:0'] = 'Own label';
    await _pump(tester, phone: false, size: const Size(1280, 800));

    expect(find.text('Address label'), findsOneWidget);
    expect(find.text('Own label'), findsOneWidget);
    expect(find.text('Hidden address label'), findsNothing);
  });

  testWidgets('a coin shows the label the user gave its address in Receive', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final transactions = GetIt.I<TransactionProvider>() as _FakeTransactions;
    final coin = transactions.utxos.first..label = 'Node label';
    (GetIt.I<AddressBookProvider>() as FakeAddressBook).labels = {coin.address: 'Savings'};
    await _pump(tester, phone: false, size: const Size(1280, 800));

    expect(find.text('Savings'), findsOneWidget);
    expect(find.text('Node label'), findsNothing);
  });

  testWidgets('the button is off, with the reason under it, while the last run waits', (tester) async {
    const reason =
        'The last consolidation still waits. Let it confirm, or unfreeze its coins, before you start another.';
    final consolidation = GetIt.I<ConsolidationProvider>() as _FakeConsolidation
      ..running = false
      ..startBlockReason = reason;
    await _pump(tester, phone: false);

    final button = find.widgetWithText(SailButton, 'Consolidate 3 coins');
    expect(tester.widget<SailButton>(button).disabled, isTrue);
    expect(tester.getRect(find.text(reason)).top, greaterThanOrEqualTo(tester.getRect(button).bottom));

    consolidation
      ..startBlockReason = null
      ..notifyListeners();
    await tester.pump();
    expect(tester.widget<SailButton>(button).disabled, isFalse);
    expect(find.text(reason), findsNothing);
  });

  testWidgets('the plan button is off while the coin read fails, and comes back after a good read', (tester) async {
    (GetIt.I<ConsolidationProvider>() as _FakeConsolidation)
      ..running = false
      ..startBlockReason = null;
    for (final phone in [false, true]) {
      final transactions = GetIt.I<TransactionProvider>() as _FakeTransactions
        ..error = null
        ..notifyListeners();
      await _pump(tester, phone: phone);
      final button = find.widgetWithText(SailButton, 'Consolidate 3 coins');
      if (phone) {
        await tester.scrollUntilVisible(button, 200, scrollable: find.byType(Scrollable).first);
      }
      expect(tester.widget<SailButton>(button).disabled, isFalse, reason: 'phone=$phone');

      transactions
        ..error = 'Bitcoin Core does not answer. Make sure it runs, then try again.'
        ..notifyListeners();
      await tester.pump();
      expect(tester.widget<SailButton>(button).disabled, isTrue, reason: 'phone=$phone');
      expect(find.textContaining('Bitcoin Core does not answer'), findsOneWidget);

      transactions
        ..error = null
        ..notifyListeners();
      await tester.pump();
      expect(tester.widget<SailButton>(button).disabled, isFalse, reason: 'phone=$phone');
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('the desktop plan is the side panel, and Select all, Clear, Stop and Show sit in "…" menus', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, phone: false, size: const Size(1440, 900));

    expect(find.widgetWithText(SailSidePanel, 'Plan'), findsOneWidget);
    expect(find.widgetWithText(SailButton, 'Select all'), findsNothing);
    expect(find.widgetWithText(SailButton, 'Clear'), findsNothing);
    expect(find.widgetWithText(SailButton, 'Stop'), findsNothing);
    expect(find.widgetWithText(SailButton, 'Show'), findsNothing);

    final coinsMenu = find.descendant(
      of: find.ancestor(of: find.text('Hide frozen (0)'), matching: find.byType(SailCard)).first,
      matching: find.byType(SailRowMenuButton),
    );
    await tester.tap(coinsMenu.first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Select all'), findsOneWidget);
    await tester.tap(find.text('Clear'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('0 of 3 coins selected'), findsOneWidget);

    final runsMenu = find.descendant(
      of: find.ancestor(of: find.text('Consolidation runs'), matching: find.byType(SailCard)).first,
      matching: find.byType(SailRowMenuButton),
    );
    await tester.tap(runsMenu.first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Stop'), findsOneWidget);
  });

  testWidgets('a run the node dropped says so, and its menu sends it again', (tester) async {
    final consolidation = GetIt.I<ConsolidationProvider>() as _FakeConsolidation;
    final run = consolidation.runs.first;
    consolidation.dropped.add(run);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, phone: false, size: const Size(1440, 900));

    expect(find.text('Not in mempool'), findsOneWidget);
    expect(find.text('In the mempool'), findsNothing);

    final runMenus = find.descendant(
      of: find.ancestor(of: find.text('Consolidation runs'), matching: find.byType(SailCard)).first,
      matching: find.byType(SailRowMenuButton),
    );
    await tester.tap(runMenus.at(1));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Send again'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(consolidation.sentAgain, [run]);
  });

  testWidgets('on a phone a run the node dropped has a Send again button', (tester) async {
    final consolidation = GetIt.I<ConsolidationProvider>() as _FakeConsolidation;
    final run = consolidation.runs.first;
    consolidation.dropped.add(run);
    await _pump(tester, phone: true);

    final formatter = GetIt.I<FormatterProvider>();
    expect(find.text('${formatter.formatSats(50000)} · Not in mempool'), findsOneWidget);
    await tester.tap(find.widgetWithText(SailButton, 'Send again'));
    await tester.pump();

    expect(consolidation.sentAgain, [run]);
  });

  testWidgets('the fee rate shows the unit of the active ticker', (tester) async {
    GetIt.I.registerSingleton<BitcoinConfProvider>(_FakeConf());
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, phone: false, size: const Size(1440, 900));

    expect(find.text('1 szat/vB'), findsOneWidget);
    expect(find.text('1 sat/vB'), findsNothing);
  });

  testWidgets('a selected coin with no partner shows why the plan leaves it out', (tester) async {
    final transactions = GetIt.I<TransactionProvider>() as _FakeTransactions;
    transactions.utxos[1].valueSats = Int64(200000);
    transactions.utxos[2].valueSats = Int64(300000);
    await _pump(tester, phone: false);

    expect(find.text('1 coin is below the limit'), findsOneWidget);
    expect(find.text('1 of 3 coins selected'), findsOneWidget);
    expect(
      find.text(
        'The plan leaves out 1 coin, because no other selected coin can merge with it. Select one more coin.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<SailButton>(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Consolidate 0 coins'))
          .disabled,
      isTrue,
    );
  });

  testWidgets('the plan leaves out an unconfirmed payment from another wallet and says why', (tester) async {
    final transactions = GetIt.I<TransactionProvider>() as _FakeTransactions;
    for (final coin in transactions.utxos) {
      coin.safe = false;
    }
    await _pump(tester, phone: false);

    expect(find.text('3 of 3 coins selected'), findsOneWidget);
    expect(
      find.text(
        '3 coins wait for their first confirmation. Another wallet sent them, so the plan leaves them out.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<SailButton>(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Consolidate 0 coins'))
          .disabled,
      isTrue,
    );
  });

  test('each skip reason has a note with the right count words', () {
    UnspentOutput coin(int i) => UnspentOutput(output: '$i:0', valueSats: Int64(500), address: 'bcrt1p$i');
    final plan = ConsolidationPlan(
      batches: const [],
      skipped: [
        ConsolidationSkip(coin(0), ConsolidationSkipReason.tooSmall),
        ConsolidationSkip(coin(1), ConsolidationSkipReason.unknownSize),
        ConsolidationSkip(coin(2), ConsolidationSkipReason.unknownSize),
        ConsolidationSkip(coin(3), ConsolidationSkipReason.unconfirmed),
      ],
      feeRateSatPerVbyte: 1,
    );

    expect(consolidationSkipNotes(plan), [
      '1 coin waits for its first confirmation. Another wallet sent it, so the plan leaves it out.',
      '2 coins carry a script BitWindow cannot size. '
          'A transaction that holds them could pass the size limit, so the plan leaves them out.',
      '1 coin is worth less than the fee to spend it. The plan leaves it out.',
    ]);
    expect(coinCountText(1), '1 coin');
    expect(coinCountText(0), '0 coins');
  });

  testWidgets('in a short window the plan button stays in view while the last run waits', (tester) async {
    const reason = 'The last consolidation still waits.';
    GetIt.I<ConsolidationProvider>() as _FakeConsolidation
      ..running = false
      ..startBlockReason = reason;
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester, phone: false, size: const Size(1024, 560));

    final button = tester.getRect(find.widgetWithText(SailButton, 'Consolidate 3 coins'));
    expect(button.bottom, lessThanOrEqualTo(560));
    for (final note in ['A new address for each transaction. Every address belongs to this wallet.', reason]) {
      expect(tester.getRect(find.text(note)).top, greaterThanOrEqualTo(button.bottom));
    }
  });

  testWidgets('the limit card counts only the coins the limit can select', (tester) async {
    final transactions = GetIt.I<TransactionProvider>() as _FakeTransactions;
    final coins = GetIt.I<CoinSelectionProvider>() as _FakeCoinSelection;
    coins.frozenOutpoints = {transactions.utxos[2].output};
    await _pump(tester, phone: false);

    final formatter = GetIt.I<FormatterProvider>();
    expect(find.text('2 coins are below the limit'), findsOneWidget);
    expect(find.text(formatter.formatSats(4000 + 4001)), findsOneWidget);
    expect(find.text('2 of 3 coins selected'), findsOneWidget);
  });

  testWidgets('each count word agrees with its number', (tester) async {
    final transactions = GetIt.I<TransactionProvider>() as _FakeTransactions;
    transactions.utxos = [transactions.utxos.first];
    final consolidation = GetIt.I<ConsolidationProvider>() as _FakeConsolidation
      ..running = false
      ..confirmedCount = 1;
    consolidation.runs = [consolidation.runs.first..status = ConsolidationRunStatus.confirmed];
    await _pump(tester, phone: false);

    expect(find.text('1 of 1 coin selected'), findsOneWidget);
    expect(find.text('BitWindow sent 1 of 1 transaction. 1 transaction confirmed.'), findsOneWidget);
  });
}
