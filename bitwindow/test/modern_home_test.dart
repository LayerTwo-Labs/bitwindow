import 'dart:io';

import 'package:bitwindow/main.dart' show SubWindowTypes;
import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/homepage_provider.dart';
import 'package:bitwindow/providers/mempool_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/providers/timestamp_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_activity.dart';
import 'package:bitwindow/widgets/modern_drivechain.dart';
import 'package:bitwindow/widgets/modern_home.dart';
import 'package:bitwindow/widgets/modern_moves.dart';
import 'package:bitwindow/widgets/modern_news.dart';
import 'package:bitwindow/widgets/modern_story.dart';
import 'package:bitwindow/widgets/modern_timestamps.dart';
import 'package:bitwindow/widgets/modern_transaction.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'modern_wallet_fakes.dart' show ownAddress;
import 'test_utils.dart';

class _Wallet extends FakeWallet {
  @override
  bool get isWalletUnlocked => true;
}

class _WalletRpc implements OrchestratorWalletRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bmm implements OrchestratorBmmRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final OrchestratorWalletRPC wallet = _WalletRpc();

  @override
  final OrchestratorBmmRPC bmm = _Bmm();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transactions extends ChangeNotifier implements TransactionProvider {
  @override
  bool coinsRead = true;

  @override
  Map<String, String> replacements = const {};

  @override
  String address = '';

  @override
  bool historyRead = true;

  @override
  String? error;

  @override
  List<WalletTransaction> walletTransactions = [];

  @override
  List<UnspentOutput> utxos = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Blockchain extends ChangeNotifier implements BlockchainProvider {
  @override
  int peerCount = 8;

  @override
  List<Block> blocks = [];

  @override
  List<RecentTransaction> recentTransactions = [];

  @override
  String? recentError;

  @override
  String? blocksError;

  @override
  Listenable get recentChanged => this;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Mempool extends ChangeNotifier implements MempoolProvider {
  @override
  MempoolStats? stats = MempoolStats(
    txCount: 2318,
    totalVsize: 1430000,
    totalFees: 4200000,
    medianFeeRate: 3.2,
    feeBuckets: const [],
    feeEstimates: [FeeEstimate(blocks: 2, feeRate: 5.1)],
  );

  @override
  String? statsError;

  @override
  String? estimatesError;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Timestamps extends ChangeNotifier implements TimestampProvider {
  @override
  List<FileTimestamp> timestamps = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AddressBook extends ChangeNotifier implements AddressBookProvider {
  @override
  List<AddressBookEntry> get receiveEntries => [];

  @override
  List<AddressBookEntry> get sendEntries => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Timestamp _ago(Duration age) => Timestamp.fromDateTime(DateTime.now().subtract(age));

WalletTransaction _tx(
  String txid, {
  int received = 0,
  int sent = 0,
  int confirmations = 3,
  String note = '',
  int? min,
}) => WalletTransaction(
  txid: txid,
  receivedSatoshi: Int64(received),
  sentSatoshi: Int64(sent),
  feeSats: Int64(226),
  note: note,
  confirmations: confirmations,
  confirmationTime: min == null ? null : Confirmation(height: 900, timestamp: _ago(Duration(minutes: min))),
);

final _events = [
  DrivechainEvent(
    kind: DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK,
    slot: 9,
    sidechainName: 'Thunder',
    blockHeight: 902118,
    blockHash: 'b' * 64,
    blockTime: Int64(DateTime.now().subtract(const Duration(minutes: 4)).millisecondsSinceEpoch ~/ 1000),
    bmmCommitment: '2c8839be91b1fc45' * 4,
    bmmFeeSats: Int64(8000),
    txid: 'a' * 64,
  ),
  DrivechainEvent(
    kind: DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT,
    slot: 2,
    sidechainName: 'BitNames',
    blockHeight: 902117,
    blockHash: 'b' * 64,
    blockTime: Int64(DateTime.now().subtract(const Duration(minutes: 22)).millisecondsSinceEpoch ~/ 1000),
    amountSatoshi: Int64(40000000),
    address: '2jGjkPVdqwu5LxrTL8SopcWB5iRa',
    txid: 'c' * 64,
  ),
  DrivechainEvent(
    kind: DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE,
    slot: 9,
    sidechainName: 'Thunder',
    blockHeight: 902117,
    blockHash: 'b' * 64,
    blockTime: Int64(DateTime.now().subtract(const Duration(minutes: 40)).millisecondsSinceEpoch ~/ 1000),
    m6id: 'd' * 64,
    acks: 1506,
    ackThreshold: 6048,
    blocksLeft: 10590,
  ),
  DrivechainEvent(
    kind: DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL,
    slot: 13,
    sidechainName: 'slot 13',
    title: 'Forknet',
    blockHeight: 902000,
    acks: 312,
    ackThreshold: 1916,
    age: 312,
  ),
];

class _MainnetConf extends FakeConf {
  @override
  bool get drivechainFeaturesAvailable => false;
}

void main() {
  test('a bundle that cannot get its votes shows no payout time', () {
    String payout(int blocksLeft) => drivechainReceiptSteps(
      DrivechainEvent(
        kind: DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE,
        acks: 1,
        ackThreshold: 5,
        blocksLeft: blocksLeft,
      ),
    ).last.detail;
    expect(payout(4), 'Too few blocks left for the votes');
    expect(payout(5), 'In 50 minutes or more');
  });

  late _Transactions transactions;
  late MockAPI api;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    final getIt = GetIt.I;
    api = MockAPI(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);
    (api.drivechain as MockDrivechainAPI).activity = ListDrivechainActivityResponse(events: _events);
    transactions = _Transactions()
      ..walletTransactions = [
        _tx('p1', received: 5000000, confirmations: 0),
        _tx('t1', sent: 2500226, min: 1),
        _tx('t2', received: 150000000, note: 'Salary', min: 2),
        _tx('t3', sent: 1226, min: 60 * 26),
      ]
      ..utxos = [
        for (final hours in [3, 9])
          UnspentOutput(
            output: 'u$hours:0',
            valueSats: Int64(100000),
            denialInfo: DenialInfo(
              id: Int64(hours),
              numHops: 3,
              nextExecutionTime: Timestamp.fromDateTime(DateTime.now().add(Duration(hours: hours, minutes: 5))),
            ),
          ),
      ];
    getIt.unregister<BitwindowRPC>();
    getIt.unregister<TransactionProvider>();
    getIt.unregister<BlockchainProvider>();
    getIt.unregister<AccountsProvider>();
    getIt
      ..registerSingleton<BitwindowRPC>(api)
      ..registerSingleton<TransactionProvider>(transactions)
      ..registerSingleton<BlockchainProvider>(
        _Blockchain()
          ..blocks = [
            for (var i = 0; i < 3; i++)
              Block(
                height: 902118 - i,
                hash: '$i' * 64,
                txCount: 2000 + i,
                blockTime: _ago(Duration(minutes: 4 + i * 9)),
              ),
          ]
          ..recentTransactions = [
            RecentTransaction(
              txid: 'e' * 64,
              time: _ago(const Duration(minutes: 1)),
              feeSats: Int64(500),
              virtualSize: 141,
            ),
          ],
      )
      ..registerSingleton<AccountsProvider>(
        AccountsProvider.fixed(
          accounts: [
            const AccountInfo(key: bitcoinAccountKey, name: 'eCash', balanceSats: 150000000),
            AccountInfo(key: Thunder().registryKey, name: 'Thunder', slot: 9, balanceSats: 50000000),
          ],
        ),
      )
      ..registerSingleton<OrchestratorRPC>(_Orchestrator())
      ..registerSingleton<MempoolProvider>(_Mempool())
      ..registerSingleton<TimestampProvider>(_Timestamps()..timestamps = [FileTimestamp(txid: 't3')])
      ..registerSingleton<AddressBookProvider>(_AddressBook())
      ..registerSingleton<HomepageProvider>(BitwindowHomepageProvider());
    final news = NewsProvider();
    await news.fetch();
    news
      ..topics = [
        Topic(id: Int64(1), topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true),
        Topic(id: Int64(2), topic: 'a2a2a2a2', name: 'Japan Weekly', confirmed: true),
      ]
      ..news = [
        for (final (topic, headline, hours) in [
          ('a1a1a1a1', 'Drivechain upgrade is complete on every network of the chain', 1),
          ('a2a2a2a2', 'A new market opens in Tokyo', 6),
          ('a1a1a1a1', 'Hash rate reaches a new record', 30),
          ('a2a2a2a2', 'The fourth story', 50),
        ])
          CoinNews(
            topic: topic,
            headline: headline,
            feeSats: Int64(500),
            createTime: _ago(Duration(hours: hours, minutes: 2)),
          ),
      ]
      ..initialized = true;
    getIt.registerSingleton<NewsProvider>(news);
  });

  tearDown(GetIt.I.reset);

  Future<void> pumpHome(WidgetTester tester, Size size, {bool dark = false, bool phone = false}) async {
    await pumpModern(
      tester,
      Padding(
        padding: EdgeInsets.symmetric(horizontal: phone ? 16 : 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: ModernColumns.maxContentWidth),
            child: const ModernHome(),
          ),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  for (final dark in [false, true]) {
    for (final (width, phone) in [
      (390.0, true),
      (768.0, false),
      (968.0, false),
      (1208.0, false),
      (1688.0, false),
      (2328.0, false),
    ]) {
      testWidgets('Home fits a page of $width px, ${dark ? 'dark' : 'light'}', (tester) async {
        final height = Platform.environment.containsKey('MODERN_SHOT_DIR') ? 1700.0 : 900.0;
        await pumpHome(tester, Size(width, height), dark: dark, phone: phone);

        expect(tester.takeException(), isNull);
        expect(key('home_activity'), width >= ModernColumns.twoColumnWidth ? findsOneWidget : findsNothing);
        expect(find.byType(StoryCard), findsNWidgets(phone || width == 968 ? 2 : 3));
        expect(find.byType(DrivechainEventRow), findsNWidgets(3));
        await modernShot('home-${width.toInt()}${dark ? '-dark' : ''}');
      });
    }
  }

  testWidgets('Home shows the state of the chain on four cards', (tester) async {
    await pumpHome(tester, const Size(1208, 2000));

    for (final text in ['902 118', '4 minutes ago', '2 318', 'transactions', '2 active', 'Next in 3 hours']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('by your node'), findsOneWidget);
  });

  testWidgets('in light mode the remote enforcer enforces the soft forks', (tester) async {
    GetIt.I.get<NodeModeProvider>().mode = wmpb.NodeMode.NODE_MODE_LIGHT;
    await pumpHome(tester, const Size(1208, 2000));
    expect(find.text('by your node'), findsNothing);
    expect(find.text('Remote Enforcer'), findsOneWidget);
  });

  testWidgets('Home names no denials before the coins are read', (tester) async {
    (GetIt.I.get<TransactionProvider>() as dynamic).coinsRead = false;
    await pumpHome(tester, const Size(1208, 2000));
    expect(find.text('Not read'), findsOneWidget);
    expect(find.text('No coins'), findsNothing);
  });

  testWidgets('a drivechain event opens its receipt in the right column', (tester) async {
    await pumpHome(tester, const Size(1208, 2000));

    await tester.tap(find.text('Withdrawal Vote'));
    await tester.pumpAndSettle();

    expect(key('home_activity'), findsNothing);
    expect(find.text('1 506 of 6 048 votes for Thunder'), findsOneWidget);
    expect(find.text('View in Explorer'), findsOneWidget);
    await modernShot('home-receipt');
  });

  for (final (card, title) in [('Latest Block', 'Latest Blocks'), ('Mempool', 'Latest Transactions')]) {
    testWidgets('the $card card opens its panel', (tester) async {
      await pumpHome(tester, const Size(1208, 2000));

      await tester.tap(find.text(card));
      await tester.pumpAndSettle();

      expect(find.text(title), findsOneWidget);
      await modernShot('home-$card');
    });
  }

  testWidgets('a transaction of the Mempool panel opens from its block', (tester) async {
    await pumpHome(tester, const Size(1208, 2000));
    await tester.tap(find.text('Mempool'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Waits'));
    await tester.pump(const Duration(milliseconds: 300));

    final panel = tester.widget<TransactionPanel>(find.byType(TransactionPanel));
    final decoder = panel.reader() as TransactionDecoder;
    addTearDown(decoder.dispose);
    expect(decoder.input.text, 'e' * 64);
    expect(decoder.blockHash, isEmpty);
  });

  testWidgets('a block of the Latest blocks panel opens the block explorer', (tester) async {
    final opened = <(String, Map<String, dynamic>)>[];
    GetIt.I.registerSingleton<WindowProvider>(
      await WindowProvider.newInstance(File('/data/bitwindow.log'), Directory('/data'))
        ..desktopWindows = false
        ..openInApp = (window, arguments) async => opened.add((window.identifier, arguments)),
    );
    await pumpHome(tester, const Size(1208, 2000));
    await tester.tap(find.text('Latest Block'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('902 117'));
    await tester.pump();

    expect(opened.single.$1, SubWindowTypes.blockExplorerId);
    expect(opened.single.$2, {'block_hash': '1' * 64});
  });

  testWidgets('a phone leaves the Latest blocks sheet for the Block Explorer', (tester) async {
    var closed = 0;
    await pumpModern(
      tester,
      LatestBlocksPanel(close: () async => closed++),
      size: const Size(390, 844),
      phone: true,
    );
    await tester.pumpAndSettle();
    tester.widget<ModernButton>(find.widgetWithText(ModernButton, 'Block Explorer')).onPressed!().ignore();
    expect(closed, 1);
  });

  testWidgets('See all of Coin News opens the Coin News page', (tester) async {
    await pumpHome(tester, const Size(1208, 2000));
    expect(find.text('The fourth story'), findsNothing);
    GetIt.I
      ..unregister<WalletReaderProvider>()
      ..registerSingleton<WalletReaderProvider>(_Wallet())
      ..registerSingleton<AppRouter>(AppRouter())
      ..registerSingleton<ChainRail>(ChainRail());

    await tester.tap(find.descendant(of: key('home_news'), matching: find.text('See All ›')));
    await tester.pump();

    expect(WalletPage.pendingSubtab, WalletPage.coinNewsSubtabLabel);
  });

  testWidgets('an edit of the home page closes the open panel', (tester) async {
    await pumpHome(tester, const Size(1208, 2000));
    await tester.tap(find.byType(StoryCard).first);
    await tester.pumpAndSettle();
    expect(find.byType(StoryPanel), findsOneWidget);
    GetIt.I.get<HomepageProvider>().startEdit();
    await tester.pump();
    await tester.pump();
    expect(find.byType(StoryPanel), findsNothing);
  });

  testWidgets('a timestamp shows its name in the Activity card', (tester) async {
    await pumpHome(tester, const Size(1208, 2000));

    expect(find.text('Timestamped a File'), findsOneWidget);
    expect(find.text('Salary'), findsOneWidget);
  });

  group('a withdrawal on its way in', () {
    ActivityItem withdrawal(int votes) => mergeActivity(
      bitcoin: const [],
      sidechains: [
        SidechainHistory(
          key: Thunder().registryKey,
          name: 'Thunder',
          slot: 9,
          withdrawals: [
            WithdrawalFacts(
              outpoint: '${'6' * 64}:0',
              mainAddress: ownAddress,
              valueSats: 10000000,
              mainFeeSats: 1000,
              bundleId: '7' * 64,
              bundleStatus: BundleStatus.pending,
              votes: votes,
              voteThreshold: 6048,
            ),
          ],
        ),
      ],
      ownAddresses: {ownAddress},
    ).single;

    late AccountsProvider accounts;

    setUp(() {
      accounts = AccountsProvider.fixed(accounts: const [], activity: [withdrawal(1700)]);
      GetIt.I
        ..unregister<AccountsProvider>()
        ..registerSingleton<AccountsProvider>(accounts);
    });

    for (final (size, phone) in [(const Size(1208, 900), false), (const Size(390, 844), true)]) {
      testWidgets('shows below the balance at ${size.width}', (tester) async {
        await pumpHome(tester, size, phone: phone);
        await modernShot('home-arriving-${size.width.toInt()}');
        expect(find.textContaining('0.1000,0000 ECX on the way in'), findsOneWidget);
        accounts
          ..activity = const []
          ..notifyListeners();
        await tester.pumpAndSettle();
        expect(find.textContaining('on the way in'), findsNothing);
      });
    }

    testWidgets('keeps its text on one line below what matures on a phone', (tester) async {
      (GetIt.I.get<BalanceProvider>() as FakeBalance).maturingBalance = 656.26;
      await pumpHome(tester, const Size(390, 844), phone: true);
      await modernShot('home-arriving-maturing-390');
      final [matures, arrives] = [
        for (final text in ['maturing', 'on the way in']) tester.getRect(find.textContaining(text)),
      ];
      expect(arrives.top, greaterThanOrEqualTo(matures.bottom));
      expect(arrives.height, matures.height);
    });

    testWidgets('shows in Pending on a phone, where its row opens its receipt', (tester) async {
      await pumpHome(tester, const Size(1208, 2000));
      expect(key('home_pending'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pumpHome(tester, const Size(390, 2000), phone: true);
      expect(find.descendant(of: key('home_pending'), matching: find.text('Pending')), findsOneWidget);
      final row = find.descendant(of: key('home_pending'), matching: find.text('Withdrawal from Thunder'));
      expect(row, findsOneWidget);
      accounts
        ..activity = const []
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      accounts
        ..activity = [withdrawal(1700)]
        ..notifyListeners();
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(LiveMoveReceipt), findsOneWidget);
    });

    testWidgets('is a pending row, and its open receipt follows the votes', (tester) async {
      await pumpHome(tester, const Size(1208, 2000));
      final card = find.descendant(of: key('home_activity'), matching: find.text('Withdrawal from Thunder'));
      expect(card, findsOneWidget);
      final row = find.ancestor(of: card, matching: find.byType(ActivityRow));
      final amount = find.descendant(of: row, matching: find.text('+0.1000,0000'));
      final unit = find.descendant(of: row, matching: find.text('ECX'));
      expect(tester.getTopLeft(unit).dy - tester.getBottomLeft(amount).dy, lessThan(4));
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byType(LiveMoveReceipt), findsOneWidget);
      expect(find.textContaining('1 700 of 6 048'), findsWidgets);
      accounts
        ..activity = [withdrawal(1701)]
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.textContaining('1 701 of 6 048'), findsWidgets);
      expect(find.textContaining('1 700 of 6 048'), findsNothing);
    });
  });

  testWidgets('the total of all chains opens Drivechain only on a network that has it', (tester) async {
    Finder icons() => find.descendant(
      of: key('home_all_chains'),
      matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'SvgPicture'),
    );
    await pumpHome(tester, const Size(1208, 2000));
    expect(icons(), findsNWidgets(2));
    GetIt.I
      ..unregister<BitcoinConfProvider>()
      ..registerSingleton<BitcoinConfProvider>(_MainnetConf());
    await tester.pumpWidget(const SizedBox());
    await pumpHome(tester, const Size(1208, 2000));
    expect(icons(), findsOneWidget);
  });

  testWidgets('Edit Home Page opens the editor without the hero and the Activity card', (tester) async {
    await pumpHome(tester, const Size(1208, 2000));

    await tester.tap(find.text('Edit Home Page'));
    await tester.pump();

    expect(GetIt.I.get<HomepageProvider>().editing, isTrue);
    expect(key('home_activity'), findsNothing);
    expect(find.byType(ModernRoundButton), findsNothing);
  });

  testWidgets('Timestamp File(s) opens its panel beside the page', (tester) async {
    await pumpHome(tester, const Size(1208, 2000));

    await tester.tap(find.text('Timestamp File(s)'));
    await tester.pumpAndSettle();

    expect(find.byType(CreateTimestampPanel), findsOneWidget);
  });

  for (final (name, size, dark) in [
    ('desktop', const Size(1208, 900), false),
    ('phone_dark', const Size(390, 844), true),
  ]) {
    testWidgets('the editor has Modern buttons on $name', (tester) async {
      await pumpHome(tester, size, dark: dark, phone: size.width < 700);
      GetIt.I.get<HomepageProvider>().startEdit();
      await tester.pumpAndSettle();
      expect(tester.widget<ModernButton>(key('HomepageDone')).secondary, isFalse);
      await modernShot('home_edit_$name');
      await tester.tap(key('HomepageAddWidget'));
      await tester.pumpAndSettle();
      expect(find.byType(ModernPanel), findsOneWidget);
      expect(find.byType(SailButton), findsNothing);
    });
  }

  test('the age of a story is short', () {
    final now = DateTime(2026, 12, 25, 12);
    CoinNews at(DateTime time) => CoinNews(createTime: Timestamp.fromDateTime(time));
    expect(storyAge(at(DateTime(2026, 12, 25, 11, 48)), now: now), '12 min ago');
    expect(storyAge(at(DateTime(2026, 12, 25, 6)), now: now), '6 h ago');
  });

  group('Getting started', () {
    Finder card(String name) => key('getting_started_$name');

    testWidgets('shows a card for each chain of the wallet, and each card closes for good', (tester) async {
      await pumpHome(tester, const Size(1208, 2000));
      expect(find.text('Getting started'), findsOneWidget);
      expect(card('nickname'), findsNothing);
      expect(find.text('Deposit to Thunder'), findsOneWidget);
      expect(find.text('Save recovery words'), findsOneWidget);
      expect(find.text('Back up your seed phrase to never lose your coins.'), findsOneWidget);

      await tester.tap(find.descendant(of: card('deposit'), matching: find.bySemanticsLabel('Close')));
      await tester.pumpAndSettle();
      expect(card('deposit'), findsNothing);
      expect(card('recovery'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await pumpHome(tester, const Size(1208, 2000));
      expect(card('deposit'), findsNothing);
      await tester.tap(find.descendant(of: card('recovery'), matching: find.bySemanticsLabel('Close')));
      await tester.pumpAndSettle();
      expect(find.text('Getting started'), findsNothing);
    });

    testWidgets('a wallet with BitNames asks for a nickname', (tester) async {
      GetIt.I
        ..unregister<AccountsProvider>()
        ..registerSingleton<AccountsProvider>(
          AccountsProvider.fixed(
            accounts: [
              const AccountInfo(key: bitcoinAccountKey, name: 'eCash', balanceSats: 150000000),
              AccountInfo(key: BitNames().registryKey, name: 'BitNames', slot: 2),
            ],
          ),
        );
      await pumpHome(tester, const Size(390, 2400), phone: true);
      expect(find.text('Claim your nickname'), findsOneWidget);
      expect(find.text('Deposit to BitNames first'), findsOneWidget);
      expect(card('deposit'), findsNothing);
      expect(tester.getTopLeft(card('recovery')).dy, tester.getTopLeft(card('nickname')).dy);

      ActivityItem deposit(String to) => ActivityItem(
        id: 'd$to',
        kind: ActivityKind.deposit,
        txid: 't$to',
        account: bitcoinAccountKey,
        accountName: 'eCash',
        amountSats: 10000,
        time: null,
        pending: true,
        status: 'Waits',
        tone: SailStatusTone.warning,
        slot: 2,
        confirmations: to == 'friend' ? 30 : 10,
        address: formatDepositAddress(to, 2),
      );
      GetIt.I.registerSingleton<BitnamesRPC>(FakeBitnames());
      final accounts = GetIt.I.get<AccountsProvider>();
      await tester.pumpWidget(const SizedBox());
      await pumpHome(tester, const Size(390, 2400), phone: true);
      accounts
        ..activity = [deposit('friend')]
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Deposit to BitNames first'), findsOneWidget);
      accounts
        ..activity = [deposit('friend'), deposit('3xUnusedOwnAddress')]
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Coins ready in 41 blocks'), findsOneWidget);
    });

    testWidgets('a network with no sidechains has no Getting started', (tester) async {
      GetIt.I
        ..unregister<BitcoinConfProvider>()
        ..registerSingleton<BitcoinConfProvider>(_MainnetConf());
      await pumpHome(tester, const Size(1208, 2000));
      expect(find.text('Getting started'), findsNothing);
    });

    test('the nickname card counts the L1 blocks of the first deposit to an own BitNames address', () {
      ActivityItem deposit(int confirmations, {int slot = 2, bool dropped = false, String to = 'own'}) => ActivityItem(
        id: 'd$confirmations$slot$to',
        kind: ActivityKind.deposit,
        txid: 't$confirmations',
        account: bitcoinAccountKey,
        accountName: 'eCash',
        amountSats: 10000,
        time: null,
        pending: true,
        status: 'Waits',
        tone: SailStatusTone.warning,
        slot: slot,
        confirmations: confirmations,
        dropped: dropped,
        address: formatDepositAddress(to, slot),
      );
      const own = {'own'};
      expect(nicknameCardDetail(0, const [], own), 'Deposit to BitNames first');
      expect(nicknameCardDetail(0, [deposit(5), deposit(2)], own), 'Coins ready in 46 blocks');
      expect(nicknameCardDetail(0, [deposit(50)], own), 'Coins ready in 1 block');
      expect(
        nicknameCardDetail(0, [deposit(51), deposit(9, slot: 9), deposit(3, dropped: true)], own),
        'Deposit to BitNames first',
      );
      expect(nicknameCardDetail(0, [deposit(5, to: 'friend')], own), 'Deposit to BitNames first');
      expect(nicknameCardDetail(0, [deposit(5, to: 'friend'), deposit(40)], own), 'Coins ready in 11 blocks');
      expect(nicknameCardDetail(0, [deposit(5)], const {}), 'Deposit to BitNames first');
      expect(nicknameCardDetail(2000, [deposit(5)], own), 'Your name on BitNames');
    });
  });
}
