import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/sidechains/withdrawals_tab.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/fast_withdrawal_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/daemon_panel.dart';
import 'package:bitwindow/widgets/modern_bmm.dart';
import 'package:bitwindow/widgets/modern_drivechain.dart';
import 'package:bitwindow/widgets/modern_move.dart';
import 'package:bitwindow/widgets/modern_phone_shell.dart';
import 'package:bitwindow/widgets/modern_top_bar.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/sidechains/bmm_tab.dart' show groupDigits;
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:sidechain_core/gen/bmm/v1/bmm.pb.dart' as bmmpb;
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' show ListSidechainDepositsResponse_SidechainDeposit;

import 'fake_sidechain_windows.dart';
import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'test_utils.dart';

String _hash(String tail) => '${'0' * (64 - tail.length)}$tail';

class _Router implements AppRouter {
  final navigated = <String>[];
  final pushed = <PageRouteInfo>[];

  @override
  Future<void> navigate(PageRouteInfo route, {OnNavigationFailure? onFailure}) async => navigated.add(route.routeName);

  @override
  Future<T?> push<T extends Object?>(PageRouteInfo route, {OnNavigationFailure? onFailure}) async {
    pushed.add(route);
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sidechains extends FakeSidechains {
  String? failure;

  @override
  String? get error => failure;

  @override
  bool get loaded => true;

  @override
  Future<void> fetch() async {}

  void add(int slot, String title, {List<WithdrawalBundle> withdrawals = const []}) =>
      sidechains[slot] = SidechainOverview(
        ListSidechainsResponse_Sidechain(
          title: title,
          slot: slot,
          balanceSatoshi: Int64(1100000000),
          description: 'Fast payments',
          nversion: 1,
          hashid1: 'aa' * 32,
          hashid2: 'bb' * 20,
          chaintipTxid: 'cc' * 32,
        ),
        [],
        withdrawals,
      );
}

class _EnforcerConf extends ChangeNotifier implements EnforcerConfProvider {
  @override
  EnforcerConfig? get currentConfig => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Binaries extends FakeBinaries {
  final started = <Binary>[];
  final stopped = <Binary>[];
  final downloaded = <String>[];
  bool l1 = true;
  bool stopping = false;

  void changed() => notifyListeners();

  @override
  bool isStopping(Binary binary) => stopping;

  @override
  bool isConnected(Binary binary) => binary is Thunder || (l1 && (binary is BitcoinCore || binary is Enforcer));

  @override
  Future<void> start(Binary binary, {bool background = false, bool immediate = false}) async => started.add(binary);

  @override
  Future<void> download(Binary binary, {bool shouldUpdate = false}) async => downloaded.add(binary.name);

  @override
  Future<void> stop(Binary binary, {bool skipDownstream = false}) async => stopped.add(binary);
}

class _Wallets extends FakeWallet {
  @override
  List<WalletData> fundingWallets() => [
    for (final (id, name) in [('w1', 'wallet1'), ('w2', 'Savings')])
      WalletData(
        version: 1,
        master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
        l1: L1Wallet(mnemonic: ''),
        sidechains: const [],
        id: id,
        name: name,
        gradient: WalletGradient.fromWalletId(id),
        createdAt: DateTime(2026),
        walletType: BinaryType.BINARY_TYPE_ENFORCER,
      ),
  ];
}

class _Bmm extends ChangeNotifier implements SidechainBMMProvider {
  final manual = <(int, int?)>[];
  int cleared = 0;

  @override
  SidechainRPC sidechainRPC = FakeThunder();

  @override
  double maxBidAmount = 0.0002;

  @override
  int get maxBidSats => btcToSatoshi(maxBidAmount);

  @override
  int get suggestedBidSats => 5000;

  @override
  int get openingBidSats => 2 * suggestedBidSats;

  @override
  bool running = false;

  @override
  String? error;

  @override
  String? get lastBidError => null;

  @override
  bool get boundsPushPending => false;

  @override
  String? fundingWalletId = 'w1';

  @override
  void setFundingWalletId(String walletId) {
    fundingWalletId = walletId;
    notifyListeners();
  }

  @override
  bool get fundingBalanceTooLow => false;

  bmmpb.Bid bid(int sats, String id, {bool ours = false}) => bmmpb.Bid(
    bidSats: Int64(sats),
    txid: id * 32,
    criticalHash: '9ac1${'0' * 56}04be',
    prevMainHash: 'ab' * 32,
    isOurs: ours,
    state: 'live',
  );

  @override
  bmmpb.Bid? get liveBid => bid(8000, '1a', ours: true);

  @override
  bmmpb.Round? get current => bmmpb.Round(
    prevMainHash: parent,
    blockWorthSats: Int64(12400),
    ourBids: [bid(8000, '1a', ours: true)],
    otherBids: [bid(7000, '2b')],
  );

  @override
  late List<bmmpb.Bid> currentBids = [bid(8000, '1a', ours: true), bid(7000, '2b')];

  String parent = 'ab' * 32;

  void endRound() {
    currentBids = [];
    notifyListeners();
  }

  bool lost = false;
  String winner = '';
  int profit = 4000;
  String endState = 'live';
  String endError = '';

  void lose() {
    lost = true;
    notifyListeners();
  }

  @override
  List<bmmpb.Round> get history => cleared > 0
      ? []
      : [
          if (lost)
            bmmpb.Round(
              prevMainHash: 'ab' * 32,
              result: 'lost',
              winnerTxid: winner,
              ourBids: [
                bid(8000, '1a', ours: true)
                  ..state = endState
                  ..error = endError,
              ],
            ),
          bmmpb.Round(
            prevMainHash: 'cd' * 32,
            result: 'won',
            blockWorthSats: Int64(12000),
            hasProfit: true,
            profitSats: Int64(profit),
            includedInBlock: 'ef' * 32,
            ourBids: [bid(8000, '3c', ours: true)],
          ),
          bmmpb.Round(prevMainHash: 'ce' * 32, result: 'lost', ourBids: [bid(6000, '4d', ours: true)]),
        ];

  @override
  Future<bmmpb.Round> roundBids(String prevMainHash) async => bmmpb.Round(
    prevMainHash: prevMainHash,
    includedInHeight: 902110,
    winnerTxid: '3c' * 32,
    winnerCriticalHash: bid(0, '3c').criticalHash,
    ourBids: [bid(8000, '3c', ours: true)],
    otherBids: [bid(7500, '5e')],
  );

  @override
  void setMaxBidAmount(double value) {
    maxBidAmount = value;
    notifyListeners();
  }

  @override
  Future<void> startBidding() async {
    running = true;
    notifyListeners();
  }

  @override
  Future<void> stopBidding() async {
    running = false;
    notifyListeners();
  }

  @override
  Future<void> bidManually(int bidSats, {int? maxBidSats}) async => manual.add((bidSats, maxBidSats));

  @override
  Future<void> clearHistory() async {
    cleared++;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session implements SidechainSession {
  @override
  final SidechainBMMProvider bmm;

  @override
  SidechainModule module = hostedModules.firstWhere((m) => m.chain is Thunder);

  _Session(this.bmm);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sidepot implements SidepotRPC {
  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async => switch (method) {
    'game_state' => {'bonus_pool_sats': 1130019},
    'game_my_account' => {'key': 'ab' * 32},
    _ => {'fees_sats': 1200},
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Hosted extends ChangeNotifier implements HostedChains {
  final _Session thunder;

  _Hosted(this.thunder);

  @override
  List<SidechainModule> get modules => hostedModules;

  @override
  SidechainSession? session(SidechainModule module) => module.chain is Thunder ? thunder : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History extends WithdrawalHistoryProvider {
  final Map<String, int> votes;

  @override
  final List<String> attacks;

  @override
  final List<String> abandoned;

  _History(this.votes, {this.attacks = const [], this.abandoned = const [], String? failure}) {
    error = failure;
  }

  @override
  Future<void> fetch() async {}

  @override
  int? votesOf(String m6id) => votes[m6id];

  @override
  int get voteThreshold => 6048;
}

ActivityItem _withdrawal({BundleStatus status = BundleStatus.pending}) => ActivityItem(
  id: 'w:1',
  kind: ActivityKind.withdrawal,
  txid: 'e1' * 32,
  account: Thunder().registryKey,
  accountName: 'Thunder',
  toAccount: bitcoinAccountKey,
  toAccountName: 'eCash',
  amountSats: 20000000,
  time: DateTime(2026, 11, 2, 18, 42),
  pending: true,
  status: 'Pending',
  tone: SailStatusTone.warning,
  address: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
  confirmations: 12,
  slot: 9,
  withdrawal: WithdrawalFacts(
    outpoint: '${'e1' * 32}:0',
    mainAddress: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
    valueSats: 20000000,
    mainFeeSats: 1000,
    bundleId: txidOrder(_hash('a1')),
    bundleStatus: status,
    votes: 1506,
    voteThreshold: 6048,
  ),
);

final _deposit = ActivityItem(
  id: 'd:1',
  kind: ActivityKind.deposit,
  txid: 'e2' * 32,
  account: bitcoinAccountKey,
  accountName: 'eCash',
  toAccount: BitNames().registryKey,
  toAccountName: 'BitNames',
  amountSats: 6000000,
  time: DateTime(2026, 11, 2, 18, 42),
  pending: true,
  status: 'Waits for BitNames',
  tone: SailStatusTone.warning,
  confirmations: 2,
  slot: 2,
);

/// A bundle ID in the byte order of the enforcer.
final _bundle = '1a' * 31 + '2b';

DrivechainEvent _event(int slot, String name, DrivechainEventKind kind, int minutes) => DrivechainEvent(
  kind: kind,
  slot: slot,
  sidechainName: name,
  title: name,
  blockHeight: 902118 - minutes,
  blockHash: 'b' * 64,
  blockTime: Int64(DateTime.now().subtract(Duration(minutes: minutes)).millisecondsSinceEpoch ~/ 1000),
  bmmFeeSats: Int64(8000),
  amountSatoshi: Int64(75000000),
  payoutCount: 22,
  acks: 1506,
  ackThreshold: 6048,
  blocksLeft: 10590,
  age: 312,
  m6id: _bundle,
);

void main() {
  late _Router router;
  late _Sidechains sidechains;
  late _Binaries binaries;
  late _Bmm bmm;
  late ChainRail rail;
  late bool onDrivechain;
  final defaultHistory = withdrawalHistoryFor;
  final tall = Platform.environment.containsKey('MODERN_SHOT_DIR');

  final pending = WithdrawalBundle(m6id: _hash('a1'), status: 'pending', age: 120, maxAge: 12096, blockHeight: 900);
  final paid = WithdrawalBundle(m6id: _hash('b2'), status: 'succeeded', blockHeight: 800);
  final failed = WithdrawalBundle(m6id: _hash('c3'), status: 'failed', blockHeight: 850);

  setUpAll(loadBundledFonts);

  setUp(() async {
    drivechainFilter.value = null;
    bundleRequest.value = null;
    onDrivechain = true;
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    final api = MockAPI(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);
    (api.drivechain as MockDrivechainAPI).activity = ListDrivechainActivityResponse(
      events: [
        _event(9, 'Thunder', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK, 4),
        _event(2, 'BitNames', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT, 12),
        _event(9, 'Thunder', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE, 30),
        _event(9, 'Thunder', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID, 2000),
        _event(13, 'Photon', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL, 3000),
      ],
    );
    router = _Router();
    sidechains = _Sidechains()
      ..add(2, 'BitNames')
      ..add(9, 'Thunder', withdrawals: [paid, failed, pending]);
    binaries = _Binaries();
    bmm = _Bmm();
    rail = ChainRail();
    withdrawalHistoryFor = (slot) => _History({_hash('a1'): 1506});
    GetIt.I
      ..unregister<BitwindowRPC>()
      ..unregister<BinaryProvider>()
      ..unregister<SidechainProvider>()
      ..unregister<WalletReaderProvider>()
      ..unregister<AccountsProvider>()
      ..registerSingleton<BitwindowRPC>(api)
      ..registerSingleton<BinaryProvider>(binaries)
      ..registerSingleton<SidechainProvider>(sidechains)
      ..registerSingleton<WalletReaderProvider>(_Wallets())
      ..registerSingleton<AccountsProvider>(
        AccountsProvider.fixed(
          accounts: [
            const AccountInfo(key: bitcoinAccountKey, name: 'eCash', balanceSats: 150000000),
            AccountInfo(key: Thunder().registryKey, name: 'Thunder', slot: 9, balanceSats: 50000000),
          ],
          activity: [_withdrawal(), _deposit],
        ),
      )
      ..registerSingleton<HostedChains>(_Hosted(_Session(bmm)))
      ..registerSingleton<ChainRail>(rail)
      ..registerSingleton<EnforcerConfProvider>(_EnforcerConf())
      ..registerSingleton<AppRouter>(router)
      ..registerSingleton<FastWithdrawalProvider>(FastWithdrawalProvider());
  });

  tearDown(() async {
    withdrawalHistoryFor = defaultHistory;
    await GetIt.I.reset();
  });

  ChainNavActions actions(StateSetter setState) => ChainNavActions(
    rail: rail,
    l1Page: () => onDrivechain ? null : ShellPage.home,
    openL1: (_) => setState(() {
      onDrivechain = false;
      rail.showL1();
    }),
    openDrivechain: () => setState(() {
      onDrivechain = true;
      rail.showL1();
    }),
  );

  Future<void> pumpPage(
    WidgetTester tester, {
    Size size = const Size(1440, 1000),
    bool phone = false,
    bool dark = false,
  }) async {
    final page = Padding(
      padding: phone ? modernPhoneInsets : modernDesktopInsets,
      child: ViewModelBuilder<SidechainsViewModel>.reactive(
        viewModelBuilder: () => SidechainsViewModel(),
        builder: (context, model, _) => const SidechainsTab(),
      ),
    );
    await pumpModern(
      tester,
      StatefulBuilder(
        builder: (context, setState) => phone
            ? ModernPhoneShell(
                actions: actions(setState),
                sidechains: true,
                walletName: 'wallet1',
                onSearch: () {},
                onWallet: () {},
                child: page,
              )
            : ChainRailLayout(
                actions: actions(setState),
                sidechains: true,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: ModernColumns.maxContentWidth),
                    child: Column(
                      children: [
                        ModernTopBar(
                          locked: false,
                          onSearch: () {},
                          onNode: () {},
                          onSettings: () {},
                          wallet: ModernWalletTrigger(wallet: testWallet, toggle: () {}),
                        ),
                        Expanded(child: page),
                      ],
                    ),
                  ),
                ),
              ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpAndSettle();
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) =>
      tap(tester, find.descendant(of: find.byType(SailMenuItem), matching: find.text(label)));

  for (final dark in [false, true]) {
    for (final (width, phone) in [
      (320.0, true),
      (390.0, true),
      (768.0, false),
      (1100.0, false),
      (1440.0, false),
      (1920.0, false),
      (2560.0, false),
    ]) {
      final name = '${width.toInt()}${dark ? '-dark' : ''}';
      testWidgets('the page and its panels fit $name', (tester) async {
        final size = Size(width, tall && phone ? 1500 : 900);
        await pumpPage(tester, size: size, phone: phone, dark: dark);
        expect(tester.takeException(), isNull);
        expect(key('drivechain_tools'), findsOneWidget);
        await modernShot('drivechain-$name');

        for (final (tool, panel) in [
          ('BMM', 'bmm'),
          ('Withdrawal Explorer', 'bundles'),
          ('All Sidechains', 'sidechains'),
        ]) {
          await tap(tester, key('tool_$tool'));
          expect(tester.takeException(), isNull, reason: tool);
          expect(find.byType(ModernPanel), findsOneWidget);
          await modernShot('drivechain-$panel-$name');
          await tap(tester, key('modern_panel_close'));
        }
      });
    }
  }

  testWidgets('a chain with no bundle shows no ACK button', (tester) async {
    await pumpPage(tester);
    await tap(tester, key('tool_Withdrawal Explorer'));
    expect(find.text('No withdrawal bundles for BitNames yet.'), findsOneWidget);
    expect(find.text('ACK Withdrawals'), findsNothing);
  });

  testWidgets('the page lists the moves of the user and every event', (tester) async {
    await pumpPage(tester);

    expect(find.text('Withdrawal from Thunder'), findsOneWidget);
    expect(find.text('1 506 of 6 048 votes'), findsNWidgets(2));
    expect(find.text('Deposit to BitNames'), findsNothing);
    expect(find.byType(DrivechainEventRow), findsNWidgets(5));

    await tap(tester, key('pill_Withdrawals'));
    expect(find.byType(DrivechainEventRow), findsNWidgets(2));
    await tap(tester, key('pill_Proposals'));
    expect(find.byType(DrivechainEventRow), findsOneWidget);
  });

  testWidgets('a waiting deposit of the wallet leads the events of Overview and Deposits', (tester) async {
    await pumpPage(tester);
    Finder inEvents(Finder finder) => find.descendant(of: key('drivechain_events'), matching: finder);

    expect(inEvents(find.byType(MempoolDepositRow)), findsOneWidget);
    expect(inEvents(find.text('BitNames · Pending')), findsOneWidget);
    expect(inEvents(find.text('2 confirmations')), findsOneWidget);
    expect(
      tester.getTopLeft(inEvents(find.byType(MempoolDepositRow))).dy,
      lessThan(tester.getTopLeft(inEvents(find.byType(DrivechainEventRow)).first).dy),
    );

    await tap(tester, key('pill_Deposits'));
    expect(inEvents(find.byType(MempoolDepositRow)), findsOneWidget);
    await tap(tester, key('pill_Withdrawals'));
    expect(inEvents(find.byType(MempoolDepositRow)), findsNothing);
  });

  test('a dropped deposit does not wait', () {
    final dropped = ActivityItem(
      id: 'd:2',
      kind: ActivityKind.deposit,
      txid: 'e3' * 32,
      account: bitcoinAccountKey,
      accountName: 'eCash',
      amountSats: 1000,
      time: null,
      pending: true,
      status: 'Dropped',
      tone: SailStatusTone.error,
      slot: 2,
      dropped: true,
    );
    expect(waitingDeposits([dropped, _deposit], null), [_deposit]);
  });

  testWidgets('the Home section shows a waiting deposit first, in its three rows', (tester) async {
    await pumpModern(
      tester,
      const SingleChildScrollView(child: DrivechainActivitySection(onSeeAll: null)),
      size: const Size(1256, 900),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MempoolDepositRow), findsOneWidget);
    expect(find.byType(DrivechainEventRow), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.byType(MempoolDepositRow)).dy,
      lessThan(tester.getTopLeft(find.byType(DrivechainEventRow).first).dy),
    );
  });

  testWidgets('the events of the wallet carry a check mark', (tester) async {
    final activity = (GetIt.I.get<BitwindowRPC>().drivechain as MockDrivechainAPI).activity;
    activity.events.first.kind = DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED;
    activity.events.first.m6id = _hash('a1');
    await pumpPage(tester);
    await tap(tester, key('pill_Withdrawals'));
    Finder mark(String title) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(DrivechainEventRow)),
      matching: key('modern_icon_mark'),
    );
    expect(mark('Withdrawal Proposed'), findsOneWidget);
    expect(mark('Withdrawal Vote'), findsNothing);
    expect(find.bySemanticsLabel('Yours'), findsOneWidget);
  });

  testWidgets('the filter shows one chain, and its cross shows every chain again', (tester) async {
    await pumpPage(tester);
    await tap(tester, key('drivechain_filter'));
    await choose(tester, 'Thunder');

    expect(drivechainFilter.value, 9);
    expect(find.text('Withdrawal'), findsOneWidget);
    expect(find.text('Deposit to BitNames'), findsNothing);
    expect(find.byType(DrivechainEventRow), findsNWidgets(3));
    await modernShot('drivechain-filter');

    await tap(tester, key('drivechain_filter'));
    expect(drivechainFilter.value, isNull);
    expect(find.byType(DrivechainEventRow), findsNWidgets(5));
  });

  testWidgets('the filter names the slot of a chain that BitWindow does not know', (tester) async {
    sidechains.add(77, 'Thunder');
    await pumpPage(tester);
    await tap(tester, key('drivechain_filter'));
    await choose(tester, 'Thunder · Slot 77');
    expect(drivechainFilter.value, 77);
    expect(find.descendant(of: key('drivechain_filter'), matching: find.text('Thunder · Slot 77')), findsOneWidget);
  });

  testWidgets('Drivechain in the side nav shows every chain', (tester) async {
    drivechainFilter.value = 9;
    await pumpPage(tester);
    await tap(tester, key('chain_rail_drivechain'));

    expect(drivechainFilter.value, isNull);
  });

  testWidgets('a move opens its receipt, and the receipt opens the bundle', (tester) async {
    await pumpPage(tester);
    await tap(tester, key('yours_w:1'));
    expect(find.text('Miners Vote'), findsOneWidget);
    await modernShot('drivechain-receipt');

    await tap(tester, find.text('View the Bundle'));
    expect(router.navigated, [SidechainsRoute.name]);
    expect(key('bundle_panel'), findsOneWidget);
    expect(find.text('1 506 of 6 048'), findsOneWidget);
    expect(bundleRequest.value, isNull);
    await modernShot('drivechain-bundle');

    bundleRequest.value = (slot: 9, m6id: txidOrder(_hash('a1')));
    await tester.pumpAndSettle();
    expect(key('bundle_panel'), findsOneWidget, reason: 'a second request keeps the bundle open');
  });

  testWidgets('the receipt of a failed bundle says that the coins go in the next one', (tester) async {
    GetIt.I
      ..unregister<AccountsProvider>()
      ..registerSingleton<AccountsProvider>(
        AccountsProvider.fixed(
          accounts: const [],
          activity: [_withdrawal(status: BundleStatus.failed)],
        ),
      );
    await pumpPage(tester);
    expect(find.text('Waits for a new bundle'), findsOneWidget);

    await tap(tester, key('yours_w:1'));
    expect(find.text('Too few votes in 12 096 blocks'), findsOneWidget);
    expect(
      find.text('Your coins go in the next bundle automatically. You do not have to do anything.'),
      findsOneWidget,
    );
    await modernShot('drivechain-failed');
  });

  testWidgets('no pending move leaves out the card', (tester) async {
    GetIt.I
      ..unregister<AccountsProvider>()
      ..registerSingleton<AccountsProvider>(AccountsProvider.fixed(accounts: const []));
    await pumpPage(tester);
    expect(key('drivechain_yours'), findsNothing);
  });

  testWidgets('each tool opens its page or panel, at the chain of the filter', (tester) async {
    drivechainFilter.value = 2;
    await pumpPage(tester);
    for (final tool in ['M4 Explorer', 'Sidechain Activation', 'Sidechain Withdrawal Admin']) {
      await tap(tester, key('tool_$tool'));
    }
    expect(
      [for (final route in router.pushed) route.routeName],
      [
        M4ExplorerRoute.name,
        SidechainActivationManagementRoute.name,
        M4ExplorerRoute.name,
      ],
    );
    expect((router.pushed.first.args as M4ExplorerRouteArgs).initialSlot, 2);

    await tap(tester, key('tool_All Sidechains'));
    expect(key('sidechain_panel_2'), findsOneWidget);
    await tap(tester, key('modern_panel_back'));
    expect(key('sidechain_9'), findsOneWidget);
    await tap(tester, key('modern_panel_close'));

    await tap(tester, key('tool_BMM'));
    expect(find.text('BitNames must run before you can bid.'), findsOneWidget);
    await tap(tester, find.text('Start BitNames'));
    expect(binaries.started.single, isA<BitNames>());
  });

  testWidgets('BMM shows the round, and starts and stops the automatic bids', (tester) async {
    await pumpPage(tester);
    await tap(tester, key('tool_BMM'));
    final panel = find.byType(BmmPanel);
    Finder shown(String text) => find.descendant(of: panel, matching: find.text(text));

    expect(shown('Bid on ${activeTicker.name} to mine a Thunder block'), findsOneWidget);
    expect(shown('12 400 szats'), findsOneWidget);
    expect(shown('4 400 szats'), findsOneWidget);

    await tap(tester, key('bmm_wallet'));
    await choose(tester, 'Savings');
    expect(bmm.fundingWalletId, 'w2');

    await tap(tester, key('bmm_max_bid'));
    await tester.enterText(key('bmm_max_bid_field'), '30000');
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    expect(bmm.maxBidSats, 30000);
    expect(shown('30 000 szats'), findsOneWidget);

    await tap(tester, key('bmm_max_bid'));
    await tester.enterText(key('bmm_max_bid_field'), '0');
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    expect(bmm.maxBidSats, 0);
    expect(shown('0 szats'), findsOneWidget);

    await tap(tester, shown('Start Auto-Bidding'));
    expect(bmm.running, isTrue);
    await tap(tester, shown('Stop Auto-Bidding'));
    expect(bmm.running, isFalse);
  });

  testWidgets('BMM shows what the chain says about its bids', (tester) async {
    GetIt.I.registerSingleton<SidepotRPC>(_Sidepot());
    final session = (GetIt.I.get<HostedChains>() as _Hosted).thunder;
    session.module = hostedModules.firstWhere((m) => m.chain is Sidepot);
    await pumpPage(tester);
    await tap(tester, key('tool_BMM'));
    expect(find.text('Block Bonus'), findsOneWidget);
    expect(find.text('Bid That Earns It'), findsOneWidget);
    expect(find.text('Min Bid'), findsNothing, reason: 'the note names the first bid');
    expect(find.text('${groupDigits(56500)} szats'), findsWidgets);
    expect(tester.getTopLeft(find.text('Next Block')).dy, lessThan(tester.getTopLeft(find.text('Block Bonus')).dy));
    await modernShot('drivechain-bmm-note');
  });

  testWidgets('an open bid shows why the sidechain refused its block', (tester) async {
    await pumpPage(tester);
    await tap(tester, key('tool_BMM'));
    await tap(tester, find.text('Bids on Next Block'));
    await tap(tester, find.text('${groupDigits(8000)} szats').last);
    bmm
      ..endState = 'failed'
      ..endError = 'the block is not valid'
      ..endRound()
      ..lose();
    await tester.pumpAndSettle();
    expect(find.text('Failed'), findsWidgets);
    expect(find.text('The block is not valid'), findsOneWidget);
  });

  testWidgets('a bid with no TXID opens its own details', (tester) async {
    bmm.currentBids = [bmm.bid(7100, '', ours: true), bmm.bid(7200, '', ours: true)];
    await pumpPage(tester);
    await tap(tester, key('tool_BMM'));
    await tap(tester, find.text('Bids on Next Block'));
    await tap(tester, find.text('${groupDigits(7200)} szats'));
    final panel = find.byType(ModernPanel).last;
    expect(find.descendant(of: panel, matching: find.text('${groupDigits(7200)} szats')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('${groupDigits(7100)} szats')), findsNothing);
  });

  testWidgets('a refused bid keeps its status while its round is open', (tester) async {
    bmm.currentBids = [
      bmm.bid(7200, '', ours: true)
        ..state = 'failed'
        ..prevMainHash = '',
    ];
    await pumpPage(tester);
    await tap(tester, key('tool_BMM'));
    expect(find.text('${groupDigits(10000)} szats'), findsWidgets, reason: 'the first automatic bid is the minimum');
    await tap(tester, find.text('Bids on Next Block'));
    await tap(tester, find.text('${groupDigits(7200)} szats'));
    expect(find.text('Round over'), findsNothing);
    expect(find.text('Failed'), findsWidgets);
  });

  testWidgets('a refused bid keeps its status after its round', (tester) async {
    bmm.currentBids = [
      bmm.bid(7200, '', ours: true)
        ..state = 'failed'
        ..prevMainHash = '',
    ];
    await pumpPage(tester);
    await tap(tester, key('tool_BMM'));
    await tap(tester, find.text('Bids on Next Block'));
    await tap(tester, find.text('${groupDigits(7200)} szats'));
    bmm
      ..parent = 'cd' * 32
      ..endRound();
    await tester.pumpAndSettle();
    expect(find.text('Round over'), findsNothing);
    expect(find.text('Failed'), findsWidgets);
  });

  testWidgets('a wallet with no seed shows no withdrawal of another wallet', (tester) async {
    await pumpPage(tester);
    expect(key('yours_w:1'), findsOneWidget);
    (GetIt.I.get<WalletReaderProvider>() as FakeWallet).open(testWalletData('w5', 'Shared', seedless: true));
    await tester.pumpWidget(const SizedBox());
    await pumpPage(tester);
    expect(key('yours_w:1'), findsNothing);
    final accounts = GetIt.I.get<AccountsProvider>();
    expect(accounts.ownAccounts.map((a) => a.key), [bitcoinAccountKey]);
    await tap(tester, key('tool_Your History'));
    expect(key('move_w:1'), findsNothing);
  });

  testWidgets('BMM blocks a new bid while the enforcer syncs', (tester) async {
    await pumpPage(tester);
    GetIt.I.get<SyncProvider>().enforcerSyncInfo = SyncInfo(progressCurrent: 10, progressGoal: 20, lastBlockAt: null);
    await tap(tester, key('tool_BMM'));

    expect(find.textContaining('Enforcer is syncing'), findsOneWidget);
    for (final button in tester.widgetList<ModernButton>(
      find.descendant(of: find.byType(BmmPanel), matching: find.byType(ModernButton)),
    )) {
      expect(button.onPressed, isNull, reason: button.label);
    }
  });

  testWidgets('a manual bid goes out one time and returns to the round', (tester) async {
    await pumpPage(tester);
    await tap(tester, key('tool_BMM'));
    await tap(tester, find.text('Bid Manually'));
    await modernShot('drivechain-bmm-manual');
    expect(find.byKey(const ValueKey('bmm_replaces')), findsOneWidget);
    expect(find.text('9 000 szats'), findsOneWidget, reason: 'a replacement costs 1 000 szats more');
    await tap(tester, key('amount_shown'));
    await tester.enterText(key('amount_field'), '0.00009');
    await tester.pump();
    await tap(tester, find.text('Place Bid'));

    expect(bmm.manual, [(9000, 9000)], reason: 'the bid never costs more than the typed amount');
    expect(key('bmm_panel'), findsOneWidget);
  });

  testWidgets('a bid that failed or that a raise replaced does not outbid the live one', (tester) async {
    bmm.currentBids = [
      bmm.bid(9000, '3c', ours: true)..state = 'failed',
      bmm.bid(8500, '4d', ours: true)..replacedByTxid = '1a' * 32,
      bmm.bid(8000, '1a', ours: true),
    ];
    await pumpPage(tester);
    await tap(tester, key('tool_BMM'));
    await tap(tester, find.text('Bids on Next Block'));
    for (final status in ['Failed', 'Replaced', 'Leading']) {
      expect(find.text(status), findsOneWidget, reason: status);
    }
    expect(find.text('Outbid'), findsNothing);
  });

  test('every amount in an event row has its unit on the line under it', () {
    final formatter = GetIt.I.get<FormatterProvider>();
    for (final kind in [
      DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT,
      DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID,
      DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK,
    ]) {
      final (value, detail) = drivechainRowValue(_event(9, 'Thunder', kind, 10), formatter);
      expect(value, isNot(contains(walletUnitText())), reason: '$kind');
      expect(detail, startsWith(walletUnitText()), reason: '$kind');
    }
  });

  testWidgets('the receipt of a bundle shows its ID as a block explorer does', (tester) async {
    final event = _event(9, 'Thunder', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED, 10);
    expect(drivechainRowValue(event, GetIt.I.get<FormatterProvider>()).$1, shortId(txidOrder(_bundle)));
    await pumpModern(
      tester,
      DrivechainEventReceipt(event: event, close: () async {}),
      size: const Size(480, 900),
    );
    expect(find.text(shortId(txidOrder(_bundle))), findsWidgets);
    expect(find.text(shortId(_bundle)), findsNothing);
  });

  testWidgets('an open event receipt follows a unit change', (tester) async {
    final event = _event(9, 'Thunder', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT, 10);
    final formatter = GetIt.I.get<FormatterProvider>();
    await pumpModern(
      tester,
      DrivechainEventReceipt(event: event, close: () async {}),
      size: const Size(480, 900),
    );
    expect(find.textContaining(drivechainReceiptTitle(event, formatter)), findsOneWidget);
    await tester.runAsync(() => GetIt.I.get<SettingsProvider>().updateBitcoinUnit(BitcoinUnit.sats));
    addTearDown(() => GetIt.I.get<SettingsProvider>().updateBitcoinUnit(BitcoinUnit.btc));
    await tester.pumpAndSettle();
    expect(find.textContaining(drivechainReceiptTitle(event, formatter)), findsOneWidget);
  });

  testWidgets('BMM lists the bids of the next block and of the past', (tester) async {
    await pumpPage(tester);
    await tap(tester, key('tool_BMM'));
    await tap(tester, find.text('Bids on Next Block'));
    expect(find.text('Leading'), findsOneWidget);
    expect(find.text('Outbid'), findsOneWidget);
    await modernShot('drivechain-bmm-bids');
    await tap(tester, find.text('Leading'));
    expect(find.text('View in Explorer'), findsOneWidget);
    await modernShot('drivechain-bmm-bid');
    bmm.endRound();
    await tester.pumpAndSettle();
    expect(find.text('Leading'), findsOneWidget, reason: 'the round has no result yet');
    bmm
      ..parent = 'ef' * 32
      ..endRound();
    await tester.pumpAndSettle();
    expect(find.text('Round over'), findsOneWidget, reason: 'the next round began');
    bmm.lose();
    await tester.pumpAndSettle();
    expect(find.text('Leading'), findsNothing);
    expect(find.text('Not included'), findsOneWidget);
    bmm.winner = '1a' * 32;
    bmm.lose();
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget, reason: 'a miner took the first bid of the user');
    bmm.endState = 'failed';
    bmm.lose();
    await tester.pumpAndSettle();
    expect(find.text('Failed'), findsOneWidget, reason: 'the sidechain refused the block');
    bmm.lost = false;
    await tap(tester, key('modern_panel_back'));
    await tap(tester, key('modern_panel_back'));

    await tap(tester, find.text('Bid History'));
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Not included'), findsOneWidget);
    await modernShot('drivechain-bmm-history');
    await tap(tester, find.text('Connected'));
    bmm.profit = 5000;
    bmm.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('+${groupDigits(5000)} szats'), findsOneWidget, reason: 'the open bid follows its round');
    await tap(tester, find.text('All Bids for This Block'));
    expect(find.text('Bids for Block 902 110'), findsOneWidget);
    expect(find.text('Won'), findsOneWidget);
    expect(find.text('Lost'), findsOneWidget);
    await modernShot('drivechain-bmm-round');
    await tap(tester, key('modern_panel_back'));
    await tap(tester, key('modern_panel_back'));

    await tap(tester, key('modern_panel_menu'));
    await choose(tester, 'Clear History');
    expect(bmm.cleared, 1);
    expect(find.text('No bids yet'), findsOneWidget);
  });

  testWidgets('the bundles show the pending one first, and one opens with every field', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    drivechainFilter.value = 9;
    await pumpPage(tester);
    await tap(tester, key('tool_Withdrawal Explorer'));

    double top(WithdrawalBundle b) => tester.getTopLeft(key('bundle_${b.m6id}')).dy;
    expect(top(pending), lessThan(top(failed)));
    expect(top(failed), lessThan(top(paid)));

    await tap(tester, key('bundle_${pending.m6id}'));
    for (final value in ['Pending', '120', '12 096', '1 506 of 6 048', 'No']) {
      expect(
        find.descendant(of: key('bundle_panel'), matching: find.text(value)),
        findsOneWidget,
        reason: value,
      );
    }
    await tap(tester, find.text(txidOrder(pending.m6id)));
    expect(copied, txidOrder(pending.m6id));

    await tap(tester, find.text('ACK Withdrawals'));
    expect((router.pushed.single.args as M4ExplorerRouteArgs).initialSlot, 9);

    await tap(tester, find.text('Next Bundle'));
    expect(rail.chain, Thunder().registryKey);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a phone leaves every page over the main screen when it opens a sidechain', (tester) async {
    await pumpPage(tester, size: const Size(390, 844), phone: true);
    await tap(tester, key('tool_All Sidechains'));
    await tap(tester, find.descendant(of: find.byType(ModernPanel), matching: find.text('Thunder')).first);
    await tap(tester, find.text('Withdrawal Bundles'));
    await tap(tester, find.text('Next Bundle'));
    expect(find.byType(ModernPanel), findsNothing);
    expect(rail.chain, Thunder().registryKey);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a full-screen sidechain leaves when it opens its app in a window that got wide', (tester) async {
    GetIt.I.registerSingleton<SidechainWindows>(FakeSidechainWindows());
    await pumpPage(tester, size: const Size(600, 844), phone: true);
    await tap(tester, key('tool_All Sidechains'));
    await tap(tester, find.descendant(of: find.byType(ModernPanel), matching: find.text('Thunder')).first);
    SailStyleValues.phoneLayoutOverride = false;
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Open Thunder'));
    expect(find.byType(ModernPanel), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a bundle that the chain did not build shows as an attack', (tester) async {
    withdrawalHistoryFor = (slot) => _History({_hash('a1'): 1506}, attacks: [txidOrder(_hash('a1'))]);
    drivechainFilter.value = 9;
    await pumpPage(tester);
    await tap(tester, key('tool_Withdrawal Explorer'));

    expect(key('bundle_attack_card'), findsOneWidget);
    expect(find.text('Attack'), findsOneWidget);
    await modernShot('drivechain-attack');
    await tap(tester, find.descendant(of: key('bundle_attack_card'), matching: find.byType(ModernLink)));
    expect(key('bundle_panel'), findsOneWidget);
  });

  testWidgets('a bundle that the chain gave up shows as dropped', (tester) async {
    withdrawalHistoryFor = (slot) => _History({_hash('a1'): 1506}, abandoned: [txidOrder(_hash('a1'))]);
    drivechainFilter.value = 9;
    await pumpPage(tester);
    await tap(tester, key('tool_Withdrawal Explorer'));

    expect(key('bundle_attack_card'), findsNothing);
    expect(find.text('Dropped'), findsOneWidget);
    await tap(tester, find.descendant(of: key('bundle_abandoned_card'), matching: find.byType(ModernLink)));
    expect(find.text(abandonedWarning), findsWidgets);
    expect(find.text(attackWarning), findsNothing);
  });

  testWidgets('the receipt of a deposit and of a payout shows the amount in both units', (tester) async {
    for (final (kind, shows) in [
      (DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT, true),
      (DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID, true),
      (DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE, false),
    ]) {
      await pumpModern(
        tester,
        DrivechainEventReceipt(event: _event(9, 'Thunder', kind, 4), close: () async {}),
        size: const Size(400, 900),
      );
      expect(find.text('Amount'), shows ? findsOneWidget : findsNothing, reason: kind.name);
    }
  });

  testWidgets('a wallet with no seed has no balance on a sidechain', (tester) async {
    drivechainFilter.value = 9;
    (GetIt.I.get<WalletReaderProvider>() as FakeWallet).open(testWalletData('w5', 'Shared', seedless: true));
    await pumpPage(tester);
    await tap(tester, key('tool_All Sidechains'));
    expect(find.text('Fast payments'), findsOneWidget);
    expect(find.text('Your Balance'), findsNothing);
  });

  testWidgets('a sidechain shows its details, and its menu holds the node controls', (tester) async {
    drivechainFilter.value = 9;
    await pumpPage(tester);
    await tap(tester, key('tool_All Sidechains'));
    expect(find.text('Fast payments'), findsOneWidget);
    expect(find.text('Open Thunder'), findsOneWidget);
    await modernShot('drivechain-sidechain');

    await tap(tester, key('modern_panel_menu'));
    for (final item in ['Stop Thunder', 'Make Deposit', 'See Withdrawals', 'ACK Withdrawals…', 'View Logs']) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
    expect(find.descendant(of: find.byType(SailMenuItem), matching: find.text('Details')), findsNothing);
    await choose(tester, 'Stop Thunder');
    expect(binaries.stopped.single, isA<Thunder>());

    await tap(tester, key('modern_panel_menu'));
    await choose(tester, 'See Withdrawals');
    expect(find.text('Withdrawal bundles'), findsOneWidget);
  });

  testWidgets('the update shows beside Start, and not while the program works', (tester) async {
    binaries.binaries = [
      for (final binary in binaries.binaries)
        binary.copyWith(
          metadata: binary.metadata.copyWith(
            remoteTimestamp: DateTime(2026, 2),
            downloadedTimestamp: DateTime(2026),
            binaryPath: binary.metadata.binaryPath,
            updateable: true,
          ),
        ),
    ];
    drivechainFilter.value = 2;
    await pumpPage(tester);
    await tap(tester, key('tool_All Sidechains'));
    expect(find.widgetWithText(ModernButton, 'Start BitNames'), findsOneWidget);
    expect(find.widgetWithText(ModernButton, 'Update BitNames'), findsOneWidget);

    binaries
      ..stopping = true
      ..changed();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ModernButton, 'Update BitNames'), findsNothing);
  });

  testWidgets('a panel that opens before the sidechain list takes the first chain', (tester) async {
    await pumpPage(tester);
    final sidechains = GetIt.I.get<SidechainProvider>() as _Sidechains;
    final all = [...sidechains.sidechains];
    for (final tool in ['BMM', 'Withdrawal Explorer']) {
      sidechains.sidechains.fillRange(0, all.length, null);
      await tap(tester, key('tool_$tool'));
      expect(find.text('No sidechains are active yet'), findsOneWidget, reason: tool);
      sidechains.sidechains.setAll(0, all);
      sidechains.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('No sidechains are active yet'), findsNothing, reason: tool);
      await tap(tester, key('modern_panel_close'));
    }
  });

  for (final MapEntry(:key, value: (:size, :phone, :dark)) in modernWindows.entries) {
    testWidgets('no ready L1 shows the programs and their start in place of the content on $key', (tester) async {
      binaries.l1 = false;
      await pumpPage(tester, size: size, phone: phone, dark: dark);
      await modernShot('drivechain-gate-$key');
      expect(tester.takeException(), isNull);
      expect(find.text('The Enforcer Connection Is Not Ready'), findsOneWidget);
      expect(find.byKey(const ValueKey('drivechain_tools')), findsNothing);
      expect(find.byType(DaemonConnectionCard), findsNothing);
      expect(find.text('Bitcoin Core'), findsOneWidget);
      expect(find.text('Retry Connection'), findsOneWidget);
    });
  }

  testWidgets('a failed list of the sidechains shows no second notice with the gate', (tester) async {
    binaries.l1 = false;
    (GetIt.I.get<SidechainProvider>() as _Sidechains).failure = 'enforcer unavailable';
    await pumpPage(tester);
    expect(find.textContaining('enforcer unavailable'), findsNothing);
    expect(find.text('Retry Connection'), findsOneWidget);
  });

  testWidgets('the gate starts the L1, opens a program and opens its configuration', (tester) async {
    binaries.l1 = false;
    await pumpPage(tester);
    await tap(tester, find.text('Start Bitcoin Core + Enforcer'));
    expect(binaries.started.single, isA<Enforcer>());

    await tap(tester, key('reconfigure_mainchain'));
    expect(router.pushed.map((route) => route.routeName), ['BitcoinConfEditorRoute']);

    await tap(tester, find.text('Enforcer'));
    expect(find.byType(DaemonPanel), findsOneWidget);
    await modernShot('drivechain-gate-program');
    final panel = tester.getRect(find.byType(DaemonPanel));
    expect(panel.overlaps(tester.getRect(find.byType(ModernCard).first)), isFalse);
    expect(panel.overlaps(tester.getRect(find.text('Start Bitcoin Core + Enforcer'))), isFalse);
  });

  testWidgets('a network with no sidechains tells how to get them', (tester) async {
    (GetIt.I.get<BitcoinConfProvider>() as dynamic).network = BitcoinNetwork.BITCOIN_NETWORK_MAINNET;
    for (final (:size, :phone, :dark) in [modernWindows['desktop']!, modernWindows['phone']!]) {
      await pumpPage(tester, size: size, phone: phone, dark: dark);
      await modernShot('drivechain-unavailable-${phone ? 'phone' : 'desktop'}');
      expect(tester.takeException(), isNull);
      expect(find.text('Unlock Sidechains with BIP300'), findsOneWidget);
      expect(find.text('How to Enable Sidechains'), findsOneWidget);
    }
  });

  testWidgets('a third-party chain asks before its download', (tester) async {
    await pumpModern(
      tester,
      Builder(
        builder: (context) => ModernLink('download', onTap: () => downloadSidechain(context, binaries, Sidepot())),
      ),
    );
    await tap(tester, find.text('download'));
    await modernShot('drivechain-untrusted');
    expect(find.text('Download Sidepot?'), findsOneWidget);
    await tap(tester, key('modern_panel_close'));
    expect(binaries.downloaded, isEmpty);

    await tap(tester, find.text('download'));
    await tap(tester, find.text('Download Anyway'));
    expect(binaries.downloaded, ['Sidepot']);
  });

  testWidgets('a wrong hash warns over the page', (tester) async {
    binaries.binaries = [
      for (final chain in binaries.binaries) chain.copyWith(downloadInfo: const DownloadInfo(hashMatch: false)),
    ];
    await pumpPage(tester);
    await modernShot('drivechain-hash');
    expect(find.textContaining('Hash mismatch detected for'), findsOneWidget);
    expect(find.textContaining('Re-download these sidechains'), findsOneWidget);
  });

  testWidgets('a failed read shows its error and a retry over the page', (tester) async {
    await pumpPage(tester);
    sidechains.failure = 'enforcer down';
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    sidechains.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Enforcer down'), findsOneWidget);
    expect(key('retry_connection'), findsOneWidget);
    expect(key('drivechain_events'), findsOneWidget);
  });

  testWidgets('the phone header names the chain that Drivechain shows', (tester) async {
    onDrivechain = false;
    await rail.openPage(Thunder().registryKey, ShellPage.home);
    await pumpPage(tester, size: const Size(390, 844), phone: true);
    await tap(tester, key('phone_tab_drivechain'));

    expect(drivechainFilter.value, 9);
    expect(find.descendant(of: key('phone_chain_picker'), matching: find.text('Thunder')), findsOneWidget);
    expect(key('drivechain_filter'), findsNothing);

    await tap(tester, key('phone_chain_picker'));
    await tap(tester, key('picker_l1'));
    expect(onDrivechain, isTrue);
    expect(drivechainFilter.value, isNull);

    await tap(tester, key('phone_chain_picker'));
    await tap(tester, key('picker_${Thunder().registryKey}'));
    expect(drivechainFilter.value, 9);
    await tap(tester, key('phone_tab_home'));
    expect(rail.chain, Thunder().registryKey);
  });

  testWidgets('a phone names the chain of a move in the second line, unless one chain shows', (tester) async {
    await pumpPage(tester, size: const Size(390, 844), phone: true);
    Finder inYours(String text) => find.descendant(of: key('drivechain_yours'), matching: find.textContaining(text));
    expect(inYours('Thunder · '), findsOneWidget);
    expect(inYours('Withdrawal from'), findsNothing);
    drivechainFilter.value = 9;
    await tester.pumpAndSettle();
    expect(inYours('Thunder · '), findsNothing);
    expect(inYours('Withdrawal'), findsOneWidget);
  });

  testWidgets('a phone names the slot of a filter that its header cannot name', (tester) async {
    drivechainFilter.value = 1;
    await pumpPage(tester, size: const Size(390, 844), phone: true);
    expect(key('drivechain_filter'), findsOneWidget);
    await tap(tester, key('drivechain_filter'));
    expect(drivechainFilter.value, isNull);
    expect(key('drivechain_filter'), findsNothing);
  });

  testWidgets('Fast Withdrawal is dim until a chain that the server serves is active', (tester) async {
    sidechains.sidechains = List.filled(256, null);
    await pumpPage(tester);
    ModernRow tool() => tester.widget<ModernRow>(key('tool_Fast Withdrawal'));
    expect(tool().onTap, isNull);
    sidechains.add(9, 'Thunder');
    sidechains.notifyListeners();
    await tester.pumpAndSettle();
    expect(tool().onTap, isNotNull);
  });

  testWidgets('Fast Withdrawal opens Move at Fast', (tester) async {
    await pumpPage(tester);
    await tap(tester, key('tool_Fast Withdrawal'));
    expect(tester.widget<MovePanel>(find.byType(MovePanel)).fast, isTrue);
  });

  testWidgets('Your history lists every move, and a search and a type narrow it', (tester) async {
    await pumpPage(tester);
    await tap(tester, key('tool_Your History'));
    final panel = find.byType(ModernPanel);
    Finder row(String title) => find.descendant(of: panel, matching: find.text(title));
    expect(row('Withdrawal from Thunder'), findsOneWidget);
    expect(row('Deposit to BitNames'), findsOneWidget);
    expect(tester.widget(key('moves_query')), isA<ModernField>());
    await modernShot('drivechain-history');

    await tester.enterText(find.descendant(of: key('moves_query'), matching: find.byType(TextField)), 'e2e2');
    await tester.pumpAndSettle();
    expect(row('Withdrawal from Thunder'), findsNothing);
    expect(row('Deposit to BitNames'), findsOneWidget);
    await tester.enterText(find.descendant(of: key('moves_query'), matching: find.byType(TextField)), '');
    await tester.pumpAndSettle();

    await tap(tester, key('modern_panel_menu'));
    await choose(tester, 'Withdrawals');
    expect(row('Deposit to BitNames'), findsNothing);
    await tap(tester, key('move_w:1'));
    expect(find.text('1 506 of 6 048 votes'), findsWidgets);
    await tap(tester, key('modern_panel_back'));
    expect(row('Withdrawal from Thunder'), findsOneWidget);
  });

  testWidgets('Your history keeps a deposit that a cancellation replaced', (tester) async {
    final mystery = 'f7' * 32;
    sidechains.sidechains[77] = SidechainOverview(
      ListSidechainsResponse_Sidechain(slot: 77, title: 'Mystery'),
      [
        ListSidechainDepositsResponse_SidechainDeposit(txid: mystery, amount: Int64(70000), dropped: true),
        ListSidechainDepositsResponse_SidechainDeposit(txid: 'f8' * 32, amount: Int64(9), confirmations: 3),
      ],
      [],
    );
    await pumpPage(tester);
    await tap(tester, key('tool_Your History'));
    await tap(tester, key('move_deposit:$mystery'));
    expect(find.textContaining('Dropped'), findsWidgets);
    expect(find.text(shortId(mystery)), findsOneWidget);
    await tap(tester, key('modern_panel_back'));
    expect(key('move_deposit:${'f8' * 32}'), findsNothing, reason: 'the wallet history lists a live deposit');
    sidechains
      ..depositsWalletId = 'another'
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(key('move_deposit:$mystery'), findsNothing, reason: 'another wallet made it');
  });
}
